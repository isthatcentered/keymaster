import Foundation

/// One request to the root helper. For "hold", the built-in keyboard stays off exactly as long as
/// the connection is open, so quitting or crashing turns it back on.
///
/// A plain socket rather than NWConnection, which reports a failure when the helper hangs up after
/// its reply, sometimes before handing over that reply.
@MainActor
final class HelperConnection {
    private let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    private let onOK: () -> Void
    private var onClose: ((_ error: String?) -> Void)?
    private var source: DispatchSourceRead?
    private var reply = Data()
    private var isOK: Bool { reply == Data("ok\n".utf8) }

    init(_ command: String, onOK: @escaping () -> Void = {}, onClose: @escaping (_ error: String?) -> Void) {
        self.onOK = onOK
        self.onClose = onClose

        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .main)
        self.source = source
        source.setCancelHandler { [socket] in Darwin.close(socket) }
        guard connect(to: "/var/run/keymaster.sock") else {
            source.activate()
            // Later, so that the caller has our instance by the time it hears about the error.
            DispatchQueue.main.async {
                self.close(error: "Can't reach Keymaster's helper. To install it, run: sudo ./scripts/install-helper.sh")
            }
            return
        }
        source.setEventHandler { MainActor.assumeIsolated { self.receive() } }  // Keeps us alive until closed.
        source.activate()
        let request = Data("\(command)\n".utf8)
        _ = request.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
    }

    /// Tells the helper we are done. `onClose` runs once it has restored everything.
    func finish() {
        if onClose != nil { shutdown(socket, SHUT_WR) }
    }

    private func connect(to path: String) -> Bool {
        var noSignal: Int32 = 1  // Without this, writing to a helper that is gone would kill the app.
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
    }

    private func receive() {
        var buffer = [UInt8](repeating: 0, count: 65536)
        let count = read(socket, &buffer, buffer.count)
        if count > 0 {
            reply += buffer[..<count]
            if isOK { onOK() }
        } else {
            let message = String(decoding: reply, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            close(error: isOK ? nil : message.isEmpty ? "Keymaster's helper stopped unexpectedly." : message)
        }
    }

    private func close(error: String?) {
        guard let onClose else { return }
        self.onClose = nil
        source?.cancel()
        onClose(error)
    }
}
