import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders the MelkLED app icon at 1024x1024 (macOS icon grid: 824pt body
// centred with a 100pt margin, soft drop shadow underneath): a lit LED
// strip arcing across a dark indigo tile.
//
// Regenerate the asset catalog sizes:
//   swiftc -O -o /tmp/render-icon macos-app/Tools/render-icon.swift
//   /tmp/render-icon /tmp/icon_1024.png
//   for px in 16 32 64 128 256 512 1024; do
//     sips -z $px $px /tmp/icon_1024.png \
//       --out macos-app/MelkLED/Assets.xcassets/AppIcon.appiconset/icon_$px.png
//   done
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}
func hsv(_ h: CGFloat, _ s: CGFloat, _ v: CGFloat, _ a: CGFloat = 1) -> CGColor {
    let h6 = (h - floor(h)) * 6, f = h6 - floor(h6)
    let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
    let c: (CGFloat, CGFloat, CGFloat)
    switch Int(h6) % 6 {
    case 0: c = (v, t, p); case 1: c = (q, v, p); case 2: c = (p, v, t)
    case 3: c = (p, q, v); case 4: c = (t, p, v); default: c = (v, p, q)
    }
    return rgb(c.0, c.1, c.2, a)
}

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let tile = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0, 0, 0, 0.45))
ctx.addPath(tile); ctx.setFillColor(rgb(0.07, 0.06, 0.16)); ctx.fillPath()
ctx.restoreGState()

// Background: deep indigo, a little lighter at the top.
ctx.saveGState()
ctx.addPath(tile); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [rgb(0.20, 0.15, 0.42), rgb(0.08, 0.06, 0.20), rgb(0.04, 0.03, 0.10)] as CFArray,
                    locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// LED arc geometry
let center = CGPoint(x: 512, y: 265)
let radius: CGFloat = 330
let startAngle: CGFloat = 158 * .pi / 180, endAngle: CGFloat = 22 * .pi / 180
let ledCount = 8
func point(_ angle: CGFloat, _ r: CGFloat = radius) -> CGPoint {
    CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
}

// Ambient bloom: the room lit by the strip.
ctx.setBlendMode(.screen)
for i in 0..<ledCount {
    let f = CGFloat(i) / CGFloat(ledCount - 1)
    let ang = startAngle + (endAngle - startAngle) * f
    let p = point(ang, radius - 40)
    let g = CGGradient(colorsSpace: cs, colors: [hsv(0.0 + f * 0.83, 0.9, 1, 0.20), hsv(f * 0.83, 0.9, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: 210, options: [])
}
ctx.setBlendMode(.normal)

// Strip tape
let tape = CGMutablePath()
tape.addArc(center: center, radius: radius, startAngle: startAngle + 0.07, endAngle: endAngle - 0.07, clockwise: true)
ctx.saveGState()
ctx.addPath(tape)
ctx.setLineWidth(84); ctx.setLineCap(.round)
ctx.setStrokeColor(rgb(0.88, 0.87, 0.94))
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0, 0, 0, 0.5))
ctx.strokePath()
ctx.restoreGState()
// Copper trace line along the tape
ctx.addPath(tape); ctx.setLineWidth(6); ctx.setStrokeColor(rgb(0.80, 0.62, 0.40, 0.55)); ctx.strokePath()

// LEDs: SMD chips with a hot core and a coloured halo.
for i in 0..<ledCount {
    let f = CGFloat(i) / CGFloat(ledCount - 1)
    let hue = f * 0.83
    let ang = startAngle + (endAngle - startAngle) * f
    let p = point(ang)

    ctx.setBlendMode(.screen)
    let halo = CGGradient(colorsSpace: cs, colors: [hsv(hue, 0.85, 1, 0.95), hsv(hue, 0.9, 1, 0.35), hsv(hue, 0.9, 1, 0)] as CFArray,
                          locations: [0, 0.35, 1])!
    ctx.drawRadialGradient(halo, startCenter: p, startRadius: 0, endCenter: p, endRadius: 120, options: [])
    ctx.setBlendMode(.normal)

    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y)
    ctx.rotate(by: ang - .pi / 2)
    let chip = CGPath(roundedRect: CGRect(x: -27, y: -27, width: 54, height: 54), cornerWidth: 11, cornerHeight: 11, transform: nil)
    ctx.addPath(chip); ctx.setFillColor(hsv(hue, 0.75, 1)); ctx.fillPath()
    let core = CGGradient(colorsSpace: cs, colors: [rgb(1, 1, 1, 1), hsv(hue, 0.4, 1, 0.9), hsv(hue, 0.8, 1, 0)] as CFArray,
                          locations: [0, 0.45, 1])!
    ctx.addPath(chip); ctx.clip()
    ctx.drawRadialGradient(core, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 31, options: [])
    ctx.restoreGState()
}

// Top sheen
let sheen = CGGradient(colorsSpace: cs, colors: [rgb(1, 1, 1, 0.10), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
ctx.restoreGState()

// Hairline edge
ctx.addPath(tile); ctx.setLineWidth(2); ctx.setStrokeColor(rgb(1, 1, 1, 0.12)); ctx.strokePath()

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
