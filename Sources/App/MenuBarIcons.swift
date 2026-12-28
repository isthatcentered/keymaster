import AppKit

@MainActor
enum MenuBarIcons {
    static func icon(for state: KeyboardState) -> NSImage {
        switch state {
        case .on: symbol("keyboard", "Built-in keyboard on")
        case .turningOff, .turningOn: symbol("keyboard.badge.ellipsis", "Switching built-in keyboard")
        case .off: makeDisabledKeyboardIcon()
        }
    }

    private static func symbol(_ name: String, _ description: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description) ?? NSImage()
        image.isTemplate = true
        return image
    }

    /// Draws a crisp template keyboard icon with a bold diagonal slash so the disabled state
    /// is unmistakable at a glance in both Light and Dark macOS menu bars.
    private static func makeDisabledKeyboardIcon() -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let symbol = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Built-in keyboard disabled") else {
                return false
            }

            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
            let configured = symbol.withSymbolConfiguration(config) ?? symbol
            let symSize = configured.size
            let drawRect = NSRect(
                x: (rect.width - symSize.width) / 2.0,
                y: (rect.height - symSize.height) / 2.0,
                width: symSize.width,
                height: symSize.height
            )
            configured.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.55)

            // Clear gap behind diagonal slash for crisp legibility
            NSGraphicsContext.current?.compositingOperation = .clear
            let cutout = NSBezierPath()
            cutout.lineWidth = 3.4
            cutout.lineCapStyle = .round
            cutout.move(to: NSPoint(x: 3.5, y: 2.5))
            cutout.line(to: NSPoint(x: rect.width - 3.5, y: rect.height - 2.5))
            cutout.stroke()

            // Crisp diagonal slash
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.labelColor.setStroke()
            let slash = NSBezierPath()
            slash.lineWidth = 1.8
            slash.lineCapStyle = .round
            slash.move(to: NSPoint(x: 3.5, y: 2.5))
            slash.line(to: NSPoint(x: rect.width - 3.5, y: rect.height - 2.5))
            slash.stroke()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Built-in keyboard disabled"
        return image
    }
}
