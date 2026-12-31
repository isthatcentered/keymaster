import AppKit
import ServiceManagement
import UniformTypeIdentifiers

enum KeyboardState { case on, turningOff, off, turningOn }

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var watcher: KeyboardWatcher?

    /// Open for as long as the built-in keyboard is off.
    private var hold: HelperConnection?
    private var keyboard = KeyboardState.on { didSet { updateStatusItem() } }

    private var kanata = Kanata.Status.off { didSet { updateStatusItem() } }
    private var kanataIsChanging = false

    private lazy var popup = Popup(
        onSwitch: { [weak self] in self?.toggleKeyboard() },
        onButton: { [weak self] in self?.popupButtonClicked() },
        onClick: { [weak self] in self?.popupClicked() }
    )
    private var popupTimer: Timer?
    private var popupState = PopupState()

    private var isBusy: Bool { kanataIsChanging || keyboard == .turningOff || keyboard == .turningOn }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        kanata = Kanata.status
        watcher = KeyboardWatcher { [weak self] name in
            self?.keyboardConnected(name)
        } onDisconnect: { [weak self] name in
            self?.keyboardDisconnected(name)
        } onIgnoredKeyboard: { [weak self] in
            self?.restartKanataForNewKeyboard()
        }
    }

    // MARK: External keyboards

    private func keyboardConnected(_ name: String) {
        refreshKanata()
        popupState.countdown = nil
        popupState.disconnected = nil
        popupState.connecting.insert(name)
        showPopup(for: 8)
    }

    private func keyboardDisconnected(_ name: String) {
        guard watcher?.externalKeyboards.isEmpty == true else { return }
        if keyboard == .off || keyboard == .turningOff {
            popupState.disconnected = name
            popupState.countdown = Popup.countdownSeconds
            showPopup(for: 2)
        } else {
            closePopup()
        }
    }

    private func restartKanataForNewKeyboard() {
        popupState.isRestartingKanata = true
        // Also right while something else is changing: helpers take turns.
        _ = HelperConnection("restart") { [weak self] error in
            guard let self else { return }
            popupState.isRestartingKanata = false
            refreshKanata()
            if let error { showPopup(for: 2, problem: .init(title: "Couldn’t restart Kanata", details: error)) }
        }
    }

    // MARK: Built-in keyboard

    @objc private func toggleKeyboard() {
        guard !isBusy else { return }
        refreshKanata()
        popupState.countdown = nil
        popupState.connecting = []
        if keyboard == .on {
            keyboard = .turningOff
            hold = HelperConnection("hold") { [weak self] in
                self?.keyboard = .off
                self?.watcher?.kanataRestarted()
            } onClose: { [weak self] error in
                self?.holdEnded(error)
            }
        } else {
            keyboard = .turningOn
            hold?.finish()
        }
        showPopup(for: 2)
    }

    private func holdEnded(_ error: String?) {
        let wasOff = keyboard == .off
        hold = nil
        keyboard = .on
        popupState.countdown = nil
        watcher?.kanataRestarted()
        if let error {
            showPopup(for: 2, problem: .init(title: "Couldn’t turn off", details: error))
        } else if wasOff {
            let details = "Keymaster's helper stopped unexpectedly, so the MacBook keyboard is on again."
            showPopup(for: 2, problem: .init(title: "Turned back on", details: details))
        }
    }

    // MARK: Kanata

    /// While the helper restarts Kanata, launchd does not know the service for a moment.
    private var isKanataRestarting: Bool { isBusy || popupState.isRestartingKanata }

    private func refreshKanata() {
        if !isKanataRestarting { kanata = Kanata.status }
    }

    @objc private func toggleKanata() {
        if kanata == .off {
            if let config = Kanata.config { start(config) } else { chooseConfig() }
        } else {
            changeKanata("stop")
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
        panel.message = "Choose a Kanata configuration"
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
            self?.watcher?.kanataRestarted()
        }
    }

    private func changeKanata(_ command: String, onSuccess: @escaping () -> Void = {}) {
        guard !isBusy else { return }
        kanataIsChanging = true
        _ = HelperConnection(command) { [weak self] error in
            guard let self else { return }
            kanataIsChanging = false
            refreshKanata()
            if let error { return showError(error) }
            onSuccess()
            showPopup(for: 2)
        }
    }

    @objc private func showLog() { NSWorkspace.shared.open(Kanata.log) }

    // MARK: Pop-up

    /// What the pop-up needs to know besides the state of the keyboards and Kanata. Its times are
    /// seconds left, counted only while the Mac is awake.
    private struct PopupState {
        struct Problem { let title, details: String }

        /// Keyboards that Kanata has not had yet since they connected.
        var connecting: Set<String> = []
        /// The last external keyboard, if it disconnected while the built-in one was off.
        var disconnected: String?
        /// Until the built-in keyboard turns on by itself.
        var countdown: Double?
        var problem: Problem?
        var isRestartingKanata = false
        var kanataIsFailing = false

        var visibleFor = 0.0
        var untilFade = 0.0
        var untilGivingUp = 0.0
        var untilStatusCheck = 0.0
        var lastUpdate = Date()
    }

    /// Shows the pop-up until everything is ready, and then for this many more seconds.
    private func showPopup(for seconds: Double, problem: PopupState.Problem? = nil) {
        popupState.problem = problem
        popupState.kanataIsFailing = false
        popupState.visibleFor = seconds
        popupState.untilFade = seconds
        popupState.untilGivingUp = 20
        popupState.untilStatusCheck = 1
        popupState.lastUpdate = Date()
        if popupTimer == nil {
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePopup() }
            }
            RunLoop.main.add(timer, forMode: .common)
            popupTimer = timer
        }
        updatePopup()
    }

    private func closePopup() {
        popupTimer?.invalidate()
        popupTimer = nil
        popup.fadeOut()
        popupState = PopupState(isRestartingKanata: popupState.isRestartingKanata)
    }

    private func updatePopup() {
        guard let watcher else { return }
        // Little of a long gap counts: the Mac was asleep, and its keyboards need time to reconnect.
        let elapsed = min(Date().timeIntervalSince(popupState.lastUpdate), 0.5)
        popupState.lastUpdate = Date()
        let isPointedAt = popup.isPointedAt

        if let countdown = popupState.countdown, keyboard == .off, !isBusy, !isPointedAt {
            popupState.countdown = countdown - elapsed
            if countdown <= elapsed { return toggleKeyboard() }
        }

        // While something is changing, Kanata may still be the old one that is about to stop.
        let isReady = !isKanataRestarting && (kanata == .off || watcher.isKanataReady(builtInIsOff: keyboard == .off))
        if isKanataRestarting {
            popupState.untilGivingUp = 20
            popupState.untilStatusCheck = 1
        } else if isReady {
            popupState.kanataIsFailing = false
        } else {
            popupState.untilGivingUp -= elapsed
            popupState.untilStatusCheck -= elapsed
            if popupState.untilStatusCheck <= 0 {
                popupState.untilStatusCheck = 1
                let wasFailing = kanata == .failing
                kanata = Kanata.status
                // Twice in a row, because Kanata also is not running for a moment when it starts.
                if wasFailing, kanata == .failing { popupState.kanataIsFailing = true }
            }
        }
        let isWaiting = !isReady && !popupState.kanataIsFailing && popupState.untilGivingUp > 0

        let content = popupContent(isReady: isReady, isWaiting: isWaiting, watcher)
        popup.show(content)

        if isWaiting || content.notice != nil {
            popupState.untilFade = popupState.visibleFor
        } else {
            popupState.untilFade -= elapsed
            if isPointedAt { popupState.untilFade = max(popupState.untilFade, 1) }
            if popupState.untilFade <= 0 { closePopup() }
        }
    }

    private func popupContent(isReady: Bool, isWaiting: Bool, _ watcher: KeyboardWatcher) -> PopupContent {
        func status(isReady: Bool) -> PopupContent.Status {
            if kanata == .off, !kanataIsChanging { return .off }
            if isReady, !isBusy { return .ready }
            if popupState.kanataIsFailing { return .cantStart }
            return isWaiting ? .starting : .notRemapped
        }

        var content = PopupContent()
        content.kanata = status(isReady: isReady)
        content.builtInIsOn = keyboard == .on || keyboard == .turningOn
        content.builtInIsChanging = isBusy
        content.keyboards = watcher.externalKeyboards.map { keyboard in
            let status = status(isReady: keyboard.isReady)
            if status == .ready { popupState.connecting.remove(keyboard.name) }
            let isConnecting = status == .starting && popupState.connecting.contains(keyboard.name)
            return .init(name: keyboard.name, status: isConnecting ? .connecting : status)
        }
        if content.keyboards.isEmpty, let name = popupState.disconnected {
            content.keyboards = [.init(name: name, status: .disconnected)]
        }

        if let countdown = popupState.countdown, keyboard == .off {
            content.notice = .turnsOn(inSeconds: countdown)
        } else if let problem = popupState.problem {
            content.notice = .problem(problem.title, button: "Why?")
        } else if !isReady, !isWaiting {
            // Only says what no line above it says already.
            let isShown = content.keyboards.isEmpty || content.keyboards.contains { $0.status == content.kanata }
            if popupState.kanataIsFailing {
                content.notice = .problem(isShown ? nil : "Kanata can’t start", button: "Show Log")
            } else {
                content.notice = .problem(isShown ? nil : "MacBook not ready", button: "Try Again")
            }
        }
        return content
    }

    private func popupButtonClicked() {
        if popupState.countdown != nil {
            popupState.countdown = nil  // Keep Off
        } else if let problem = popupState.problem {
            closePopup()
            showError(problem.details)
        } else if popupState.kanataIsFailing {
            closePopup()
            showLog()
        } else {
            changeKanata("restart")  // Try Again
        }
    }

    /// A problem stays until it is clicked. The rest goes away by itself.
    private func popupClicked() {
        if case .problem = popup.content.notice { closePopup() }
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
        refreshKanata()
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        add(kanataTitle, nil, to: menu)
        add(kanata == .off ? "Turn Kanata On" : "Turn Kanata Off", #selector(toggleKanata), to: menu).isEnabled = !isBusy
        let configs = add("Configuration: \(Kanata.config.map(shortName) ?? "None")", nil, to: menu)
        configs.submenu = makeConfigMenu()
        configs.isEnabled = !isBusy
        add("Reload Configuration", #selector(reloadConfig), to: menu).isEnabled = !isBusy && kanata != .off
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
                    alert.messageText = "Kanata can't use this configuration"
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
