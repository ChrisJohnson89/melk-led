//
//  Scenes.swift
//  MelkLED
//
//  A scene is one tap to a look. Two kinds:
//    * look      a static snapshot (colour / white / effect + brightness),
//                usually captured from the lights with "Save Current Look".
//    * sequence  a list of colours the app steps or fades through, optionally
//                looping. Played host-side by MelkController+Playback.
//
//  Every scene is user-editable; a starter set is written on first launch.
//  Persisted to scenes.json. Older step-list scenes are migrated on load.
//

import Foundation
import SwiftUI

struct LightScene: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case look, sequence
        var id: String { rawValue }
        var label: String { self == .look ? "Static look" : "Colour sequence" }
    }

    var id = UUID()
    var name: String
    var symbol: String = "sparkles"
    var kind: Kind = .look
    var look = LightState(isOn: true)
    var sequence = ColorSequence()

    init(id: UUID = UUID(), name: String, symbol: String = "sparkles", kind: Kind = .look,
         look: LightState = LightState(isOn: true), sequence: ColorSequence = ColorSequence()) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.kind = kind
        self.look = look
        self.sequence = sequence
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, kind, look, sequence
        case steps  // legacy step-list format
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: UUID())
        name = try c.decode(String.self, forKey: .name)
        symbol = c.value(.symbol, default: "sparkles")
        if c.contains(.kind) {
            kind = c.value(.kind, default: .look)
            look = c.value(.look, default: LightState(isOn: true))
            sequence = c.value(.sequence, default: ColorSequence())
        } else {
            // Legacy: an ordered list of single-command steps. Folding them in
            // order yields the look the scene ended on.
            let steps = c.value(.steps, default: [LegacyStep]())
            var state = LightState(isOn: true)
            for step in steps { step.fold(into: &state) }
            state.isOn = true
            kind = .look
            look = state
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(kind, forKey: .kind)
        try c.encode(look, forKey: .look)
        try c.encode(sequence, forKey: .sequence)
    }

    /// Fill for the scene's tile: its colour, or the sequence as a gradient.
    var tileFill: AnyShapeStyle {
        switch kind {
        case .look:
            return AnyShapeStyle(look.displayColor)
        case .sequence:
            let colors = sequence.colors.map(\.color)
            return colors.count > 1
                ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                : AnyShapeStyle(colors.first ?? .gray)
        }
    }

    var detail: String {
        switch kind {
        case .look: return look.summary
        case .sequence:
            let n = sequence.colors.count
            return "\(n) colour\(n == 1 ? "" : "s"), \(sequence.transition.label.lowercased())\(sequence.loops ? ", loops" : "")"
        }
    }

    /// SF Symbols offered in the scene editor.
    static let symbolChoices = [
        "sparkles", "film.fill", "tv.fill", "gamecontroller.fill", "book.fill",
        "desktopcomputer", "moon.stars.fill", "bed.double.fill", "sun.max.fill",
        "sun.horizon.fill", "flame.fill", "snowflake", "leaf.fill", "water.waves",
        "cup.and.saucer.fill", "music.note", "party.popper.fill", "heart.fill",
        "pawprint.fill", "theatermasks.fill",
    ]
}

/// Colours the playback engine steps or fades through.
struct ColorSequence: Codable, Hashable {
    enum Transition: String, Codable, CaseIterable, Identifiable {
        case fade, jump
        var id: String { rawValue }
        var label: String { self == .fade ? "Fade" : "Jump" }
    }

    var colors: [RGB] = [RGB(r: 255, g: 0, b: 80), RGB(r: 0, g: 90, b: 255)]
    /// Fade: time to blend into the next colour. Jump: time each colour holds.
    var stepSeconds: Double = 3
    var transition: Transition = .fade
    var loops = true
    var brightness = 100

    init(colors: [RGB] = [RGB(r: 255, g: 0, b: 80), RGB(r: 0, g: 90, b: 255)],
         stepSeconds: Double = 3, transition: Transition = .fade, loops: Bool = true,
         brightness: Int = 100) {
        self.colors = colors
        self.stepSeconds = stepSeconds
        self.transition = transition
        self.loops = loops
        self.brightness = brightness
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ColorSequence()
        colors = c.value(.colors, default: d.colors)
        stepSeconds = c.value(.stepSeconds, default: d.stepSeconds)
        transition = c.value(.transition, default: d.transition)
        loops = c.value(.loops, default: d.loops)
        brightness = c.value(.brightness, default: d.brightness)
    }
}

/// One step of the pre-2.0 scene format, kept only for migration.
private struct LegacyStep: Decodable {
    var op: String
    var r: Int?, g: Int?, b: Int?
    var percent: Int?
    var warm: Int?
    var effectID: Int?

    func fold(into state: inout LightState) {
        switch op {
        case "color": state.apply(.color(RGB(r: r ?? 255, g: g ?? 255, b: b ?? 255)))
        case "brightness": state.apply(.brightness(percent ?? 100))
        case "white": state.apply(.white(warm ?? 50))
        case "effect": state.apply(.effect(effectID ?? MelkProtocol.Effect.rainbowCycle.rawValue))
        case "effectSpeed": state.apply(.speed(percent ?? 50))
        default: break
        }
    }
}

enum StarterScenes {
    /// Written to scenes.json the first time the app runs. All editable.
    static let all: [LightScene] = [
        LightScene(name: "Bright", symbol: "sun.max.fill",
                   look: LightState(isOn: true, mode: .white, warm: 50, brightness: 100)),
        LightScene(name: "Reading", symbol: "book.fill",
                   look: LightState(isOn: true, mode: .white, warm: 75, brightness: 90)),
        LightScene(name: "Movie", symbol: "film.fill",
                   look: LightState(isOn: true, mode: .color, color: RGB(r: 255, g: 80, b: 15), brightness: 20)),
        LightScene(name: "Night", symbol: "moon.stars.fill",
                   look: LightState(isOn: true, mode: .color, color: RGB(r: 255, g: 40, b: 0), brightness: 5)),
        LightScene(name: "Party", symbol: "party.popper.fill",
                   look: LightState(isOn: true, mode: .effect, brightness: 100,
                                    effect: MelkProtocol.Effect.jumpRGB.rawValue, speed: 70)),
        LightScene(name: "Sunset", symbol: "sun.horizon.fill", kind: .sequence,
                   sequence: ColorSequence(colors: [RGB(r: 255, g: 120, b: 20), RGB(r: 255, g: 40, b: 90),
                                                    RGB(r: 140, g: 40, b: 220)],
                                           stepSeconds: 8, transition: .fade, loops: true)),
        LightScene(name: "Ocean", symbol: "water.waves", kind: .sequence,
                   sequence: ColorSequence(colors: [RGB(r: 0, g: 80, b: 255), RGB(r: 0, g: 210, b: 180),
                                                    RGB(r: 0, g: 40, b: 170)],
                                           stepSeconds: 6, transition: .fade, loops: true)),
    ]
}
