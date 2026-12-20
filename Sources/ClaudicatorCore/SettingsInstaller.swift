import Foundation

/// Adds/removes Claudicator's hooks and statusline in a Claude Code settings dictionary.
/// Pure: takes a settings dictionary and returns a new one.
public enum SettingsInstaller {
    public static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd",
                                       "SubagentStart", "SubagentStop"]
    static let marker = "claudicator-hook"
    static let toolEvents: Set<String> = ["PreToolUse", "PostToolUse"]
    static let hookTimeoutSeconds = 5

    public struct Result {
        public let settings: [String: Any]
        /// False when another statusline was already configured and left in place.
        public let statuslineInstalled: Bool
    }

    public static func install(into settings: [String: Any], hookBinary: String) -> Result {
        var next = uninstall(from: settings)
        var hooks = next["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var group: [String: Any] = [
                "hooks": [["type": "command", "command": "\(hookBinary) event", "timeout": hookTimeoutSeconds]],
            ]
            if toolEvents.contains(event) { group["matcher"] = "*" }
            hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [group]
        }
        next["hooks"] = hooks

        let canOwnStatusline = next["statusLine"] == nil
        if canOwnStatusline {
            next["statusLine"] = ["type": "command", "command": "\(hookBinary) statusline", "padding": 0]
        }
        return Result(settings: next, statuslineInstalled: canOwnStatusline)
    }

    public static func uninstall(from settings: [String: Any]) -> [String: Any] {
        var next = settings
        if let hooks = settings["hooks"] as? [String: Any] {
            var cleaned: [String: Any] = [:]
            for (event, value) in hooks {
                guard let groups = value as? [[String: Any]] else {
                    cleaned[event] = value
                    continue
                }
                let kept = groups.compactMap(withoutOurHooks)
                if !kept.isEmpty { cleaned[event] = kept }
            }
            next["hooks"] = cleaned.isEmpty ? nil : cleaned
        }
        if isOurs(settings["statusLine"]) { next["statusLine"] = nil }
        return next
    }

    private static func withoutOurHooks(_ group: [String: Any]) -> [String: Any]? {
        guard let entries = group["hooks"] as? [[String: Any]] else { return group }
        let kept = entries.filter { !isOurs($0) }
        guard !kept.isEmpty else { return nil }
        var next = group
        next["hooks"] = kept
        return next
    }

    private static func isOurs(_ value: Any?) -> Bool {
        ((value as? [String: Any])?["command"] as? String)?.contains(marker) ?? false
    }
}
