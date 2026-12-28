import Foundation
import IOKit.hid

/// Kanata only looks for keyboards when it starts. It takes back a known keyboard that reconnects,
/// but ignores new ones. This reports keyboards that Kanata has not picked up by itself.
@MainActor
final class KeyboardWatcher {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let onConnect: () -> Void
    private let onIgnoredKeyboard: () -> Void
    private var newKeyboards: Set<IOHIDDevice> = []
    private var check: DispatchWorkItem?

    /// Also reports keyboards that are already connected. Keymaster never opens any of them.
    init(onConnect: @escaping () -> Void, onIgnoredKeyboard: @escaping () -> Void) {
        self.onConnect = onConnect
        self.onIgnoredKeyboard = onIgnoredKeyboard
        let matching = [
            kIOHIDPrimaryUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDPrimaryUsageKey: kHIDUsage_GD_Keyboard,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            let watcher = Unmanaged<KeyboardWatcher>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.connected(device) }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    private func connected(_ keyboard: IOHIDDevice) {
        guard !isBuiltIn(keyboard), !isNamed("karabiner", keyboard), !isNamed("sidecar", keyboard) else { return }

        newKeyboards.insert(keyboard)
        onConnect()
        // Kanata needs about 2 seconds to take its keyboards after a restart.
        check?.cancel()
        let check = DispatchWorkItem { [self] in
            MainActor.assumeIsolated {
                let ignored = newKeyboards.contains { !isHeldByKanata($0) }
                newKeyboards = []
                if ignored { onIgnoredKeyboard() }
            }
        }
        self.check = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: check)
    }

    /// Whether Kanata has every keyboard it should have, and the virtual one it types through.
    func isKanataReady(builtInIsOff: Bool) -> Bool {
        let keyboards = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        return keyboards.contains { isNamed("karabiner", $0) } && keyboards.allSatisfy {
            isNamed("karabiner", $0) || isNamed("sidecar", $0) || (builtInIsOff && isBuiltIn($0)) || isHeldByKanata($0)
        }
    }

    private func isBuiltIn(_ keyboard: IOHIDDevice) -> Bool {
        IOHIDDeviceGetProperty(keyboard, kIOHIDBuiltInKey as CFString) as? Bool == true
    }

    private func isNamed(_ name: String, _ keyboard: IOHIDDevice) -> Bool {
        (IOHIDDeviceGetProperty(keyboard, kIOHIDProductKey as CFString) as? String)?.localizedCaseInsensitiveContains(name) == true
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
