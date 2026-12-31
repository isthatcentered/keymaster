import SwiftUI

/// What the pop-up shows.
struct PopupContent: Equatable {
    enum Status { case connecting, starting, ready, off, cantStart, notRemapped, disconnected }

    struct Keyboard: Equatable {
        let name: String
        let status: Status
    }

    enum Notice: Equatable {
        case turnsOn(inSeconds: Double)
        case problem(String?, button: String)
    }

    /// External keyboards. Without any, the pop-up shows just Kanata, with no switch: turning off
    /// the only keyboard would lock you out.
    var keyboards: [Keyboard] = []
    var kanata = Status.ready
    var builtInIsOn = true
    var builtInIsChanging = false
    var notice: Notice?
}

/// A small panel at the bottom of the screen. It takes clicks but never the keyboard focus, so
/// typing goes on undisturbed and cannot press its buttons.
@MainActor
final class Popup {
    static let countdownSeconds = 10.0
    /// How far it slides, up as it appears and down as it goes.
    private static let slide = 46.0

    private let model = PopupModel()
    private lazy var panel = makePanel()
    var content: PopupContent { model.content }
    private(set) var isVisible = false
    private var pointerAtStart: NSPoint?
    /// Where the pop-up rests once it has slid in.
    private var restingFrame = NSRect.zero

    init(onSwitch: @escaping () -> Void, onButton: @escaping () -> Void, onClick: @escaping () -> Void) {
        model.onSwitch = onSwitch
        model.onButton = onButton
        model.onClick = onClick
    }

    func show(_ content: PopupContent) {
        if model.content != content || !isVisible {
            model.content = content
            let size = PopupView.size(of: content)
            if let screen = (isVisible ? currentScreen : nil) ?? NSScreen.main {
                let origin = NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 24)
                let frame = NSRect(origin: origin, size: size)
                // The countdown changes the content all the time: only a new frame may cut a slide short.
                if isVisible, frame != restingFrame {
                    move(to: frame, alpha: 1, duration: 0)
                    panel.invalidateShadow()
                }
                restingFrame = frame
            }
        }
        guard !isVisible else { return }
        isVisible = true
        pointerAtStart = NSEvent.mouseLocation
        panel.ignoresMouseEvents = false
        if panel.alphaValue == 0 {
            panel.setFrame(loweredFrame, display: true)
            panel.invalidateShadow()
        }
        panel.orderFrontRegardless()
        move(to: restingFrame, alpha: 1, duration: 0.3)
    }

    func fadeOut() {
        guard isVisible else { return }
        isVisible = false
        panel.ignoresMouseEvents = true
        move(to: loweredFrame, alpha: 0, duration: 0.3)
    }

    /// Not the panel's own answer: that can be the display below while the pop-up slides.
    private var currentScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSPoint(x: restingFrame.midX, y: restingFrame.midY)) }
    }

    private var loweredFrame: NSRect {
        let isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return restingFrame.offsetBy(dx: 0, dy: isStill ? 0 : -Self.slide)
    }

    private func move(to frame: NSRect, alpha: Double, duration: Double) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: alpha == 1 ? .easeOut : .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = alpha
        }
    }

    /// Whether the pointer was moved onto the pop-up. One that merely was there already must not
    /// keep the pop-up open or stop its countdown.
    var isPointedAt: Bool {
        let pointer = NSEvent.mouseLocation
        if pointer != pointerAtStart { pointerAtStart = nil }
        return isVisible && pointerAtStart == nil && panel.frame.contains(pointer)
    }

    private func makePanel() -> NSPanel {
        let panel = UnfocusablePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.alphaValue = 0
        panel.contentView = FirstClickHostingView(rootView: PopupView(model: model))
        return panel
    }
}

private final class UnfocusablePanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

/// Buttons work on the first click, although the panel is never focused.
private final class FirstClickHostingView: NSHostingView<PopupView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class PopupModel: ObservableObject {
    @Published var content = PopupContent()
    var onSwitch: () -> Void = {}
    var onButton: () -> Void = {}
    var onClick: () -> Void = {}
}

private struct PopupView: View {
    @ObservedObject var model: PopupModel

    private static let rowHeight = 34.0

    static func size(of content: PopupContent) -> NSSize {
        let rows = (content.keyboards.isEmpty ? 1 : content.keyboards.count + 1) + (content.notice == nil ? 0 : 1)
        var isNarrow = content.keyboards.isEmpty
        if case .problem(.some, _) = content.notice { isNarrow = false }
        return NSSize(width: isNarrow ? 204 : 296, height: Double(rows) * rowHeight + 8)
    }

    var body: some View {
        let content = model.content
        VStack(spacing: 0) {
            if content.keyboards.isEmpty {
                row("keyboard", "Kanata") { StatusView(status: content.kanata, isShort: true) }
            } else {
                ForEach(content.keyboards, id: \.name) { keyboard in
                    row("keyboard", keyboard.name) { StatusView(status: keyboard.status, isShort: false) }
                }
                Toggle(isOn: Binding(get: { content.builtInIsOn }, set: { _ in model.onSwitch() })) {
                    label("laptopcomputer", "MacBook keyboard")
                }
                .toggleStyle(PopupSwitchStyle())
                .disabled(content.builtInIsChanging)
                .frame(height: Self.rowHeight)
            }
            switch content.notice {
            case .turnsOn(let seconds):
                notice("Keep Off") {
                    Text("Turns on in \(max(1, Int(seconds.rounded(.up)))) s").monospacedDigit()
                }
            case .problem(let text, let button):
                notice(button) {
                    if let text {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).frame(width: 18)
                        Text(text)
                    }
                }
            case nil: EmptyView()
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .bottomLeading) {
            if case .turnsOn(let seconds) = content.notice { CountdownBar(fraction: seconds / Popup.countdownSeconds) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.12)))
        .contentShape(Rectangle())
        .onTapGesture { model.onClick() }
    }

    private func label(_ symbol: String, _ name: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 20)
            Text(name).lineLimit(1).truncationMode(.tail)
        }
    }

    private func row(_ symbol: String, _ name: String, @ViewBuilder status: () -> some View) -> some View {
        HStack(spacing: 8) {
            label(symbol, name)
            Spacer(minLength: 0)
            status().fixedSize()
        }
        .frame(height: Self.rowHeight)
    }

    private func notice(_ button: String, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: 8) {
            text()
            Spacer(minLength: 0)
            Button(button) { model.onButton() }.buttonStyle(PopupButtonStyle())
        }
        .lineLimit(1)
        .frame(height: Self.rowHeight)
    }
}

private struct StatusView: View {
    let status: PopupContent.Status
    /// Next to the word "Kanata", there is no need to repeat it.
    let isShort: Bool

    var body: some View {
        HStack(spacing: 7) {
            Text(text).font(.system(size: 12)).foregroundStyle(isProblem ? .primary : .secondary)
            switch status {
            case .connecting, .starting: ProgressView().controlSize(.small).scaleEffect(0.9).frame(width: 18)
            case .ready: icon("checkmark.circle.fill").foregroundStyle(.green)
            case .off: icon("minus.circle").foregroundStyle(.secondary)
            case .cantStart, .notRemapped: icon("exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .disconnected: EmptyView()
            }
        }
    }

    private var isProblem: Bool { status == .cantStart || status == .notRemapped }

    private var text: String {
        switch status {
        case .connecting: "Connecting"
        case .starting: isShort ? "Starting" : "Kanata starting"
        case .ready: isShort ? "Ready" : "Kanata ready"
        case .off: isShort ? "Off" : "Kanata off"
        case .cantStart: isShort ? "Can’t start" : "Kanata can’t start"
        case .notRemapped: isShort ? "Not ready" : "Not remapped"
        case .disconnected: "Disconnected"
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15)).frame(width: 18)
    }
}

/// Empties as the time runs out.
private struct CountdownBar: View {
    let fraction: Double

    var body: some View {
        Rectangle().fill(.primary.opacity(0.12))
            .overlay {
                Rectangle().fill(.blue)
                    .scaleEffect(x: max(0, fraction), anchor: .leading)
                    .animation(.linear(duration: 0.1), value: fraction)
            }
            .frame(height: 4)
    }
}

/// macOS draws its own switch grey in a window without focus, which this one never has.
private struct PopupSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
            Spacer(minLength: 0)
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(.green) : AnyShapeStyle(.primary.opacity(0.18)))
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).shadow(radius: 1, y: 1).padding(2)
                }
                .frame(width: 42, height: 25)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Capsule())
                .onTapGesture { if isEnabled { configuration.isOn.toggle() } }
                .animation(.easeOut(duration: 0.2), value: configuration.isOn)
        }
    }
}

private struct PopupButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(.primary.opacity(configuration.isPressed ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 7))
    }
}
