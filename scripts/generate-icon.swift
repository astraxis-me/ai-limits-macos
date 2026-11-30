import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate-icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: CommandLine.arguments[1])

func renderPNG(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.06
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let corner = s * 0.22
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: corner, yRadius: corner)

    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.07, green: 0.09, blue: 0.14, alpha: 1.0),
        NSColor(srgbRed: 0.11, green: 0.16, blue: 0.25, alpha: 1.0)
    ])
    gradient?.draw(in: bgPath, angle: -45)

    NSColor.white.withAlphaComponent(0.16).setStroke()
    bgPath.lineWidth = max(1, s * 0.015)
    bgPath.stroke()

    let center = NSPoint(x: s / 2.0, y: s / 2.0)

    // Outer track (Weekly)
    let outerRadius = s * 0.30
    let outerTrack = NSBezierPath()
    outerTrack.appendArc(withCenter: center, radius: outerRadius, startAngle: 225, endAngle: -45, clockwise: true)
    outerTrack.lineWidth = max(1.2, s * 0.065)
    outerTrack.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.12).setStroke()
    outerTrack.stroke()

    let outerFill = NSBezierPath()
    outerFill.appendArc(withCenter: center, radius: outerRadius, startAngle: 225, endAngle: 10, clockwise: true)
    outerFill.lineWidth = max(1.2, s * 0.065)
    outerFill.lineCapStyle = .round
    NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1.0).setStroke()
    outerFill.stroke()

    // Inner track (5-hour)
    let innerRadius = s * 0.19
    let innerTrack = NSBezierPath()
    innerTrack.appendArc(withCenter: center, radius: innerRadius, startAngle: 225, endAngle: -45, clockwise: true)
    innerTrack.lineWidth = max(1.0, s * 0.06)
    innerTrack.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.12).setStroke()
    innerTrack.stroke()

    let innerFill = NSBezierPath()
    innerFill.appendArc(withCenter: center, radius: innerRadius, startAngle: 225, endAngle: -20, clockwise: true)
    innerFill.lineWidth = max(1.0, s * 0.06)
    innerFill.lineCapStyle = .round
    NSColor(srgbRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0).setStroke()
    innerFill.stroke()

    // Center dot
    let dotRadius = max(0.8, s * 0.045)
    let dot = NSBezierPath(ovalIn: NSRect(
        x: center.x - dotRadius,
        y: center.y - dotRadius,
        width: dotRadius * 2,
        height: dotRadius * 2
    ))
    NSColor.white.withAlphaComponent(0.9).setFill()
    dot.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let entries: [(Int, String)] = [
    (16, "icp4"),
    (32, "icp5"),
    (32, "ic11"),
    (64, "ic12"),
    (128, "ic07"),
    (256, "ic13"),
    (256, "ic08"),
    (512, "ic14"),
    (512, "ic09"),
    (1024, "ic10")
]

var chunks = Data()
for (size, typeCode) in entries {
    guard let png = renderPNG(size: size),
          let typeData = typeCode.data(using: .ascii),
          typeData.count == 4 else {
        fputs("Failed to render icon size \(size)\n", stderr)
        exit(1)
    }
    chunks.append(typeData)
    appendUInt32BE(&chunks, UInt32(8 + png.count))
    chunks.append(png)
}

var icns = Data("icns".utf8)
appendUInt32BE(&icns, UInt32(8 + chunks.count))
icns.append(chunks)

try icns.write(to: outURL, options: [.atomic])
