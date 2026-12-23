import Foundation

/// Pure state transitions. Every function returns a new state; inputs are never modified.
public enum SessionReducer {
    public static let historyLimit = 8
    /// How long a hook-only session survives without appearing in the registry.
    static let registryGrace: TimeInterval = 5
    /// Tools that block on the user mid-turn without emitting a Notification hook.
    static let userBlockingTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    // MARK: Hook events

    public static func apply(_ event: HookEvent, to state: SessionsState) -> SessionsState {
        var next = state
        if event.kind == .sessionEnd {
            next.sessions[event.sessionId] = nil
            return next
        }
        let current = state.sessions[event.sessionId] ?? SessionSnapshot(
            id: event.sessionId, cwd: event.cwd ?? "", startedAt: event.at, updatedAt: event.at
        )
        var session = transition(current, with: event)
        session.updatedAt = event.at
        session.hasHookData = true
        if let cwd = event.cwd, !cwd.isEmpty { session.cwd = cwd }
        next.sessions[event.sessionId] = session
        return next
    }

    private static func transition(_ session: SessionSnapshot, with event: HookEvent) -> SessionSnapshot {
        switch event.kind {
        case .sessionStart:
            var next = session.transitioned(to: .idle, at: event.at)
            next.activity = nil
            next.activeSubagents = []
            return next
        case .subagentStart:
            var next = session
            next.activeSubagents = session.activeSubagents + [event.agentId ?? UUID().uuidString]
            return next
        case .subagentStop:
            var next = session
            next.activeSubagents = removingOne(event.agentId, from: session.activeSubagents)
            return next
        case .userPromptSubmit:
            var next = session.transitioned(to: .working, at: event.at)
            next.activity = "Thinking…"
            next.lastPrompt = event.prompt ?? session.lastPrompt
            return next
        case .preToolUse:
            let phase: Phase = event.tool.map(userBlockingTools.contains) == true ? .waiting : .working
            var next = session.transitioned(to: phase, at: event.at)
            next.activity = event.activity ?? event.tool
            if let text = next.activity {
                next.history = Array((session.history + [ActivityEntry(text: text, tool: event.tool, at: event.at)]).suffix(historyLimit))
            }
            return next
        case .postToolUse:
            return session.transitioned(to: .working, at: event.at)
        case .notification:
            guard !isIdleNudge(event) else { return session }
            var next = session.transitioned(to: .waiting, at: event.at)
            next.activity = event.message ?? "Needs your input"
            return next
        case .stop:
            return session.transitioned(to: .done, at: event.at)
        case .sessionEnd, .other:
            return session
        }
    }

    /// Drops the subagent with `id`, or the oldest one when the stop event carries no id.
    private static func removingOne(_ id: String?, from agents: [String]) -> [String] {
        guard let index = id.flatMap(agents.firstIndex(of:)) ?? agents.indices.first else { return agents }
        return Array(agents[..<index] + agents[(index + 1)...])
    }

    /// The "Claude is waiting for your input" reminder fires after a turn already ended.
    private static func isIdleNudge(_ event: HookEvent) -> Bool {
        if event.notificationType == "idle_prompt" { return true }
        return event.message?.localizedCaseInsensitiveContains("waiting for your input") ?? false
    }

    // MARK: Usage

    public static func apply(usage: UsageSnapshot, to state: SessionsState) -> SessionsState {
        if let existing = state.usage, existing.updatedAt > usage.updatedAt { return state }
        var next = state
        next.usage = usage
        return next
    }

    // MARK: Registry

    /// Reconciles with the live-session registry. `registry` must already be filtered to
    /// alive, interactive processes.
    public static func merge(registry: [RegistryEntry], into state: SessionsState, now: Date) -> SessionsState {
        var sessions: [String: SessionSnapshot] = [:]
        for entry in registry {
            sessions[entry.sessionId] = reconcile(state.sessions[entry.sessionId], with: entry, now: now)
        }
        for (id, session) in state.sessions where sessions[id] == nil {
            guard now.timeIntervalSince(session.updatedAt) < registryGrace else { continue }
            var pending = session
            pending.isLive = false
            sessions[id] = pending
        }
        var next = state
        next.sessions = sessions
        return next
    }

    private static func reconcile(_ existing: SessionSnapshot?, with entry: RegistryEntry, now: Date) -> SessionSnapshot {
        var session = existing ?? SessionSnapshot(
            id: entry.sessionId, cwd: entry.cwd, phase: entry.phase ?? .idle,
            startedAt: entry.startedAt, updatedAt: entry.statusUpdatedAt ?? now
        )
        session.pid = entry.pid
        session.name = entry.name ?? session.name
        session.startedAt = entry.startedAt ?? session.startedAt
        session.isLive = true
        if session.cwd.isEmpty { session.cwd = entry.cwd }
        return registryOverride(session, entry: entry)
    }

    /// Registry status wins only when it is newer than our last hook event, and only for
    /// transitions hooks can miss (Esc interrupts emit no Stop; sessions without hooks).
    private static func registryOverride(_ session: SessionSnapshot, entry: RegistryEntry) -> SessionSnapshot {
        guard let phase = entry.phase, let statusAt = entry.statusUpdatedAt else { return session }
        guard !session.hasHookData || statusAt > session.updatedAt else { return session }
        // Idle with no newer hook means nothing is running: subagents killed by an Esc
        // interrupt never send SubagentStop, and a stale count would read as "busy" forever.
        var session = session
        if phase == .idle { session.activeSubagents = [] }
        switch (session.phase, phase) {
        case (.working, .idle):
            var next = session.transitioned(to: .idle, at: statusAt)
            next.activity = nil
            return next
        case (.idle, .working), (.done, .working):
            return session.transitioned(to: .working, at: statusAt)
        default:
            return session
        }
    }

    // MARK: Selection

    public static func visibleSessions(_ state: SessionsState) -> [SessionSnapshot] {
        state.sessions.values
            .filter(\.isLive)
            .sorted { lhs, rhs in
                let (l, r) = (priority(lhs.phase), priority(rhs.phase))
                return l != r ? l < r : lhs.updatedAt > rhs.updatedAt
            }
    }

    /// The session the collapsed pill represents.
    public static func primary(_ state: SessionsState) -> SessionSnapshot? {
        visibleSessions(state).first
    }

    private static func priority(_ phase: Phase) -> Int {
        switch phase {
        case .waiting: return 0
        case .working: return 1
        case .done: return 2
        case .idle: return 3
        }
    }
}
