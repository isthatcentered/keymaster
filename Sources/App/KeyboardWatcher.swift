import Foundation
import IOKit.hid

/// Knows which keyboards are connected and which of them Kanata has.
///
/// Kanata only looks for keyboards when it starts. It takes back a known keyboard that reconnects,
/// but ignores new ones. This reports keyboards that Kanata has not picked up by itself.
@MainActor
final class KeyboardWatcher {
    /// Connected external keyboards, oldest first. One keyboard can be several devices.
    private var external: [IOHIDDevice] = []

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let onConnect: (_ name: String) -> Void
    private let onDisconnect: (_ name: String) -> Void
    private let onIgnoredKeyboard: () -> Void
    private var newKeyboards: Set<IOHIDDevice> = []
    private var check: DispatchWorkItem?

    /// Also reports keyboards that are already connected. Keymaster never opens any of them.
    init(
        onConnect: @escaping (_ name: String) -> Void,
        onDisconnect: @escaping (_ name: String) -> Void,
        onIgnoredKeyboard: @escaping () -> Void
    ) {
        self.onConnect = onConnect
        self.onDisconnect = onDisconnect
        self.onIgnoredKeyboard = onIgnoredKeyboard
        let matching = [
            kIOHIDPrimaryUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDPrimaryUsageKey: kHIDUsage_GD_Keyboard,
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            let watcher = Unmanaged<KeyboardWatcher>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.connected(device) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            let watcher = Unmanaged<KeyboardWatcher>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.disconnected(device) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    /// The external keyboards by name, and whether Kanata has them.
    var externalKeyboards: [(name: String, isReady: Bool)] {
        var keyboards: [(name: String, isReady: Bool)] = []
        for device in external {
            let name = name(of: device), isReady = isHeldByKanata(device)
            if let index = keyboards.firstIndex(where: { $0.name == name }) {
                keyboards[index].isReady = keyboards[index].isReady && isReady
            } else {
                keyboards.append((name, isReady))
            }
        }
        return keyboards
    }

    /// Whether Kanata has every keyboard it should have, and the virtual one it types through.
    func isKanataReady(builtInIsOff: Bool) -> Bool {
        let keyboards = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        return keyboards.contains(where: isKanatasOwn)
            && (builtInIsOff || keyboards.filter(isBuiltIn).allSatisfy(isHeldByKanata))
            && external.allSatisfy(isHeldByKanata)
    }

    /// Gives a Kanata that just restarted for another reason the time to pick up new keyboards.
    func kanataRestarted() {
        if check != nil { scheduleCheck() }
    }

    private func connected(_ keyboard: IOHIDDevice) {
        guard !isBuiltIn(keyboard), !isKanatasOwn(keyboard), !isNamed("sidecar", keyboard) else { return }
        external.append(keyboard)
        newKeyboards.insert(keyboard)
        scheduleCheck()
        onConnect(name(of: keyboard))
    }

    private func disconnected(_ keyboard: IOHIDDevice) {
        guard let index = external.firstIndex(of: keyboard) else { return }
        external.remove(at: index)
        newKeyboards.remove(keyboard)
        onDisconnect(name(of: keyboard))
    }

    private func scheduleCheck() {
        // Kanata needs about 2 seconds to take its keyboards after a restart.
        check?.cancel()
        let check = DispatchWorkItem { [self] in
            MainActor.assumeIsolated {
                self.check = nil
                let ignored = newKeyboards.contains { !isHeldByKanata($0) }
                newKeyboards = []
                if ignored { onIgnoredKeyboard() }
            }
        }
        self.check = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: check)
    }

    private func isBuiltIn(_ keyboard: IOHIDDevice) -> Bool {
        IOHIDDeviceGetProperty(keyboard, kIOHIDBuiltInKey as CFString) as? Bool == true
    }

    private func isKanatasOwn(_ keyboard: IOHIDDevice) -> Bool { isNamed("karabiner", keyboard) }

    private func isNamed(_ name: String, _ keyboard: IOHIDDevice) -> Bool {
        self.name(of: keyboard).localizedCaseInsensitiveContains(name)
    }

    private func name(of keyboard: IOHIDDevice) -> String {
        IOHIDDeviceGetProperty(keyboard, kIOHIDProductKey as CFString) as? String ?? "Keyboard"
    }

    private func isHeldByKanata(_ keyboard: IOHIDDevice) -> Bool {
        var clients: io_iterator_t = 0
        IORegistryEntryGetChildIterator(IOHIDDeviceGetService(keyboard), kIOServicePlane, &clients)
        defer { IOObjectRelease(clients) }
        while case let client = IOIteratorNext(clients), client != 0 {
            defer { IOObjectRelease(client) }
            // For example "pid 123, kanata".
            let creator = IORegistryEntryCreateCFProperty(client, "IOUserClientCreator" as CFString, nil, 0)
            if (creator?.takeRetainedValue() as? String)?.contains(", kanata") == true { return true }
        }
        return false
    }
}
