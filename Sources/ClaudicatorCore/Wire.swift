import Foundation

/// Message sent from `claudicator-hook` to the app over the Unix socket.
public enum WireMessage: Codable, Equatable, Sendable {
    case hook(HookEvent)
    case usage(UsageSnapshot)
}

public enum WireCodec {
    public static func encode(_ message: WireMessage) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        // Encoding plain value types cannot fail.
        return (try? encoder.encode(message)) ?? Data()
    }

    public static func decode(_ data: Data) -> WireMessage? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(WireMessage.self, from: data)
    }
}

public enum Paths {
    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    public static var appSupport: URL { home.appendingPathComponent(".claudicator", isDirectory: true) }
    public static var socket: URL { appSupport.appendingPathComponent("claudicator.sock") }
    public static var usageCache: URL { appSupport.appendingPathComponent("usage.json") }
    public static var debugDir: URL { appSupport.appendingPathComponent("debug", isDirectory: true) }
    public static var claudeSettings: URL { home.appendingPathComponent(".claude/settings.json") }
    public static var claudeSessions: URL { home.appendingPathComponent(".claude/sessions", isDirectory: true) }
}
