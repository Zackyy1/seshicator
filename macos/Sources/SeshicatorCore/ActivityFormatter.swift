import Foundation

/// Turns a tool call into a short, human one-liner ("Editing App.swift").
public enum ActivityFormatter {
    public static let maxLength = 90

    public static func describe(tool: String, input: [String: Any]) -> String {
        oneLine(rawDescription(tool: tool, input: input))
    }

    private static func rawDescription(tool: String, input: [String: Any]) -> String {
        let string = { (key: String) in (input[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let fileName = string("file_path").map { ($0 as NSString).lastPathComponent }

        switch tool {
        case "Bash":
            if let description = string("description") { return description }
            return string("command").map { "$ " + firstLine($0) } ?? "Running a command"
        case "Read": return "Reading \(fileName ?? "a file")"
        case "Edit", "MultiEdit": return "Editing \(fileName ?? "a file")"
        case "Write": return "Writing \(fileName ?? "a file")"
        case "NotebookEdit": return "Editing notebook"
        case "Grep": return string("pattern").map { "Searching for “\($0)”" } ?? "Searching code"
        case "Glob": return string("pattern").map { "Finding \($0)" } ?? "Finding files"
        case "WebSearch": return string("query").map { "Searching web: \($0)" } ?? "Searching the web"
        case "WebFetch":
            let host = string("url").flatMap { URL(string: $0)?.host }
            return host.map { "Fetching \($0)" } ?? "Fetching a page"
        case "Task", "Agent": return string("description").map { "Agent: \($0)" } ?? "Running an agent"
        case "TodoWrite": return "Updating todo list"
        case "AskUserQuestion":
            let first = (input["questions"] as? [[String: Any]])?.first?["question"] as? String
            return first.map { "Asks: \($0)" } ?? "Asking you a question"
        case "ExitPlanMode": return "Plan ready for review"
        case "Skill": return string("skill").map { "Using skill \($0)" } ?? "Using a skill"
        default:
            return mcpDescription(tool) ?? tool
        }
    }

    /// "mcp__github__create_issue" -> "github › create issue"
    private static func mcpDescription(_ tool: String) -> String? {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3, parts[0] == "mcp" else { return nil }
        let action = parts[2...].joined(separator: " ").replacingOccurrences(of: "_", with: " ")
        return "\(parts[1]) › \(action)"
    }

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    }

    /// First non-empty line, whitespace-collapsed, truncated with an ellipsis.
    public static func oneLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength - 1)) + "…"
    }
}

public enum DurationFormatter {
    /// "42s", "3m 12s", "2h 13m", "4d 3h"
    public static func short(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let (days, hours, minutes, secs) = (total / 86_400, total % 86_400 / 3_600, total % 3_600 / 60, total % 60)
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }
}
