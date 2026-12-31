#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
        green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx

    // The design below uses a 188-unit square with its origin at the top left.
    // On the canvas it takes 824 of 1024 points, as macOS icons do.
    let transform = NSAffineTransform()
    transform.translateX(by: size * 100 / 1024, yBy: size * 924 / 1024)
    transform.scaleX(by: size * 824 / 1024 / 188, yBy: -size * 824 / 1024 / 188)
    transform.concat()

    let gapColor = color(0x2B1216)
    let blue = color(0x2F9FE8)
    let cream = color(0xFDF8EE)
    let yellow = color(0xF4B223)
    let red = color(0xAD2F3B)

    // Outline
    let outline = NSBezierPath()
    outline.move(to: NSPoint(x: 46, y: 0))
    outline.line(to: NSPoint(x: 142, y: 0))
    outline.curve(to: NSPoint(x: 188, y: 46), controlPoint1: NSPoint(x: 173, y: 0), controlPoint2: NSPoint(x: 188, y: 15))
    outline.line(to: NSPoint(x: 188, y: 142))
    outline.curve(to: NSPoint(x: 142, y: 188), controlPoint1: NSPoint(x: 188, y: 173), controlPoint2: NSPoint(x: 173, y: 188))
    outline.line(to: NSPoint(x: 46, y: 188))
    outline.curve(to: NSPoint(x: 0, y: 142), controlPoint1: NSPoint(x: 15, y: 188), controlPoint2: NSPoint(x: 0, y: 173))
    outline.line(to: NSPoint(x: 0, y: 46))
    outline.curve(to: NSPoint(x: 46, y: 0), controlPoint1: NSPoint(x: 0, y: 15), controlPoint2: NSPoint(x: 15, y: 0))
    outline.close()
    outline.addClip()
    gapColor.setFill()
    outline.fill()

    // Keys, cropped by the outline
    func key(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 100, _ fill: NSColor) {
        fill.setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: 100), xRadius: 8, yRadius: 8).fill()
    }
    for x: CGFloat in [-80, 26, 132] { key(x, -70, blue) }
    for x: CGFloat in [-62, 150] { key(x, 36, blue) }
    key(44, 36, cream)
    key(-90, 142, blue)
    key(16, 142, width: 200, yellow)

    // The letter K, 56 units high, centred on the cream key
    let letter = NSBezierPath()
    let points: [(CGFloat, CGFloat)] = [
        (0, 0), (20, 0), (20, 46), (50, 0), (75, 0), (46.5, 43), (79, 100), (54, 100), (32, 61), (20, 79), (20, 100), (0, 100),
    ]
    for (index, point) in points.enumerated() {
        let position = NSPoint(x: 94 + (point.0 - 39.5) * 0.56, y: 86 + (point.1 - 50) * 0.56)
        if index == 0 { letter.move(to: position) } else { letter.line(to: position) }
    }
    letter.close()
    red.setFill()
    letter.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in sizes {
    guard let png = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}
