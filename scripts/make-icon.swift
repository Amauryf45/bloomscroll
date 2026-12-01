// Draws the app icon: a warm five-petal flower above three chevrons pointing down, on a dark ground.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit
import CoreGraphics

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let s = CGFloat(size)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
                                            CGFloat(hex & 0xFF) / 255, alpha])!
}

// Ground: deep night, lighter towards the top.
let ground = CGGradient(colorsSpace: space, colors: [rgb(0x2A1B4A), rgb(0x14101F), rgb(0x0B0B10)] as CFArray,
                        locations: [0, 0.55, 1])!
context.drawLinearGradient(ground, start: CGPoint(x: s / 2, y: s), end: CGPoint(x: s / 2, y: 0), options: [])

// The flower sits in the upper part; below it, chevrons point down like a "keep scrolling" hint
// and double as its leaves.
let centre = CGPoint(x: s / 2, y: s * 0.63)

let glow = CGGradient(colorsSpace: space, colors: [rgb(0xFA7333, 0.40), rgb(0xF0509A, 0.12), rgb(0x000000, 0)] as CFArray,
                      locations: [0, 0.5, 1])!
context.drawRadialGradient(glow, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: s * 0.5, options: [])

// Chevrons, fading as they go down.
context.setLineCap(.round)
context.setLineJoin(.round)
context.setLineWidth(s * 0.05)
for (index, alpha) in [1.0, 0.55, 0.25].enumerated() {
    let tip = s * (0.285 - 0.095 * CGFloat(index))
    let half = s * 0.115
    context.setStrokeColor(rgb(0x3FD6A0, CGFloat(alpha)))
    context.move(to: CGPoint(x: s / 2 - half, y: tip + half * 0.55))
    context.addLine(to: CGPoint(x: s / 2, y: tip))
    context.addLine(to: CGPoint(x: s / 2 + half, y: tip + half * 0.55))
    context.strokePath()
}

// Five warm petals, lighter where they overlap.
let petals = 5
let length = s * 0.285
let width = s * 0.19

func petalPath() -> CGPath {
    // A petal pointing up from the origin: narrow at the base, round at the tip.
    let path = CGMutablePath()
    path.move(to: .zero)
    path.addCurve(to: CGPoint(x: 0, y: length), control1: CGPoint(x: width, y: length * 0.25),
                  control2: CGPoint(x: width * 0.9, y: length * 0.98))
    path.addCurve(to: .zero, control1: CGPoint(x: -width * 0.9, y: length * 0.98),
                  control2: CGPoint(x: -width, y: length * 0.25))
    path.closeSubpath()
    return path
}

context.setBlendMode(.screen)
for index in 0..<petals {
    context.saveGState()
    context.translateBy(x: centre.x, y: centre.y)
    context.rotate(by: CGFloat(index) * 2 * .pi / CGFloat(petals))
    context.addPath(petalPath())
    context.clip()
    let fill = CGGradient(colorsSpace: space, colors: [rgb(0xFFB347, 0.95), rgb(0xFA7333, 0.92), rgb(0xF0509A, 0.9)] as CFArray,
                          locations: [0, 0.45, 1])!
    context.drawLinearGradient(fill, start: .zero, end: CGPoint(x: 0, y: length), options: [])
    context.restoreGState()
}

// The heart of the flower.
context.setBlendMode(.normal)
let heart = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF), rgb(0xFFF1C9), rgb(0xFFD27A, 0)] as CFArray,
                       locations: [0, 0.6, 1])!
context.drawRadialGradient(heart, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: s * 0.075, options: [])

let image = context.makeImage()!
let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
                                  : "App/Assets.xcassets/AppIcon.appiconset/icon.png")
try! data.write(to: output)
print("Icon written to \(output.path)")
