import Foundation

/// Compact form of a Claude Code hook payload. Built inside the hook process so that
/// large tool inputs (file contents, diffs) never leave it.
public struct HookEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case sessionStart, userPromptSubmit, preToolUse, postToolUse, notification, stop, sessionEnd
        case subagentStart, subagentStop, other

        init(hookEventName: String) {
            switch hookEventName {
            case "SessionStart": self = .sessionStart
            case "UserPromptSubmit": self = .userPromptSubmit
            case "PreToolUse": self = .preToolUse
            case "PostToolUse": self = .postToolUse
            case "Notification": self = .notification
            case "Stop": self = .stop
            case "SessionEnd": self = .sessionEnd
            case "SubagentStart": self = .subagentStart
            case "SubagentStop": self = .subagentStop
            default: self = .other
            }
        }
    }

    public var kind: Kind
    public var sessionId: String
    public var cwd: String?
    public var tool: String?
    public var activity: String?
    public var prompt: String?
    public var message: String?
    public var notificationType: String?
    /// Identifies a subagent across its SubagentStart / SubagentStop pair.
    public var agentId: String?
    public var at: Date

    public init(kind: Kind, sessionId: String, cwd: String? = nil, tool: String? = nil, activity: String? = nil,
                prompt: String? = nil, message: String? = nil, notificationType: String? = nil, agentId: String? = nil, at: Date) {
        self.kind = kind
        self.sessionId = sessionId
        self.cwd = cwd
        self.tool = tool
        self.activity = activity
        self.prompt = prompt
        self.message = message
        self.notificationType = notificationType
        self.agentId = agentId
        self.at = at
    }
}

public enum HookEventParser {
    /// Parses raw hook stdin. Returns nil for anything that is not a usable hook payload.
    public static func parse(_ data: Data, now: Date) -> HookEvent? {
        guard let json = JSON.object(data),
              let sessionId = json["session_id"] as? String, !sessionId.isEmpty,
              let name = json["hook_event_name"] as? String
        else { return nil }

        let tool = json["tool_name"] as? String
        let input = json["tool_input"] as? [String: Any] ?? [:]
        return HookEvent(
            kind: HookEvent.Kind(hookEventName: name),
            sessionId: sessionId,
            cwd: json["cwd"] as? String,
            tool: tool,
            activity: tool.map { ActivityFormatter.describe(tool: $0, input: input) },
            prompt: (json["prompt"] as? String).map(ActivityFormatter.oneLine),
            message: (json["message"] as? String).map(ActivityFormatter.oneLine),
            notificationType: json["notification_type"] as? String,
            agentId: json["agent_id"] as? String,
            at: now
        )
    }
}

enum JSON {
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let string as String: return Double(string)
        default: return nil
        }
    }

    /// Accepts epoch seconds, epoch milliseconds, or ISO-8601 strings.
    static func date(_ value: Any?) -> Date? {
        if let string = value as? String, Double(string) == nil {
            return ISO8601DateFormatter().date(from: string)
        }
        guard let number = double(value) else { return nil }
        let millisecondThreshold = 1e12
        return Date(timeIntervalSince1970: number > millisecondThreshold ? number / 1000 : number)
    }
}
