import Foundation

/// What a Claude Code session is doing, as far as the widget can tell.
public enum Phase: String, Codable, Sendable {
    case idle
    case working
    /// Blocked on the user (permission prompt, question).
    case waiting
    /// Finished its last turn.
    case done
}

public struct ActivityEntry: Codable, Equatable, Sendable {
    public var text: String
    public var tool: String?
    public var at: Date

    public init(text: String, tool: String?, at: Date) {
        self.text = text
        self.tool = tool
        self.at = at
    }
}

public struct SessionSnapshot: Equatable, Sendable, Identifiable {
    public var id: String
    public var pid: Int32?
    public var cwd: String
    public var name: String?
    public var phase: Phase
    public var activity: String?
    public var lastPrompt: String?
    public var startedAt: Date?
    public var updatedAt: Date
    public var phaseChangedAt: Date
    public var history: [ActivityEntry]
    /// Ids of subagents started but not yet stopped (foreground or background).
    public var activeSubagents: [String]
    /// True once any hook event arrived for this session (hooks are more precise than the registry).
    public var hasHookData: Bool
    /// True while the session appears in Claude Code's live session registry.
    public var isLive: Bool

    public init(id: String, pid: Int32? = nil, cwd: String, name: String? = nil, phase: Phase = .idle,
                activity: String? = nil, lastPrompt: String? = nil, startedAt: Date? = nil,
                updatedAt: Date, phaseChangedAt: Date? = nil, history: [ActivityEntry] = [],
                activeSubagents: [String] = [], hasHookData: Bool = false, isLive: Bool = false) {
        self.id = id
        self.pid = pid
        self.cwd = cwd
        self.name = name
        self.phase = phase
        self.activity = activity
        self.lastPrompt = lastPrompt
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.phaseChangedAt = phaseChangedAt ?? updatedAt
        self.history = history
        self.activeSubagents = activeSubagents
        self.hasHookData = hasHookData
        self.isLive = isLive
    }

    public var projectName: String { (cwd as NSString).lastPathComponent }
    public var title: String { name ?? projectName }
    public var subagentCount: Int { activeSubagents.count }
    /// Claude is doing something: its own turn, or subagents that outlive the turn.
    public var isBusy: Bool { phase == .working || !activeSubagents.isEmpty }

    /// Copy with a new phase, stamping the transition time only when the phase actually changes.
    func transitioned(to newPhase: Phase, at date: Date) -> SessionSnapshot {
        var copy = self
        if copy.phase != newPhase {
            copy.phase = newPhase
            copy.phaseChangedAt = date
        }
        return copy
    }
}

public struct UsageWindow: Codable, Equatable, Sendable {
    public var usedPercentage: Double
    public var resetsAt: Date?

    public init(usedPercentage: Double, resetsAt: Date?) {
        self.usedPercentage = usedPercentage
        self.resetsAt = resetsAt
    }
}

public struct UsageSnapshot: Codable, Equatable, Sendable {
    public var fiveHour: UsageWindow?
    public var sevenDay: UsageWindow?
    public var updatedAt: Date

    public init(fiveHour: UsageWindow?, sevenDay: UsageWindow?, updatedAt: Date) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.updatedAt = updatedAt
    }
}

public struct SessionsState: Equatable, Sendable {
    public var sessions: [String: SessionSnapshot]
    public var usage: UsageSnapshot?

    public init(sessions: [String: SessionSnapshot] = [:], usage: UsageSnapshot? = nil) {
        self.sessions = sessions
        self.usage = usage
    }

    public static let empty = SessionsState()
}
