//
//  Controls.swift
//  MelkLED
//
//  Small reusable controls: a hue/saturation colour wheel, a slider with a
//  gradient track, and the card container used throughout the panel.
//

import SwiftUI

// MARK: - Card

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.background.secondary))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator.opacity(0.6)))
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack {
            Text(text)
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer()
            trailing
        }
        .padding(.top, 6)
    }
}

// MARK: - Gradient slider

/// A slider drawn over a gradient track. Reports every change while dragging;
/// the BLE outbox coalesces, so no throttling is needed here.
struct GradientSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...100
    var colors: [Color]
    var step: Double = 1

    private let knob: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - knob)
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(.black.opacity(0.12)))
                    .frame(height: 10)
                    .padding(.horizontal, knob / 2 - 5)
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(.black.opacity(0.18)))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(x: usable * min(max(fraction, 0), 1))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let f = min(max((drag.location.x - knob / 2) / usable, 0), 1)
                let raw = range.lowerBound + f * (range.upperBound - range.lowerBound)
                value = (raw / step).rounded() * step
            })
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityValue("\(Int(value))")
        .accessibilityAdjustableAction { direction in
            let delta = (range.upperBound - range.lowerBound) / 20
            switch direction {
            case .increment: value = min(range.upperBound, value + delta)
            case .decrement: value = max(range.lowerBound, value - delta)
            @unknown default: break
            }
        }
    }
}

extension GradientSlider {
    static let brightness: [Color] = [Color(white: 0.18), Color(white: 0.98)]
    static let temperature: [Color] = [RGB.whitePoint(warm: 0).color, .white, RGB.whitePoint(warm: 100).color]
    static let speed: [Color] = [Color.accentColor.opacity(0.25), Color.accentColor]
}

// MARK: - Colour wheel

/// Hue around the rim, saturation from the centre out. Value is fixed at
/// full: brightness is a separate hardware command.
struct ColorWheel: View {
    @Binding var color: RGB

    private static let hues: [Color] = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
        Color(hue: $0, saturation: 1, brightness: 1)
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let hs = color.hueSaturation
            let angle = hs.hue * 2 * .pi
            let thumb = CGPoint(x: center.x + cos(angle) * hs.saturation * radius,
                                y: center.y + sin(angle) * hs.saturation * radius)

            ZStack {
                Circle().fill(AngularGradient(colors: Self.hues, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: radius))
                Circle().strokeBorder(.black.opacity(0.12))
            }
            .frame(width: size, height: size)
            .position(center)

            Circle()
                .fill(color.color)
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .position(thumb)
                .allowsHitTesting(false)
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Circle())
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Circle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        let radius = min(geo.size.width, geo.size.height) / 2
                        let dx = drag.location.x - geo.size.width / 2
                        let dy = drag.location.y - geo.size.height / 2
                        var hue = atan2(dy, dx) / (2 * .pi)
                        if hue < 0 { hue += 1 }
                        let saturation = min(1, (dx * dx + dy * dy).squareRoot() / radius)
                        let picked = RGB(hue: hue, saturation: saturation)
                        if picked != color { color = picked }
                    })
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Colour wheel")
        .accessibilityValue(color.hex)
    }
}

// MARK: - Swatches

struct ColorSwatch: Identifiable {
    let name: String
    let rgb: RGB
    var id: String { name }

    static let presets: [ColorSwatch] = [
        .init(name: "Red", rgb: RGB(r: 255, g: 0, b: 0)),
        .init(name: "Orange", rgb: RGB(r: 255, g: 100, b: 0)),
        .init(name: "Amber", rgb: RGB(r: 255, g: 170, b: 0)),
        .init(name: "Yellow", rgb: RGB(r: 255, g: 255, b: 0)),
        .init(name: "Lime", rgb: RGB(r: 120, g: 255, b: 0)),
        .init(name: "Green", rgb: RGB(r: 0, g: 255, b: 0)),
        .init(name: "Teal", rgb: RGB(r: 0, g: 255, b: 160)),
        .init(name: "Cyan", rgb: RGB(r: 0, g: 255, b: 255)),
        .init(name: "Blue", rgb: RGB(r: 0, g: 0, b: 255)),
        .init(name: "Purple", rgb: RGB(r: 160, g: 0, b: 255)),
        .init(name: "Magenta", rgb: RGB(r: 255, g: 0, b: 255)),
        .init(name: "Pink", rgb: RGB(r: 255, g: 50, b: 150)),
        .init(name: "Full white", rgb: .white),
    ]
}

struct SwatchButton: View {
    let rgb: RGB
    var selected = false
    var size: CGFloat = 26
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(rgb.color)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0).padding(-4))
        }
        .buttonStyle(.plain)
    }
}
