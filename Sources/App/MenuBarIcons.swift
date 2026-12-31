import AppKit

/// The app's logo in one color, so that it suits light and dark menu bars.
@MainActor
enum MenuBarIcons {
    static func icon(for state: KeyboardState) -> NSImage {
        switch state {
        case .on: logo("Built-in keyboard on")
        case .turningOff, .turningOn: logo("Switching built-in keyboard", opacity: 0.4)
        case .off: logo("Built-in keyboard off", isCrossedOut: true)
        }
    }

    private static func logo(_ description: String, opacity: Double = 1, isCrossedOut: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.withAlphaComponent(opacity).set()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 16, height: 16), xRadius: 4, yRadius: 4).addClip()
            // The keys around the K, cropped by the outline
            for (x, y, width) in [(-9.0, 4.0, 12.0), (15, 4, 12), (-9, 15, 21), (13, 15, 12), (-9, -9, 36)] {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: y == 4 ? 10 : 12), xRadius: 1, yRadius: 1).fill()
            }
            kKey.fill()
            NSGraphicsContext.restoreGraphicsState()

            if isCrossedOut {
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: 1.5, y: 1.5))
                slash.line(to: NSPoint(x: 16.5, y: 16.5))
                slash.lineCapStyle = .round
                // First a wider gap around it
                NSGraphicsContext.current?.compositingOperation = .clear
                slash.lineWidth = 3.8
                slash.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                slash.lineWidth = 1.6
                slash.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// A key with the letter K cut out. The letter is the one in scripts/generate-icon.swift.
    private static var kKey: NSBezierPath {
        let key = NSBezierPath(roundedRect: NSRect(x: 4, y: 4, width: 10, height: 10), xRadius: 1, yRadius: 1)
        let letter: [(x: Double, y: Double)] = [
            (0, 0), (20, 0), (20, 46), (50, 0), (75, 0), (46.5, 43), (79, 100), (54, 100), (32, 61), (20, 79), (20, 100), (0, 100),
        ]
        for (index, point) in letter.enumerated() {
            let position = NSPoint(x: 6.5 + point.x * 0.07, y: 12.5 - point.y * 0.07)
            if index == 0 { key.move(to: position) } else { key.line(to: position) }
        }
        key.close()
        key.windingRule = .evenOdd
        return key
    }
}
