//
//  MenuBarPanel.swift
//  MelkLED
//
//  The menu bar extra: everyday control without opening the window. Power
//  and brightness for all lights, a switch per group and light, and scenes.
//

import SwiftUI

struct MenuBarPanel: View {
    @Environment(MelkController.self) private var controller
    @Environment(\.openWindow) private var openWindow

    private var all: [MelkDevice] { controller.devices }
    private var state: LightState { (all.first { $0.state.isOn } ?? all.first)?.state ?? LightState() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                LightBadge(state: state, isOn: all.contains { $0.state.isOn }, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("All Lights").font(.headline)
                    Text(controller.notice ?? "\(controller.readyCount) of \(all.count) connected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                PowerSwitch(isOn: all.contains { $0.state.isOn }) { controller.setPower($0, all) }
                    .controlSize(.small)
                    .disabled(all.isEmpty)
            }

            HStack(spacing: 8) {
                Image(systemName: "sun.min.fill").foregroundStyle(.secondary)
                GradientSlider(value: Binding(
                    get: { Double(state.brightness) },
                    set: { new in
                        let pct = Int(new.rounded())
                        if pct != state.brightness { controller.setBrightness(pct, all) }
                    }
                ), range: 1...100, colors: GradientSlider.brightness)
                Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
            }
            .disabled(all.isEmpty)

            if !controller.groups.isEmpty {
                Divider()
                ForEach(controller.groups) { group in
                    let members = controller.members(of: group)
                    row(group.name, symbol: "square.grid.2x2.fill", targets: members)
                }
            }

            if !all.isEmpty {
                Divider()
                ForEach(all) { device in
                    HStack(spacing: 8) {
                        LightDot(state: device.state, size: 10)
                            .frame(width: 16)
                        Text(device.name)
                        if !device.isReady {
                            Text(device.connection.label)
                                .font(.caption)
                                .foregroundStyle(device.connection.color)
                        }
                        Spacer()
                        PowerSwitch(isOn: device.state.isOn) { controller.setPower($0, [device]) }
                    }
                }
            }

            if !controller.scenes.isEmpty && !all.isEmpty {
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(controller.scenes) { scene in
                        let playing = controller.isPlaying(scene)
                        SceneTile(scene: scene, isPlaying: playing, compact: true) {
                            playing ? controller.stopPlayback() : controller.play(scene, on: all)
                        }
                        .help(scene.detail)
                    }
                }
            }

            Divider()
            HStack {
                Button("Open MelkLED") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Quit MelkLED")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 310)
    }

    private func row(_ title: String, symbol: String, targets: [MelkDevice]) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
            Spacer()
            PowerSwitch(isOn: targets.contains { $0.state.isOn }) { controller.setPower($0, targets) }
                .disabled(targets.isEmpty)
        }
    }
}
