//
//  MelkController+Playback.swift
//  MelkLED
//
//  Plays scenes. A look is applied instantly; a colour sequence runs on a
//  host-side timeline that jumps or fades between its colours. MELK strips
//  are single-zone, so a fade is streamed as a series of colour frames; the
//  coalescing outbox drops any frame the radio can't keep up with.
//
//  One task drives the whole target set so grouped lights stay in step.
//

import Foundation

/// The sequence currently running and the lights it drives.
struct PlayingScene: Equatable {
    var sceneID: UUID
    var deviceIDs: Set<UUID>
}

extension MelkController {

    private static let fadeFPS = 15.0

    func play(_ scene: LightScene, on targets: [MelkDevice]) {
        stopPlayback()
        guard !targets.isEmpty else { return }

        switch scene.kind {
        case .look:
            send(scene.look.commands, to: targets)
        case .sequence:
            let sequence = scene.sequence
            guard !sequence.colors.isEmpty else { return }
            playing = PlayingScene(sceneID: scene.id, deviceIDs: Set(targets.map(\.id)))
            playbackTask = Task { [weak self] in
                await self?.run(sequence, on: targets)
                guard !Task.isCancelled else { return }  // stopPlayback already cleaned up
                self?.playing = nil
                self?.playbackTask = nil
            }
        }
    }

    func isPlaying(_ scene: LightScene) -> Bool { playing?.sceneID == scene.id }

    /// Stop the running sequence. Safe to call when nothing is playing.
    func stopPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        playing = nil
    }

    /// Stop the running sequence if it drives any of `targets`.
    func stopPlayback(touching targets: [MelkDevice]) {
        guard let playing, targets.contains(where: { playing.deviceIDs.contains($0.id) }) else { return }
        stopPlayback()
    }

    // MARK: - Engine

    private func run(_ sequence: ColorSequence, on targets: [MelkDevice]) async {
        let colors = sequence.colors
        let step = max(0.2, sequence.stepSeconds)
        var current = colors[0]
        send([.power(true), .color(current), .brightness(sequence.brightness)], to: targets)

        var index = 0
        while !Task.isCancelled {
            let nextIndex = index + 1
            if nextIndex >= colors.count && !sequence.loops { return }
            let next = colors[nextIndex % colors.count]

            switch sequence.transition {
            case .jump:
                try? await Task.sleep(for: .seconds(step))
                if Task.isCancelled { return }
                send([.color(next)], to: targets)
            case .fade:
                let frames = max(1, Int(step * Self.fadeFPS))
                for i in 1...frames {
                    try? await Task.sleep(for: .seconds(step / Double(frames)))
                    if Task.isCancelled { return }
                    send([.color(current.mixed(with: next, Double(i) / Double(frames)))], to: targets)
                }
            }
            current = next
            index = nextIndex % colors.count
        }
    }
}
