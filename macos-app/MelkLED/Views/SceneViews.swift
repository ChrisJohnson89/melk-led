//
//  SceneViews.swift
//  MelkLED
//
//  The scene grid shown under the controls, the tile it uses (shared with
//  the menu bar panel), and the scene editor sheet.
//

import SwiftUI

// MARK: - Grid

struct SceneGrid: View {
    @Environment(MelkController.self) private var controller
    @Environment(Router.self) private var router
    let targets: [MelkDevice]

    private var currentLook: LightState {
        var look = (targets.first { $0.state.isOn } ?? targets.first)?.state ?? LightState()
        look.isOn = true
        return look
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Scenes")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Save Current Look…") {
                        router.newScene(LightScene(name: "", kind: .look, look: currentLook), targets: targets)
                    }
                    Button("New Colour Sequence…") {
                        router.newScene(LightScene(name: "", symbol: "sparkles", kind: .sequence), targets: targets)
                    }
                } label: {
                    Label("New Scene", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(controller.scenes) { scene in
                    let playing = controller.isPlaying(scene)
                    SceneTile(scene: scene, isPlaying: playing) {
                        playing ? controller.stopPlayback() : controller.play(scene, on: targets)
                    }
                    .contextMenu {
                        Button("Edit Scene…") { router.edit(scene, targets: targets) }
                        Button("Duplicate") { controller.duplicateScene(scene) }
                        Divider()
                        Button("Delete Scene", role: .destructive) { controller.deleteScene(scene) }
                    }
                    .help(scene.detail)
                }
            }

            if controller.scenes.isEmpty {
                Text("Set the lights how you like them, then choose New Scene > Save Current Look.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct SceneTile: View {
    let scene: LightScene
    let isPlaying: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                HStack {
                    Image(systemName: isPlaying ? "stop.fill" : scene.symbol)
                        .font(compact ? .body : .title3)
                    Spacer()
                    if scene.kind == .sequence && !compact {
                        Image(systemName: isPlaying ? "waveform" : "repeat")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                    }
                }
                Text(scene.name)
                    .font(compact ? .caption.weight(.semibold) : .callout.weight(.semibold))
                    .lineLimit(1)
                if !compact {
                    Text(isPlaying ? "Playing, click to stop" : scene.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(compact ? 8 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(scene.tileFill)
                    .opacity(0.3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isPlaying ? Color.accentColor : Color.primary.opacity(0.12),
                                  lineWidth: isPlaying ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editor

struct SceneEditorView: View {
    @Environment(MelkController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    @State var draft: LightScene
    let isNew: Bool
    let targets: [MelkDevice]

    private var previewTargets: [MelkDevice] { targets.isEmpty ? controller.devices : targets }
    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (draft.kind == .look || !draft.sequence.colors.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $draft.name, prompt: Text("e.g. Movie Night"))
                    LabeledContent("Icon") {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 6), count: 10), spacing: 6) {
                            ForEach(LightScene.symbolChoices, id: \.self) { symbol in
                                Button {
                                    draft.symbol = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .frame(width: 28, height: 28)
                                        .background(RoundedRectangle(cornerRadius: 6)
                                            .fill(draft.symbol == symbol ? Color.accentColor.opacity(0.25) : .clear))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Picker("Type", selection: $draft.kind) {
                        ForEach(LightScene.Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                switch draft.kind {
                case .look: lookSection
                case .sequence: sequenceSections
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                previewButton
                Button(isNew ? "Create Scene" : "Save") {
                    controller.saveScene(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 540, height: 640)
        .onDisappear {
            if controller.isPlaying(draft) { controller.stopPlayback() }
        }
    }

    // MARK: Look

    private var lookSection: some View {
        Section {
            Picker("Mode", selection: $draft.look.mode) {
                ForEach(LightState.Mode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            switch draft.look.mode {
            case .color:
                HStack(alignment: .top, spacing: 20) {
                    ColorWheel(color: $draft.look.color)
                        .frame(width: 150, height: 150)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 5),
                              alignment: .leading, spacing: 8) {
                        ForEach(ColorSwatch.presets) { swatch in
                            SwatchButton(rgb: swatch.rgb, selected: swatch.rgb == draft.look.color, size: 22) {
                                draft.look.color = swatch.rgb
                            }
                            .help(swatch.name)
                        }
                    }
                }
                .padding(.vertical, 4)
            case .white:
                LabeledContent("Temperature") {
                    GradientSlider(value: $draft.look.warm.asDouble, colors: GradientSlider.temperature)
                }
            case .effect:
                Picker("Effect", selection: $draft.look.effect) {
                    ForEach(MelkProtocol.Effect.allCases) { Text($0.label).tag($0.rawValue) }
                }
                LabeledContent("Speed") {
                    GradientSlider(value: $draft.look.speed.asDouble, colors: GradientSlider.speed)
                }
            }

            LabeledContent("Brightness \(draft.look.brightness)%") {
                GradientSlider(value: $draft.look.brightness.asDouble, range: 1...100,
                               colors: GradientSlider.brightness)
            }
        } header: {
            HStack {
                Text("Look")
                Spacer()
                Button("Use Current Look") {
                    if let state = (previewTargets.first { $0.state.isOn } ?? previewTargets.first)?.state {
                        draft.look = state
                        draft.look.isOn = true
                    }
                }
                .buttonStyle(.link)
                .disabled(previewTargets.isEmpty)
            }
        }
    }

    // MARK: Sequence

    @ViewBuilder
    private var sequenceSections: some View {
        Section {
            ForEach(draft.sequence.colors.indices, id: \.self) { index in
                HStack {
                    ColorPicker("Colour \(index + 1)", selection: Binding(
                        get: { draft.sequence.colors.indices.contains(index) ? draft.sequence.colors[index].color : .white },
                        set: { if draft.sequence.colors.indices.contains(index) { draft.sequence.colors[index] = RGB($0).normalized } }
                    ), supportsOpacity: false)
                    Button {
                        draft.sequence.colors.remove(at: index)
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.sequence.colors.count <= 1)
                    .help("Remove colour")
                }
            }
            .onMove { draft.sequence.colors.move(fromOffsets: $0, toOffset: $1) }

            LabeledContent("Add") {
                HStack(spacing: 6) {
                    ForEach(ColorSwatch.presets) { swatch in
                        SwatchButton(rgb: swatch.rgb, size: 18) {
                            draft.sequence.colors.append(swatch.rgb)
                        }
                        .help("Add \(swatch.name)")
                    }
                }
            }
        } header: {
            Text("Colours, in order")
        }

        Section("Timing") {
            Picker("Transition", selection: $draft.sequence.transition) {
                ForEach(ColorSequence.Transition.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper(value: $draft.sequence.stepSeconds, in: 0.5...600, step: 0.5) {
                LabeledContent(draft.sequence.transition == .fade ? "Fade between colours" : "Hold each colour",
                               value: Self.formatSeconds(draft.sequence.stepSeconds))
            }
            Toggle("Loop until stopped", isOn: $draft.sequence.loops)
            LabeledContent("Brightness \(draft.sequence.brightness)%") {
                GradientSlider(value: $draft.sequence.brightness.asDouble, range: 1...100,
                               colors: GradientSlider.brightness)
            }
        }
    }

    private static func formatSeconds(_ s: Double) -> String {
        s < 60 ? String(format: "%gs", s) : String(format: "%dm %02ds", Int(s) / 60, Int(s) % 60)
    }

    private var previewButton: some View {
        let isPlaying = controller.isPlaying(draft)
        return Button {
            isPlaying ? controller.stopPlayback() : controller.play(draft, on: previewTargets)
        } label: {
            Label(isPlaying ? "Stop" : "Preview", systemImage: isPlaying ? "stop.fill" : "play.fill")
        }
        .disabled(previewTargets.isEmpty || (draft.kind == .sequence && draft.sequence.colors.isEmpty))
        .help("Try it on \(targets.isEmpty ? "all lights" : targets.count == 1 ? targets[0].name : "\(targets.count) lights")")
    }
}

extension Binding where Value == Int {
    /// Bridge an Int to the Double a slider wants.
    var asDouble: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int($0.rounded()) })
    }
}
