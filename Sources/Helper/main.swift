// Root helper. launchd starts one copy per connection to Keymaster's socket, with the socket as
// stdin/stdout, and only lets the installing user connect (see scripts/install-helper.sh).
//
//   "hold"            Keep the built-in keyboard off until the client disconnects, for whatever reason.
//   "start <config>"  Turn Kanata on with this config, or switch to it. Changes nothing if it is invalid.
//   "restart"         Restart Kanata, if it is on, so that it picks up newly connected keyboards.
//   "stop"            Turn Kanata off, also after a reboot.
//
// Replies "ok" or an error message.

import ApplicationServices
import Foundation
import IOKit.hid

// MARK: Kanata

let kanataLabel = "dev.keymaster.kanata"
let kanata = "system/" + kanataLabel
/// Also where the current config is stored, as Kanata's last argument.
let kanataPlist = "/Library/LaunchDaemons/\(kanataLabel).plist"

func kanataIsOn() -> Bool { launchctl("print", kanata) }

// Unloading and loading again, rather than "launchctl kickstart -k", avoids launchd's limit of one
// restart every 10 seconds.
func stopKanata() {
    _ = retry(forSeconds: 5) { launchctl("bootout", kanata); return !kanataIsOn() }
}

func restartKanataIfOn() -> String? {
    guard kanataIsOn() else { return nil }
    stopKanata()
    return loadKanata()
}

func loadKanata() -> String? {
    retry(forSeconds: 5) { launchctl("bootstrap", "system", kanataPlist) } ? nil : "Could not start Kanata."
}

func startKanata(config: String) -> String? {
    let plistURL = URL(fileURLWithPath: kanataPlist)
    guard let data = try? Data(contentsOf: plistURL),
          var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let program = (plist["ProgramArguments"] as? [String])?.first
    else { return "Kanata's service is not installed. Run: sudo ./scripts/install-helper.sh" }

    guard clientCanRead(config) else { return "Could not open \(config)." }
    if let error = validate(config, with: program) { return error }

    return exclusively {
        plist["ProgramArguments"] = [program, "--cfg", config]
        do {
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: plistURL)
        } catch {
            return error.localizedDescription
        }
        launchctl("enable", kanata)
        stopKanata()
        return loadKanata()
    }
}

/// Returns Kanata's own explanation if the config is invalid.
func validate(_ config: String, with program: String) -> String? {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = ["--check", "--cfg", config]
    process.environment = ["NO_COLOR": "1"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = output
    do { try process.run() } catch { return "Could not run \(program)." }
    let message = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    if process.terminationStatus == 0 { return nil }
    return message.isEmpty ? "Kanata rejected this configuration." : message
}

/// Kanata's errors quote the config, so this root helper must not read files its client could not.
func clientCanRead(_ path: String) -> Bool {
    var uid = uid_t(), gid = gid_t()
    guard getpeereid(STDIN_FILENO, &uid, &gid) == 0, seteuid(uid) == 0 else { return false }
    defer { seteuid(0) }
    let file = open(path, O_RDONLY)
    if file >= 0 { close(file) }
    return file >= 0
}

// MARK: Built-in keyboard

func holdBuiltInKeyboard() -> String? {
    guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted, AXIsProcessTrusted() else {
        return "Keymaster's helper needs permission: add \(CommandLine.arguments[0]) to both Input Monitoring and Accessibility."
    }
    let keyboards = builtInKeyboards()
    guard !keyboards.isEmpty else { return "No built-in keyboard found." }

    // Kanata holds every keyboard exclusively, so it has to let go before we can seize ours.
    // When it comes back, it takes all the others and leaves the one we hold alone.
    let error = exclusively {
        let kanataWasOn = kanataIsOn()
        if kanataWasOn { stopKanata() }
        let seizeError = seize(keyboards)
        let kanataError = kanataWasOn ? loadKanata() : nil
        return seizeError ?? kanataError
    }
    if let error { return error }

    reply("ok")
    while readLine() != nil {}  // Returns when the client disconnects.

    _ = exclusively {
        keyboards.forEach { IOHIDDeviceClose($0, 0) }
        return restartKanataIfOn()
    }
    exit(0)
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

/// Seizes every device, waiting for Kanata to let go of them.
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

// MARK: Tools

func reply(_ message: String) {
    print(message)
    fflush(stdout)
}

/// Several helpers can run at once, but only one may stop and start Kanata at a time.
func exclusively(_ body: () -> String?) -> String? {
    let lock = open("/var/run/keymaster.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    flock(lock, LOCK_EX)
    defer { close(lock) }
    return body()
}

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

// MARK: Main

signal(SIGPIPE, SIG_IGN)

let request = (readLine() ?? "").split(separator: " ", maxSplits: 1).map(String.init)
let error: String? = switch request.first {
case "hold": holdBuiltInKeyboard()
case "start" where request.count == 2: startKanata(config: request[1])
case "restart": exclusively { restartKanataIfOn() }
case "stop": exclusively { stopKanata(); launchctl("disable", kanata); return nil }
default: "Unknown command."
}
reply(error ?? "ok")
