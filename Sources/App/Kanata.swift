import Foundation

/// What launchd knows about the Kanata service. Anyone may read this; only the helper changes it.
enum Kanata {
    enum Status { case off, running, failing }

    private static let label = "dev.keymaster.kanata"
    static let log = URL(fileURLWithPath: "/var/log/keymaster-kanata.log")

    static var status: Status {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["print", "system/\(label)"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return .off }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus != 0 { return .off }
        return text.contains("\n\tstate = running\n") ? .running : .failing
    }

    static var config: String? {
        let plist = NSDictionary(contentsOfFile: "/Library/LaunchDaemons/\(label).plist")
        let arguments = plist?["ProgramArguments"] as? [String] ?? []
        return arguments.count > 1 ? arguments.last : nil  // Just Kanata itself until a config is chosen.
    }

    /// Configs used before, most recent first, starting with the current one.
    static var recentConfigs: [String] {
        let saved = UserDefaults.standard.stringArray(forKey: "RecentConfigs") ?? []
        let current = config.map { [$0] } ?? []
        return current + saved.filter { !current.contains($0) && FileManager.default.fileExists(atPath: $0) }
    }

    static func rememberConfig() {
        UserDefaults.standard.set(Array(recentConfigs.prefix(8)), forKey: "RecentConfigs")
    }
}
