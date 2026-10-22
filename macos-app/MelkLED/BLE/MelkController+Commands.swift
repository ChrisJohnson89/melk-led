//
//  MelkController+Commands.swift
//  MelkLED
//
//  What the UI calls. Every command takes a target set (one light, a group,
//  or all lights) so views never loop over devices themselves. A manual
//  change to a light stops any colour sequence playing on it.
//

import Foundation

/// A pending "turn off later" for a set of lights.
struct SleepTimer: Equatable {
    var deviceIDs: Set<UUID>
    var fireDate: Date
}

extension MelkController {

    // MARK: - Basics

    func setPower(_ on: Bool, _ targets: [MelkDevice]) {
        stopPlayback(touching: targets)
        send([.power(on)], to: targets)
    }

    func togglePower(_ targets: [MelkDevice]) {
        setPower(!targets.contains { $0.state.isOn }, targets)
    }

    func setColor(_ color: RGB, _ targets: [MelkDevice]) {
        stopPlayback(touching: targets)
        send([.color(color)], to: targets)
    }

    func setWhite(warm: Int, _ targets: [MelkDevice]) {
        stopPlayback(touching: targets)
        send([.white(warm)], to: targets)
    }

    func setEffect(_ id: Int, speed: Int, _ targets: [MelkDevice]) {
        stopPlayback(touching: targets)
        send([.effect(id), .speed(speed)], to: targets)
    }

    func setSpeed(_ percent: Int, _ targets: [MelkDevice]) {
        send([.speed(percent)], to: targets)
    }

    func setBrightness(_ percent: Int, _ targets: [MelkDevice]) {
        send([.brightness(percent)], to: targets)
    }

    func apply(look: LightState, to targets: [MelkDevice]) {
        stopPlayback(touching: targets)
        send(look.commands, to: targets)
    }

    /// Re-send white to lights showing it (after the white boost setting changes).
    func refreshWhite() {
        for device in devices where device.state.isOn && device.state.mode == .white {
            transmit(.white(device.state.warm), to: device)
        }
    }

    // MARK: - Identify

    /// Blink a light three times so you can tell which strip it is, then put
    /// its look back.
    func identify(_ device: MelkDevice) {
        connect(device)
        Task { [weak self] in
            for _ in 0..<60 where !device.isReady {
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self, device.isReady else { return }
            for _ in 0..<3 {
                self.transmit(.power(false), to: device)
                try? await Task.sleep(for: .milliseconds(350))
                self.transmit(.power(true), to: device)
                self.transmit(.brightness(100), to: device)
                try? await Task.sleep(for: .milliseconds(350))
            }
            let saved = device.state
            for command in saved.isOn ? saved.commands : [.power(false)] {
                self.transmit(command, to: device)
            }
            if !saved.isOn { device.brightnessSynced = false }
        }
    }

    // MARK: - Sleep timer

    private static let sleepFade: TimeInterval = 30

    /// Turn the lights off after `minutes`, dimming them over the last 30s.
    func startSleepTimer(minutes: Int, for targets: [MelkDevice]) {
        cancelSleepTimer()
        let ids = Set(targets.map(\.id))
        let total = TimeInterval(minutes * 60)
        sleepTimer = SleepTimer(deviceIDs: ids, fireDate: Date().addingTimeInterval(total))
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, total - Self.sleepFade)))
            guard !Task.isCancelled, let self else { return }

            // Dim with raw writes so the saved brightness survives: the next
            // power-on restores the light to where it was.
            let lit = self.devices.filter { ids.contains($0.id) && $0.state.isOn }
            let steps = 30
            for i in 1...steps {
                try? await Task.sleep(for: .seconds(Self.sleepFade / Double(steps)))
                guard !Task.isCancelled else { return }
                let remaining = 1 - Double(i) / Double(steps)
                for device in lit {
                    let level = max(1, Int(Double(device.state.brightness) * remaining))
                    self.transmit(.brightness(level), to: device)
                }
            }
            let targets = self.devices.filter { ids.contains($0.id) }
            self.setPower(false, targets)
            for device in targets { device.brightnessSynced = false }
            self.sleepTimer = nil
            self.sleepTask = nil
        }
    }

    func cancelSleepTimer() {
        // Cancelled mid-fade: put the brightness back.
        if let timer = sleepTimer, timer.fireDate.timeIntervalSinceNow < Self.sleepFade {
            for device in devices where timer.deviceIDs.contains(device.id) && device.state.isOn {
                transmit(.brightness(device.state.brightness), to: device)
            }
        }
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = nil
    }

    /// The sleep timer, if it covers any of `targets`.
    func sleepTimer(for targets: [MelkDevice]) -> SleepTimer? {
        guard let sleepTimer, targets.contains(where: { sleepTimer.deviceIDs.contains($0.id) }) else { return nil }
        return sleepTimer
    }
}
