//
//  ControlPanel.swift
//  MelkLED
//
//  The control panel for any set of lights: one light, a group, or all of
//  them. It reads the lights' recorded state directly (Observation keeps it
//  live) and sends every change through MelkController's target commands.
//
//  Layout: header with power, brightness, a Colour / White / Effect mode
//  switch with that mode's controls, then scenes.
//

import SwiftUI

struct ControlPanel<Actions: View>: View {
    @Environment(MelkController.self) private var controller
    @AppStorage(SettingsKey.whiteLEDs) private var useWhiteLEDs = true
    let title: String
    let subtitle: String
    var statusColor: Color? = nil
    let devices: [MelkDevice]
    @ViewBuilder var actions: Actions

    /// The state the controls show: the first lit light, else the first light.
    private var state: LightState {
        (devices.first { $0.state.isOn } ?? devices.first)?.state ?? LightState()
    }

    private var isOn: Bool { devices.contains { $0.state.isOn } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                brightnessCard
                    .padding(.top, 4)
                modePicker
                    .padding(.top, 6)
                modeCard
                SceneGrid(targets: devices)
                    .padding(.top, 8)
            }
            .padding(28)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .top) {
            LinearGradient(colors: [state.displayColor.opacity(isOn ? 0.16 : 0), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 320)
                .ignoresSafeArea()
                .animation(.easeOut(duration: 0.4), value: state.displayColor)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 16) {
            LightBadge(state: state, isOn: isOn)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title.bold())
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let statusColor {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                    }
                    Text(subtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .font(.subheadline)
                if let timer = controller.sleepTimer(for: devices) {
                    Label {
                        Text("Turns off at \(timer.fireDate, style: .time)")
                    } icon: {
                        Image(systemName: "moon.zzz.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.indigo)
                }
            }
            Spacer(minLength: 12)
            actions
            sleepMenu
            Toggle("Power", isOn: Binding(
                get: { isOn },
                set: { controller.setPower($0, devices) }
            ))
            .toggleStyle(.switch)
            .controlSize(.large)
            .labelsHidden()
            .help(isOn ? "Turn off" : "Turn on")
        }
    }

    private var sleepMenu: some View {
        Menu {
            if controller.sleepTimer(for: devices) != nil {
                Button("Cancel Sleep Timer") { controller.cancelSleepTimer() }
                Divider()
            }
            ForEach([15, 30, 60, 120], id: \.self) { minutes in
                Button(minutes < 60 ? "Off in \(minutes) minutes" : "Off in \(minutes / 60) hour\(minutes > 60 ? "s" : "")") {
                    controller.startSleepTimer(minutes: minutes, for: devices)
                }
            }
        } label: {
            Image(systemName: controller.sleepTimer(for: devices) == nil ? "moon.zzz" : "moon.zzz.fill")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sleep timer")
    }

    // MARK: Brightness

    private var brightnessCard: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "sun.min.fill")
                    .foregroundStyle(.secondary)
                GradientSlider(value: Binding(
                    get: { Double(state.brightness) },
                    set: { new in
                        let pct = Int(new.rounded())
                        if pct != state.brightness { controller.setBrightness(pct, devices) }
                    }
                ), range: 1...100, colors: GradientSlider.brightness)
                Image(systemName: "sun.max.fill")
                    .foregroundStyle(.secondary)
                Text("\(state.brightness)%")
                    .font(.body.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    // MARK: Mode

    private var modePicker: some View {
        Picker("Mode", selection: Binding(
            get: { state.mode },
            set: { mode in
                switch mode {
                case .color: controller.setColor(state.color, devices)
                case .white: controller.setWhite(warm: state.warm, devices)
                case .effect: controller.setEffect(state.effect, speed: state.speed, devices)
                }
            }
        )) {
            ForEach(LightState.Mode.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    private var modeCard: some View {
        switch state.mode {
        case .color: colorCard
        case .white: whiteCard
        case .effect: effectCard
        }
    }

    private var colorCard: some View {
        Card {
            HStack(alignment: .top, spacing: 24) {
                ColorWheel(color: Binding(
                    get: { state.color },
                    set: { controller.setColor($0, devices) }
                ))
                .frame(width: 196, height: 196)

                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 5),
                              alignment: .leading, spacing: 10) {
                        ForEach(ColorSwatch.presets) { swatch in
                            SwatchButton(rgb: swatch.rgb, selected: swatch.rgb == state.color) {
                                controller.setColor(swatch.rgb, devices)
                            }
                            .help(swatch.name)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(state.color.color)
                            .frame(width: 22, height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.15)))
                        Text(state.color.hex)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .frame(minHeight: 196)
            }
        }
    }

    private var whiteCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "snowflake").foregroundStyle(.cyan)
                    GradientSlider(value: Binding(
                        get: { Double(state.warm) },
                        set: { new in
                            let warm = Int(new.rounded())
                            if warm != state.warm { controller.setWhite(warm: warm, devices) }
                        }
                    ), colors: GradientSlider.temperature)
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                }
                HStack(spacing: 8) {
                    ForEach(whitePresets, id: \.warm) { preset in
                        Button {
                            controller.setWhite(warm: preset.warm, devices)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(RGB.whitePoint(warm: preset.warm).color)
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                                Text(preset.name)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(state.warm == preset.warm ? .accentColor : nil)
                    }
                }
                Label(useWhiteLEDs ? "Maximum brightness: the white LEDs are on with RGB on top. Neutral is the brightest."
                                   : "Standard white. Turn on Maximum brightness white in Settings for more light.",
                      systemImage: useWhiteLEDs ? "sun.max.fill" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var effectCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 10)], spacing: 10) {
                    ForEach(MelkProtocol.Effect.allCases) { effect in
                        let selected = state.effect == effect.rawValue
                        Button {
                            controller.setEffect(effect.rawValue, speed: state.speed, devices)
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: effect.symbol)
                                    .font(.title3)
                                    .frame(height: 24)
                                Text(effect.label).font(.callout)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1),
                                              lineWidth: selected ? 2 : 1))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 12) {
                    Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                    GradientSlider(value: Binding(
                        get: { Double(state.speed) },
                        set: { new in
                            let speed = Int(new.rounded())
                            if speed != state.speed { controller.setSpeed(speed, devices) }
                        }
                    ), colors: GradientSlider.speed)
                    Image(systemName: "hare.fill").foregroundStyle(.secondary)
                }
            }
        }
    }
}

private let whitePresets: [(name: String, warm: Int)] = [
    ("Cool", 0), ("Daylight", 25), ("Neutral", 50), ("Soft", 75), ("Warm", 100),
]

/// Rounded tile glowing with the light's current colour.
struct LightBadge: View {
    let state: LightState
    let isOn: Bool
    var size: CGFloat = 58

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(isOn ? AnyShapeStyle(state.displayColor.gradient) : AnyShapeStyle(.quaternary))
                .shadow(color: isOn ? state.displayColor.opacity(0.6) : .clear, radius: 12)
            Image(systemName: isOn ? "lightbulb.fill" : "lightbulb")
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(isOn ? .white : .secondary)
                .shadow(color: .black.opacity(isOn ? 0.25 : 0), radius: 2)
        }
        .frame(width: size, height: size)
    }
}
