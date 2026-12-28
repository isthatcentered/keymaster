// Root helper. launchd starts one copy per connection to Kover's socket, with the socket as
// stdin/stdout, and only lets the installing user connect (see scripts/install-helper.sh).
//
//   "off"     Hold the built-in keyboard until the client disconnects, for whatever reason.
//   "reload"  Restart Kanata so it picks up newly connected keyboards.
//
// Replies "ok" or a one-line error message.

import ApplicationServices
import Foundation
import IOKit.hid

let kanata = "system/dev.kanata.kanata"
let kanataPlist = "/Library/LaunchDaemons/dev.kanata.kanata.plist"

@discardableResult
func launchctl(_ arguments: String...) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0
}

func retry(forSeconds seconds: Double, until succeeded: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while !succeeded() {
        if Date() > deadline { return false }
        usleep(50_000)
    }
    return true
}

func reply(_ message: String) {
    print(message)
    fflush(stdout)
}

/// The properties are checked here because IOHIDManager's own matching is not strict: it also
/// returns Karabiner's virtual keyboard, and seizing that would block all typing.
func builtInKeyboards() -> [IOHIDDevice] {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    IOHIDManagerSetDeviceMatching(manager, nil)
    let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
    return devices.filter { device in
        func property(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
        let name = property(kIOHIDProductKey) as? String ?? ""
        return property(kIOHIDBuiltInKey) as? Bool == true
            && property(kIOHIDPrimaryUsagePageKey) as? Int == kHIDPage_GenericDesktop
            && property(kIOHIDPrimaryUsageKey) as? Int == kHIDUsage_GD_Keyboard
            && !name.localizedCaseInsensitiveContains("sidecar")
    }
}

/// Seizes every device, waiting for Kanata to let go of them. Returns an error message on failure.
func seize(_ devices: [IOHIDDevice]) -> String? {
    for device in devices {
        var result = kIOReturnSuccess
        _ = retry(forSeconds: 5) {
            result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            return result != kIOReturnExclusiveAccess
        }
        if result != kIOReturnSuccess {
            return "Could not take over the built-in keyboard (IOKit error 0x\(String(UInt32(bitPattern: result), radix: 16)))."
        }
    }
    return nil
}

func holdBuiltInKeyboard() {
    guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted, AXIsProcessTrusted() else {
        return reply("Kover's helper needs permission: add \(CommandLine.arguments[0]) to both Input Monitoring and Accessibility.")
    }
    let keyboards = builtInKeyboards()
    guard !keyboards.isEmpty else { return reply("No built-in keyboard found.") }

    // Kanata holds every keyboard exclusively, so it has to let go before we can seize ours.
    // When it comes back, it takes all the others and leaves the one we hold alone.
    let kanataWasLoaded = launchctl("print", kanata)
    if kanataWasLoaded { launchctl("bootout", kanata) }
    let error = seize(keyboards)
    let kanataIsBack = !kanataWasLoaded || retry(forSeconds: 5) { launchctl("bootstrap", "system", kanataPlist) }

    if let error { return reply(error) }
    if kanataIsBack {
        reply("ok")
        while readLine() != nil {}  // Returns when the client disconnects.
    } else {
        reply("Could not restart Kanata.")
    }

    keyboards.forEach { IOHIDDeviceClose($0, 0) }
    if kanataWasLoaded { launchctl("kickstart", "-k", kanata) }
}

signal(SIGPIPE, SIG_IGN)

switch readLine() {
case "off": holdBuiltInKeyboard()
case "reload": reply(launchctl("kickstart", "-k", kanata) ? "ok" : "Could not restart Kanata.")
default: reply("Unknown command.")
}
