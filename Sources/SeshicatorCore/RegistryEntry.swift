import Foundation

/// One `~/.claude/sessions/<pid>.json` file: Claude Code's own record of a live session.
/// Undocumented format, so every field except pid/sessionId is optional.
public struct RegistryEntry: Equatable, Sendable {
    public var pid: Int32
    public var sessionId: String
    public var cwd: String
    public var name: String?
    public var status: String?
    public var kind: String?
    public var startedAt: Date?
    public var statusUpdatedAt: Date?

    public init(pid: Int32, sessionId: String, cwd: String, name: String?, status: String?,
                kind: String?, startedAt: Date?, statusUpdatedAt: Date?) {
        self.pid = pid
        self.sessionId = sessionId
        self.cwd = cwd
        self.name = name
        self.status = status
        self.kind = kind
        self.startedAt = startedAt
        self.statusUpdatedAt = statusUpdatedAt
    }

    /// Terminal sessions only; skips SDK / `claude -p` style runs.
    public var isInteractive: Bool { kind == nil || kind == "interactive" }

    /// Registry status mapped onto a phase, when it is one we understand.
    var phase: Phase? {
        switch status {
        case "busy": return .working
        case "idle": return .idle
        default: return nil
        }
    }

    public static func parse(_ data: Data) -> RegistryEntry? {
        guard let json = JSON.object(data),
              let pid = JSON.double(json["pid"]),
              let sessionId = json["sessionId"] as? String
        else { return nil }
        return RegistryEntry(
            pid: Int32(pid),
            sessionId: sessionId,
            cwd: json["cwd"] as? String ?? "",
            name: json["name"] as? String,
            status: json["status"] as? String,
            kind: json["kind"] as? String,
            startedAt: JSON.date(json["startedAt"]),
            statusUpdatedAt: JSON.date(json["statusUpdatedAt"] ?? json["updatedAt"])
        )
    }
}
