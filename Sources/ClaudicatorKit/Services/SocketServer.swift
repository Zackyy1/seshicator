import ClaudicatorCore
import Foundation

struct SocketError: Error, CustomStringConvertible {
    let description: String
    init(_ step: String) { description = "\(step) failed: \(String(cString: strerror(errno)))" }
}

/// Accepts one-shot connections from `claudicator-hook` and delivers decoded messages on the main queue.
final class SocketServer {
    private static let maxMessageBytes = 256 * 1024
    private static let clientReadTimeoutSeconds = 1

    private let path: String
    private let onMessage: (WireMessage) -> Void
    private let queue = DispatchQueue(label: "claudicator.socket")
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?

    init(path: String, onMessage: @escaping (WireMessage) -> Void) {
        self.path = path
        self.onMessage = onMessage
    }

    /// True when another Claudicator instance is already listening on `path`.
    static func isServing(path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, let address = UnixAddress.make(path: path) else { return false }
        defer { close(fd) }
        return UnixAddress.withSockaddr(address) { connect(fd, $0, $1) } == 0
    }

    func start() throws {
        guard let address = UnixAddress.make(path: path) else { throw SocketError("socket path") }
        unlink(path)
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw SocketError("socket") }
        guard UnixAddress.withSockaddr(address, { bind(listener, $0, $1) }) == 0 else { throw SocketError("bind") }
        chmod(path, 0o600)
        guard listen(listener, 16) == 0 else { throw SocketError("listen") }
        _ = fcntl(listener, F_SETFL, fcntl(listener, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending() }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        if listener >= 0 { close(listener) }
        unlink(path)
    }

    private func acceptPending() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            let data = readAll(client)
            close(client)
            guard let message = WireCodec.decode(data) else {
                NSLog("Claudicator: dropped undecodable message (%d bytes)", data.count)
                continue
            }
            DispatchQueue.main.async { [onMessage] in onMessage(message) }
        }
    }

    private func readAll(_ fd: Int32) -> Data {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
        var timeout = timeval(tv_sec: Self.clientReadTimeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while data.count < Self.maxMessageBytes {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
