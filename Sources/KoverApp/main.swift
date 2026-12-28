import AppKit
import ServiceManagement

enum KeyboardState { case on, turningOff, off, turningOn }

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var watcher: KeyboardWatcher?
    private var connection: HelperConnection?
    private let indicator = KanataIndicator()
    private var indicatorTimer: Timer?
    private var state = KeyboardState.on { didSet { updateStatusItem() } }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusItem()
        watcher = KeyboardWatcher { [weak self] in
            self?.showKanataProgress()
        } onIgnoredKeyboard: {
            _ = HelperConnection(command: "reload")
        }
    }

    // MARK: Built-in keyboard

    @objc private func toggle() {
        switch state {
        case .on:
            state = .turningOff
            showKanataProgress()
            connection = HelperConnection(command: "off") { [weak self] reply in
                if reply == "ok" { self?.state = .off } else { self?.showError(reply) }
            } onClose: { [weak self] in
                self?.connection = nil
                self?.state = .on
            }
        case .off:
            state = .turningOn
            showKanataProgress()
            connection?.finish()
        case .turningOff, .turningOn:
            break
        }
    }

    // MARK: Kanata indicator

    /// Shows the indicator until Kanata is ready. Shows nothing if Kanata is ready already.
    private func showKanataProgress() {
        guard indicatorTimer?.isValid != true, !isKanataReady else { return }
        indicator.show(.waiting)
        var deadline = Date().addingTimeInterval(20)
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.state == .turningOff || self.state == .turningOn { deadline = Date().addingTimeInterval(20) }
                guard self.isKanataReady || Date() > deadline else { return }
                self.indicator.show(self.isKanataReady ? .ready : .failed)
                self.indicatorTimer?.invalidate()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        indicatorTimer = timer
    }

    private var isKanataReady: Bool {
        // While switching, Kanata may still be the old one that is about to stop.
        (state == .on || state == .off) && watcher?.isKanataReady(builtInIsOff: state == .off) == true
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        statusItem.button?.image = MenuBarIcons.icon(for: state)
        statusItem.button?.toolTip = "Kover — \(title) (Option-click to toggle)"
    }

    private var title: String {
        switch state {
        case .on: "Built-in Keyboard: On"
        case .turningOff: "Turning Built-in Keyboard Off…"
        case .off: "Built-in Keyboard: Off"
        case .turningOn: "Turning Built-in Keyboard On…"
        }
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true { return toggle() }

        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.isEnabled = action != nil
            return item
        }
        _ = add(title, nil)
        let toggleItem = add(state == .off ? "Turn Built-in Keyboard On" : "Turn Built-in Keyboard Off", #selector(toggle))
        toggleItem.isEnabled = state == .on || state == .off
        menu.addItem(.separator())
        add("Launch at Login", #selector(toggleLaunchAtLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        _ = add("Tip: Option-click icon to toggle", nil)
        menu.addItem(.separator())
        _ = add("Quit Kover", #selector(quit), key: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            showError(error.localizedDescription)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func showError(_ message: String) {
        // From the run loop rather than the main queue, which would stall while the alert is open.
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                let alert = NSAlert()
                alert.messageText = "Kover"
                alert.informativeText = message
                NSApp.activate()
                alert.runModal()
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
