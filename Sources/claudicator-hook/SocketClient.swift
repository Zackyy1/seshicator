import ClaudicatorCore
import Foundation

enum SocketClient {
    /// Fire-and-forget delivery to the app. Silently does nothing when the app isn't running,
    /// so Claude Code is never slowed down or shown errors.
    static func send(_ payload: Data) {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        defer { close(fd) }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        guard let address = UnixAddress.make(path: Paths.socket.path),
              UnixAddress.withSockaddr(address, { connect(fd, $0, $1) }) == 0
        else { return }

        payload.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if written <= 0 { return }
                offset += written
            }
        }
    }
}

enum DebugDump {
    /// Keeps the latest raw payload of a kind, to check field names against real Claude Code output.
    static func write(_ data: Data, name: String) {
        try? FileManager.default.createDirectory(at: Paths.debugDir, withIntermediateDirectories: true)
        try? data.write(to: Paths.debugDir.appendingPathComponent(name), options: .atomic)
    }
}
