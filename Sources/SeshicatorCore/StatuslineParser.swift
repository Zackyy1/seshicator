import Foundation

/// The parts of Claude Code's statusline JSON the widget cares about.
public struct StatuslineInput: Equatable, Sendable {
    public var sessionId: String?
    public var model: String?
    public var cwd: String?
    public var usage: UsageSnapshot?

    public init(sessionId: String?, model: String?, cwd: String?, usage: UsageSnapshot?) {
        self.sessionId = sessionId
        self.model = model
        self.cwd = cwd
        self.usage = usage
    }
}

public enum StatuslineParser {
    public static func parse(_ data: Data, now: Date) -> StatuslineInput? {
        guard let json = JSON.object(data) else { return nil }
        let model = json["model"] as? [String: Any]
        let workspace = json["workspace"] as? [String: Any]
        return StatuslineInput(
            sessionId: json["session_id"] as? String,
            model: (model?["display_name"] ?? model?["id"]) as? String,
            cwd: (workspace?["current_dir"] ?? json["cwd"]) as? String,
            usage: usage(from: json["rate_limits"] as? [String: Any], now: now)
        )
    }

    private static func usage(from limits: [String: Any]?, now: Date) -> UsageSnapshot? {
        guard let limits else { return nil }
        let fiveHour = window(limits["five_hour"])
        let sevenDay = window(limits["seven_day"])
        guard fiveHour != nil || sevenDay != nil else { return nil }
        return UsageSnapshot(fiveHour: fiveHour, sevenDay: sevenDay, updatedAt: now)
    }

    private static func window(_ value: Any?) -> UsageWindow? {
        guard let dict = value as? [String: Any],
              let used = JSON.double(dict["used_percentage"] ?? dict["utilization"])
        else { return nil }
        return UsageWindow(usedPercentage: used, resetsAt: JSON.date(dict["resets_at"]))
    }

    /// The line Claude Code shows under the prompt: "Opus 5.5 · proj · 5h 34% · wk 12%".
    public static func render(_ input: StatuslineInput) -> String {
        let percent = { (label: String, window: UsageWindow?) in
            window.map { "\(label) \(Int($0.usedPercentage.rounded()))%" }
        }
        let parts: [String?] = [
            input.model,
            input.cwd.map { ($0 as NSString).lastPathComponent },
            percent("5h", input.usage?.fiveHour),
            percent("wk", input.usage?.sevenDay),
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}
