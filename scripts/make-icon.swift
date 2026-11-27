// Renders the Delime app icon in the three iOS variants: a round plate cut in two,
// the halves drawn apart (Macedonian "делиме", "we split").
// Usage: swift scripts/make-icon.swift Delime/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let dir = CommandLine.arguments.dropFirst().first ?? "."
let size = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(background: CGColor?, left: CGColor, right: CGColor, to name: String) throws {
    let s = CGFloat(size)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    if let background {
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    }
    let center = CGPoint(x: s / 2, y: s / 2)
    let radius = s * 0.29
    let gap = s * 0.035      // half the distance between the halves
    let shift = s * 0.035    // the halves slide apart vertically too
    // Left half, raised.
    ctx.setFillColor(left)
    ctx.move(to: CGPoint(x: center.x - gap, y: center.y + shift - radius))
    ctx.addArc(center: CGPoint(x: center.x - gap, y: center.y + shift), radius: radius,
               startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
    ctx.closePath()
    ctx.fillPath()
    // Right half, lowered.
    ctx.setFillColor(right)
    ctx.move(to: CGPoint(x: center.x + gap, y: center.y - shift + radius))
    ctx.addArc(center: CGPoint(x: center.x + gap, y: center.y - shift), radius: radius,
               startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
    ctx.closePath()
    ctx.fillPath()

    guard let image = ctx.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: image)
    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
}

let offWhite = color(0xF3F1EC)
let paleBlue = color(0xBFE3EC)
try render(background: color(0x0B6F8A), left: offWhite, right: paleBlue, to: "AppIcon.png")
try render(background: color(0x0A1B21), left: color(0x43B8D4), right: color(0x2C8BA3), to: "AppIcon-Dark.png")
try render(background: color(0x000000), left: color(0xFFFFFF), right: color(0xB8B8B8), to: "AppIcon-Tinted.png")
