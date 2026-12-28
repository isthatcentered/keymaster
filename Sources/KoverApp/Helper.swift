import Foundation
import Network

/// One connection to the root helper. For "off", the built-in keyboard stays disabled exactly as
/// long as the connection is open, so quitting or crashing re-enables it.
@MainActor
final class HelperConnection {
    private let connection = NWConnection(to: .unix(path: "/var/run/kover-kanata-helper.sock"), using: .tcp)
    private let onReply: (String) -> Void
    private var onClose: (() -> Void)?

    init(command: String, onReply: @escaping (String) -> Void = { _ in }, onClose: @escaping () -> Void = {}) {
        self.onReply = onReply
        self.onClose = onClose
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting, .failed:
                    self?.close(reply: "Kover's helper is not installed. Run: sudo ./scripts/install-helper.sh")
                default: break
                }
            }
        }
        connection.start(queue: .main)
        connection.send(content: Data("\(command)\n".utf8), completion: .idempotent)
        receive()
    }

    /// Tells the helper we are done. `onClose` runs once it has restored everything.
    func finish() {
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                if let data, !data.isEmpty {
                    onReply(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines))
                }
                if isComplete || error != nil { close() } else { receive() }
            }
        }
    }

    private func close(reply: String? = nil) {
        guard let onClose else { return }
        self.onClose = nil
        connection.cancel()
        if let reply { onReply(reply) }
        onClose()
    }
}
