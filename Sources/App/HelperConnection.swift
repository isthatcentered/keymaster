import Foundation
import Network

/// One request to the root helper. For "hold", the built-in keyboard stays off exactly as long as
/// the connection is open, so quitting or crashing turns it back on.
@MainActor
final class HelperConnection {
    private let connection = NWConnection(to: .unix(path: "/var/run/keymaster.sock"), using: .tcp)
    private let onOK: () -> Void
    private var onClose: ((_ error: String?) -> Void)?
    private var reply = Data()
    private var isOK: Bool { reply == Data("ok\n".utf8) }

    init(_ command: String, onOK: @escaping () -> Void = {}, onClose: @escaping (_ error: String?) -> Void) {
        self.onOK = onOK
        self.onClose = onClose
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting, .failed:
                    self?.close(error: "Keymaster's helper is not installed. Run: sudo ./scripts/install-helper.sh")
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
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                if let data, !data.isEmpty {
                    reply += data
                    if isOK { onOK() }
                }
                if isComplete || error != nil {
                    let message = String(decoding: reply, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    close(error: isOK ? nil : message.isEmpty ? "Keymaster's helper stopped unexpectedly." : message)
                } else {
                    receive()
                }
            }
        }
    }

    private func close(error: String?) {
        guard let onClose else { return }
        self.onClose = nil
        connection.cancel()
        onClose(error)
    }
}
