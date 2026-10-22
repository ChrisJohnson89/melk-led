//
//  LightState.swift
//  MelkLED
//
//  The value types the whole app speaks: an RGB colour, the full look of a
//  strip (`LightState`), the high-level commands that change it, and the
//  coalescing outbox the BLE transport drains.
//
//  MELK controllers are write-only in practice, so `LightState` is the app's
//  record of what it last told a strip. It is persisted per device so the UI
//  is right after a relaunch.
//

import Foundation
import SwiftUI

// MARK: - RGB

/// An sRGB colour as the strip understands it: three 0-255 channels.
struct RGB: Codable, Hashable {
    var r: Int
    var g: Int
    var b: Int

    static let white = RGB(r: 255, g: 255, b: 255)

    init(r: Int, g: Int, b: Int) {
        self.r = Self.clamp(r)
        self.g = Self.clamp(g)
        self.b = Self.clamp(b)
    }

    /// A fully saturated-value colour from hue and saturation (both 0...1).
    /// Value is always 1: dimming is the strip's brightness command's job, so
    /// colours are never sent pre-darkened (which would double-dim them).
    init(hue: Double, saturation: Double) {
        let h6 = (hue - hue.rounded(.down)) * 6
        let f = h6 - h6.rounded(.down)
        let s = min(max(saturation, 0), 1)
        let p = 1 - s, q = 1 - s * f, t = 1 - s * (1 - f)
        let (r, g, b): (Double, Double, Double)
        switch Int(h6) % 6 {
        case 0: (r, g, b) = (1, t, p)
        case 1: (r, g, b) = (q, 1, p)
        case 2: (r, g, b) = (p, 1, t)
        case 3: (r, g, b) = (p, q, 1)
        case 4: (r, g, b) = (t, p, 1)
        default: (r, g, b) = (1, p, q)
        }
        self.init(r: Int((r * 255).rounded()), g: Int((g * 255).rounded()), b: Int((b * 255).rounded()))
    }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(r: Int((ns.redComponent * 255).rounded()),
                  g: Int((ns.greenComponent * 255).rounded()),
                  b: Int((ns.blueComponent * 255).rounded()))
    }

    var color: Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }

    /// Hue and saturation (0...1), for placing the colour on a wheel.
    var hueSaturation: (hue: Double, saturation: Double) {
        let rd = Double(r) / 255, gd = Double(g) / 255, bd = Double(b) / 255
        let hi = max(rd, gd, bd), lo = min(rd, gd, bd)
        let delta = hi - lo
        guard hi > 0, delta > 0 else { return (0, 0) }
        var h: Double
        if hi == rd { h = (gd - bd) / delta }
        else if hi == gd { h = 2 + (bd - rd) / delta }
        else { h = 4 + (rd - gd) / delta }
        h /= 6
        if h < 0 { h += 1 }
        return (h, delta / hi)
    }

    /// The same hue at full intensity (brightest channel = 255).
    var normalized: RGB {
        let hi = max(r, g, b)
        guard hi > 0, hi < 255 else { return hi == 0 ? .white : self }
        let k = 255 / Double(hi)
        return RGB(r: Int((Double(r) * k).rounded()), g: Int((Double(g) * k).rounded()), b: Int((Double(b) * k).rounded()))
    }

    /// Linear blend toward `other`; `t` 0 = self, 1 = other.
    func mixed(with other: RGB, _ t: Double) -> RGB {
        func lerp(_ a: Int, _ b: Int) -> Int { Int((Double(a) + Double(b - a) * t).rounded()) }
        return RGB(r: lerp(r, other.r), g: lerp(g, other.g), b: lerp(b, other.b))
    }

    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }

    /// Approximate on-screen colour of a white temperature (0 cool, 100 warm).
    static func whitePoint(warm: Int) -> RGB {
        RGB(r: 205, g: 228, b: 255).mixed(with: RGB(r: 255, g: 176, b: 92), Double(warm) / 100)
    }

    /// RGB laid over the strip's white LEDs in White mode. Neutral is full
    /// RGB white (the strip's maximum output); warm and cool tint the white
    /// toward amber or blue.
    static func whiteLEDTint(warm: Int) -> RGB {
        let w = max(0, min(100, warm))
        return w >= 50
            ? RGB.white.mixed(with: RGB(r: 255, g: 165, b: 70), Double(w - 50) / 50)
            : RGB.white.mixed(with: RGB(r: 160, g: 205, b: 255), Double(50 - w) / 50)
    }

    private static func clamp(_ v: Int) -> Int { max(0, min(255, v)) }
}

// MARK: - LightState

/// Everything the app knows about what a strip is showing.
struct LightState: Codable, Hashable {
    /// The strip shows exactly one of these at a time.
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case color, white, effect
        var id: String { rawValue }

        var label: String {
            switch self {
            case .color: return "Colour"
            case .white: return "White"
            case .effect: return "Effect"
            }
        }
    }

    var isOn = false
    var mode: Mode = .color
    var color: RGB = .white
    var warm = 50                 // white temperature: 0 cool, 100 warm
    var brightness = 100          // 1-100
    var effect = MelkProtocol.Effect.rainbowCycle.rawValue
    var speed = 50                // effect speed 0-100

    init(isOn: Bool = false, mode: Mode = .color, color: RGB = .white, warm: Int = 50,
         brightness: Int = 100, effect: Int = MelkProtocol.Effect.rainbowCycle.rawValue,
         speed: Int = 50) {
        self.isOn = isOn
        self.mode = mode
        self.color = color
        self.warm = warm
        self.brightness = brightness
        self.effect = effect
        self.speed = speed
    }

    // Tolerant decoding: missing keys fall back to defaults so older files load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LightState()
        isOn = c.value(.isOn, default: d.isOn)
        mode = c.value(.mode, default: d.mode)
        color = c.value(.color, default: d.color)
        warm = c.value(.warm, default: d.warm)
        brightness = c.value(.brightness, default: d.brightness)
        effect = c.value(.effect, default: d.effect)
        speed = c.value(.speed, default: d.speed)
    }

    /// Approximate colour this state shows, for tinting the UI.
    var displayColor: Color {
        switch mode {
        case .color: return color.color
        case .white: return RGB.whitePoint(warm: warm).color
        case .effect: return Color(red: 0.62, green: 0.45, blue: 1.0)
        }
    }

    var effectLabel: String {
        MelkProtocol.Effect(rawValue: effect)?.label ?? "Effect \(effect)"
    }

    /// One-line description, e.g. "Warm white, 80%".
    var summary: String {
        guard isOn else { return "Off" }
        let look: String
        switch mode {
        case .color: look = color.hex
        case .white: look = warm >= 66 ? "Warm white" : warm <= 33 ? "Cool white" : "Neutral white"
        case .effect: look = effectLabel
        }
        return "\(look), \(brightness)%"
    }

    /// The command that puts the strip in this state's mode.
    var modeCommand: LightCommand {
        switch mode {
        case .color: return .color(color)
        case .white: return .white(warm)
        case .effect: return .effect(effect)
        }
    }

    /// Commands that reproduce this look on a strip, power first.
    var commands: [LightCommand] {
        var out: [LightCommand] = [.power(true), modeCommand]
        if mode == .effect { out.append(.speed(speed)) }
        out.append(.brightness(brightness))
        return out
    }

    /// Fold a command into the state (optimistic update).
    mutating func apply(_ command: LightCommand) {
        switch command {
        case .power(let on): isOn = on
        case .color(let rgb): color = rgb; mode = .color
        case .white(let w): warm = w; mode = .white
        case .effect(let id): effect = id; mode = .effect
        case .speed(let s): speed = s
        case .brightness(let b): brightness = b
        }
    }
}

// MARK: - Commands

/// One high-level instruction for a strip.
enum LightCommand: Hashable {
    case power(Bool)
    case color(RGB)
    case white(Int)
    case effect(Int)
    case speed(Int)
    case brightness(Int)

    /// Commands in the same slot overwrite each other on the strip, so a newer
    /// queued one makes an older one pointless. Colour, white and effect share
    /// a slot because the strip shows exactly one of them.
    enum Slot: Hashable { case power, mode, speed, brightness }

    var slot: Slot {
        switch self {
        case .power: return .power
        case .color, .white, .effect: return .mode
        case .speed: return .speed
        case .brightness: return .brightness
        }
    }

    /// Whether sending this to a strip that is off should power it on first.
    var turnsOn: Bool {
        switch self {
        case .color, .white, .effect, .brightness: return true
        case .power, .speed: return false
        }
    }

    /// The command's own 9-byte frame. White here is the temperature-only
    /// frame; the white-LED path needs per-strip context, so
    /// MelkController builds those frames itself.
    var frame: Data {
        switch self {
        case .power(let on): return MelkProtocol.power(on: on)
        case .color(let rgb): return MelkProtocol.color(r: rgb.r, g: rgb.g, b: rgb.b)
        case .white(let warm): return MelkProtocol.colorTemperature(warmPercent: warm)
        case .effect(let id): return MelkProtocol.effect(id: id)
        case .speed(let s): return MelkProtocol.effectSpeed(percent: s)
        case .brightness(let b): return MelkProtocol.brightness(percent: b)
        }
    }
}

extension LightCommand {
    /// The frames to write for this command on a strip, tracking its white
    /// LEDs. White mode switches them on (once per connection, unless already
    /// known on) and lays an RGB tint over them; any other mode needs them
    /// off, and power off is the only thing that clears them, so leaving
    /// White mode costs a quick off/on.
    func frames(useWhiteLEDs: Bool, whiteLEDsOn: inout Bool, whiteLEDsVerified: inout Bool) -> [Data] {
        func clearing() -> [Data] {
            guard whiteLEDsOn else { return [] }
            whiteLEDsOn = false
            return [MelkProtocol.power(on: false), MelkProtocol.power(on: true)]
        }
        switch self {
        case .power(let on):
            if !on { whiteLEDsOn = false }
            return [frame]
        case .white(let warm) where useWhiteLEDs:
            let lead = whiteLEDsOn && whiteLEDsVerified ? [] : [MelkProtocol.whiteLEDs()]
            whiteLEDsOn = true
            whiteLEDsVerified = true
            let tint = RGB.whiteLEDTint(warm: warm)
            return lead + [MelkProtocol.color(r: tint.r, g: tint.g, b: tint.b)]
        case .white, .color, .effect:
            return clearing() + [frame]
        case .speed, .brightness:
            return [frame]
        }
    }
}

/// Per-device queue of commands waiting for the radio. Pushing a command
/// replaces any queued command in the same slot (latest value wins) and moves
/// it to the back, so a slider drag never builds a backlog and the most recent
/// intent is always delivered last.
struct Outbox {
    private(set) var items: [LightCommand] = []

    var isEmpty: Bool { items.isEmpty }

    mutating func push(_ command: LightCommand) {
        items.removeAll { $0.slot == command.slot }
        items.append(command)
    }

    mutating func pop() -> LightCommand? {
        items.isEmpty ? nil : items.removeFirst()
    }

    mutating func removeAll() { items.removeAll() }
}

// MARK: - Decoding helper

extension KeyedDecodingContainer {
    /// Decode a key if present and valid, otherwise return `fallback`.
    func value<T: Decodable>(_ key: Key, default fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}
