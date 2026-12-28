import SwiftUI

/// A small message at the bottom of the screen. It never takes focus or clicks.
@MainActor
final class KanataIndicator {
    enum Message: Equatable { case waiting, ready, off, failed(String) }

    private var panel: NSPanel?
    private var hide: DispatchWorkItem?

    func show(_ message: Message) {
        hide?.cancel()
        let view = NSHostingView(rootView: IndicatorView(message: message))
        let size = view.fittingSize
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = view
        if let screen = NSScreen.main?.visibleFrame {
            let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.minY + 24)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let seconds: Double
        switch message {
        case .waiting: return
        case .ready, .off: seconds = 1.5
        case .failed: seconds = 5
        }
        let hide = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fadeOut() }
        }
        self.hide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hide)
    }

    func fadeOut() {
        panel?.animator().alphaValue = 0
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        return panel
    }
}

private struct IndicatorView: View {
    let message: KanataIndicator.Message

    var body: some View {
        HStack(spacing: 7) {
            switch message {
            case .waiting:
                ProgressView().controlSize(.mini)
                Text("Kanata is starting…")
            case .ready:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Kanata is ready")
            case .off:
                Image(systemName: "power.circle.fill").foregroundStyle(.secondary)
                Text("Kanata is off")
            case .failed(let reason):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(reason)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 13)
        .frame(height: 28)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.12)))
        .fixedSize()
    }
}
