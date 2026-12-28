import SwiftUI

/// A small message at the bottom of the screen. It never takes focus or clicks.
@MainActor
final class KanataIndicator {
    enum Message { case waiting, ready, failed }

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

        guard message != .waiting else { return }
        let hide = DispatchWorkItem {
            MainActor.assumeIsolated { panel.animator().alphaValue = 0 }
        }
        self.hide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + (message == .ready ? 1.5 : 5), execute: hide)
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
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Kanata hasn't picked up every keyboard")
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
