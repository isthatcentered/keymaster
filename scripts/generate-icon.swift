#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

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

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = cardRect.width * 0.22

    // Dark slate gradient squircle background
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.17, blue: 0.23, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
    )
    gradient?.draw(in: bgPath, angle: -90)

    // Subtle border
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.012)
    bgPath.stroke()

    // Keyboard body silhouette
    let kbW = cardRect.width * 0.68
    let kbH = cardRect.height * 0.40
    let kbRect = NSRect(
        x: (size - kbW) / 2.0,
        y: (size - kbH) / 2.0,
        width: kbW,
        height: kbH
    )
    let kbPath = NSBezierPath(roundedRect: kbRect, xRadius: kbH * 0.16, yRadius: kbH * 0.16)
    NSColor(calibratedWhite: 0.94, alpha: 0.95).setFill()
    kbPath.fill()

    // Keycap cutouts
    NSColor(calibratedRed: 0.12, green: 0.15, blue: 0.20, alpha: 1.0).setFill()
    let rows = 3
    let cols = 7
    let padX = kbW * 0.08
    let padY = kbH * 0.14
    let gap = kbW * 0.028
    let keyW = (kbW - padX * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
    let keyH = (kbH - padY * 2 - gap * CGFloat(rows - 1)) / CGFloat(rows)

    for r in 0..<rows {
        let y = kbRect.minY + padY + CGFloat(r) * (keyH + gap)
        if r == 0 {
            // Spacebar row
            let spaceW = kbW * 0.44
            let spaceRect = NSRect(x: kbRect.midX - spaceW / 2.0, y: y, width: spaceW, height: keyH)
            NSBezierPath(roundedRect: spaceRect, xRadius: keyH * 0.25, yRadius: keyH * 0.25).fill()
        } else {
            for c in 0..<cols {
                let x = kbRect.minX + padX + CGFloat(c) * (keyW + gap)
                let kRect = NSRect(x: x, y: y, width: keyW, height: keyH)
                NSBezierPath(roundedRect: kRect, xRadius: keyH * 0.25, yRadius: keyH * 0.25).fill()
            }
        }
    }

    // Accent diagonal slash (indigo-blue/amber shield feel)
    let slashStart = NSPoint(x: cardRect.minX + cardRect.width * 0.20, y: cardRect.minY + cardRect.height * 0.20)
    let slashEnd = NSPoint(x: cardRect.maxX - cardRect.width * 0.20, y: cardRect.maxY - cardRect.height * 0.20)

    NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.16, alpha: 1.0).setStroke()
    let outline = NSBezierPath()
    outline.lineWidth = max(2.0, size * 0.095)
    outline.lineCapStyle = .round
    outline.move(to: slashStart)
    outline.line(to: slashEnd)
    outline.stroke()

    NSColor(calibratedRed: 0.98, green: 0.45, blue: 0.32, alpha: 1.0).setStroke()
    let slash = NSBezierPath()
    slash.lineWidth = max(1.5, size * 0.055)
    slash.lineCapStyle = .round
    slash.move(to: slashStart)
    slash.line(to: slashEnd)
    slash.stroke()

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
