import AppKit
import ServiceManagement
import UniformTypeIdentifiers

enum KeyboardState { case on, turningOff, off, turningOn }

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let indicator = KanataIndicator()
    private var indicatorTimer: Timer?
    private var watcher: KeyboardWatcher?

    /// Open for as long as the built-in keyboard is off.
    private var hold: HelperConnection?
    private var keyboard = KeyboardState.on { didSet { updateStatusItem() } }

    private var kanata = Kanata.Status.off { didSet { updateStatusItem() } }
    private var kanataIsChanging = false

    private var isBusy: Bool { kanataIsChanging || keyboard == .turningOff || keyboard == .turningOn }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        kanata = Kanata.status
        watcher = KeyboardWatcher { [weak self] in
            self?.kanata = Kanata.status
            self?.showKanataProgress()
        } onIgnoredKeyboard: { [weak self] in
            // Also right while something else is changing: helpers take turns.
            _ = HelperConnection("restart") { error in
                if let error { self?.showError(error) }
            }
        }
    }

    // MARK: Built-in keyboard

    @objc private func toggleKeyboard() {
        guard !isBusy else { return }
        kanata = Kanata.status
        if keyboard == .on {
            keyboard = .turningOff
            hold = HelperConnection("hold") { [weak self] in
                self?.keyboard = .off
            } onClose: { [weak self] error in
                self?.hold = nil
                self?.keyboard = .on
                if let error { self?.showError(error) }
            }
        } else {
            keyboard = .turningOn
            hold?.finish()
        }
        showKanataProgress()
    }

    // MARK: Kanata

    @objc private func toggleKanata() {
        if kanata == .off {
            if let config = Kanata.config { start(config) } else { chooseConfig() }
        } else {
            changeKanata("stop") { [weak self] in self?.indicator.show(.off) }
        }
    }

    @objc private func reloadConfig() {
        if let config = Kanata.config { start(config) }
    }

    @objc private func selectConfig(_ item: NSMenuItem) {
        if let config = item.representedObject as? String { start(config) }
    }

    @objc private func chooseConfig() {
        let panel = NSOpenPanel()
        panel.message = "Choose a Kanata config"
        panel.allowedContentTypes = [UTType(filenameExtension: "kbd") ?? .data]
        if let config = Kanata.config {
            panel.directoryURL = URL(fileURLWithPath: config).deletingLastPathComponent()
        }
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { start(url.path) }
    }

    private func start(_ config: String) {
        Kanata.rememberConfig()
        changeKanata("start \(config)") { [weak self] in
            Kanata.rememberConfig()
            self?.showKanataProgress()
        }
    }

    private func changeKanata(_ command: String, onSuccess: @escaping () -> Void) {
        guard !isBusy else { return }
        kanataIsChanging = true
        _ = HelperConnection(command) { [weak self] error in
            self?.kanataIsChanging = false
            self?.kanata = Kanata.status
            if let error { self?.showError(error) } else { onSuccess() }
        }
    }

    @objc private func showLog() { NSWorkspace.shared.open(Kanata.log) }

    // MARK: Kanata indicator

    /// Shows the indicator until Kanata is ready. Shows nothing if it is off or ready already.
    private func showKanataProgress() {
        guard indicatorTimer?.isValid != true, kanata != .off, !isKanataReady else { return }
        indicator.show(.waiting)
        var deadline = Date().addingTimeInterval(20)
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isBusy { deadline = Date().addingTimeInterval(20) }
                guard self.isKanataReady || Date() > deadline else { return }
                self.indicatorTimer?.invalidate()
                self.kanata = Kanata.status
                switch self.kanata {
                case .off: self.indicator.fadeOut()
                case .running where self.isKanataReady: self.indicator.show(.ready)
                case .running: self.indicator.show(.failed("Kanata hasn't picked up every keyboard"))
                case .failing: self.indicator.show(.failed("Kanata can't start. Its log is in Keymaster's menu."))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        indicatorTimer = timer
    }

    private var isKanataReady: Bool {
        // While something is changing, Kanata may still be the old one that is about to stop.
        !isBusy && (kanata == .off || watcher?.isKanataReady(builtInIsOff: keyboard == .off) == true)
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        statusItem.button?.image = MenuBarIcons.icon(for: keyboard)
        statusItem.button?.appearsDisabled = kanata == .off
        statusItem.button?.toolTip = "\(kanataTitle)\n\(keyboardTitle) (Option-click to toggle)"
    }

    private var kanataTitle: String {
        switch kanata {
        case .off: "Kanata: Off"
        case .running: "Kanata: On"
        case .failing: "Kanata: Can't Start"
        }
    }

    private var keyboardTitle: String {
        switch keyboard {
        case .on: "Built-in Keyboard: On"
        case .turningOff: "Turning Built-in Keyboard Off…"
        case .off: "Built-in Keyboard: Off"
        case .turningOn: "Turning Built-in Keyboard On…"
        }
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true { return toggleKeyboard() }
        if !kanataIsChanging { kanata = Kanata.status }
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        add(kanataTitle, nil, to: menu)
        add(kanata == .off ? "Turn Kanata On" : "Turn Kanata Off", #selector(toggleKanata), to: menu).isEnabled = !isBusy
        let configs = add("Config: \(Kanata.config.map(shortName) ?? "None")", nil, to: menu)
        configs.submenu = makeConfigMenu()
        configs.isEnabled = !isBusy
        add("Reload Config", #selector(reloadConfig), to: menu).isEnabled = !isBusy && kanata != .off
        if kanata == .failing { add("Show Kanata's Log", #selector(showLog), to: menu) }

        menu.addItem(.separator())
        add(keyboardTitle, nil, to: menu)
        let isOff = keyboard == .off
        add(isOff ? "Turn Built-in Keyboard On" : "Turn Built-in Keyboard Off", #selector(toggleKeyboard), to: menu).isEnabled = !isBusy
        add("Tip: Option-click icon to toggle", nil, to: menu)

        menu.addItem(.separator())
        add("Launch at Login", #selector(toggleLaunchAtLogin), to: menu).state = SMAppService.mainApp.status == .enabled ? .on : .off
        add("Quit Keymaster", #selector(quit), to: menu).keyEquivalent = "q"
        return menu
    }

    private func makeConfigMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for config in Kanata.recentConfigs {
            let item = add(shortName(config), #selector(selectConfig), to: menu)
            item.representedObject = config
            item.toolTip = config
            item.state = config == Kanata.config ? .on : .off
        }
        menu.addItem(.separator())
        add("Choose…", #selector(chooseConfig), to: menu)
        return menu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector?, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = action != nil
        return item
    }

    /// The file with its folder, since configs are often all called kanata.kbd.
    private func shortName(_ config: String) -> String {
        config.split(separator: "/").suffix(2).joined(separator: "/")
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
                if message.contains("\n") {
                    // Kanata's config errors point at the mistake with aligned text.
                    alert.messageText = "Kanata can't use this config"
                    let text = NSTextField(wrappingLabelWithString: message)
                    text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                    text.preferredMaxLayoutWidth = 560
                    text.frame.size = text.fittingSize
                    alert.accessoryView = text
                } else {
                    alert.messageText = "Keymaster"
                    alert.informativeText = message
                }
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
