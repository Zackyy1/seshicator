#if DEBUG
import ClaudicatorCore
import SwiftUI

// Uses PreviewProvider (not the #Preview macro) so it still compiles without Xcode.
// In Xcode: open Package.swift, select the ClaudicatorKit scheme, open this file, show the canvas.

enum PreviewData {
    static let now = Date()
    static let geometry = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        notchSize: CGSize(width: 185, height: 32),
        hasNotch: true
    )

    static let state: SessionsState = {
        let working = SessionSnapshot(
            id: "a", pid: 1, cwd: "/Users/me/Github/claudicator", name: "Notch widget for Claude",
            phase: .working, activity: "Editing NotchRootView.swift", lastPrompt: "make the glow pulse twice",
            startedAt: now.addingTimeInterval(-900), updatedAt: now, phaseChangedAt: now.addingTimeInterval(-74),
            history: [
                ActivityEntry(text: "Reading NotchShape.swift", tool: "Read", at: now.addingTimeInterval(-40)),
                ActivityEntry(text: "Run unit tests", tool: "Bash", at: now.addingTimeInterval(-20)),
                ActivityEntry(text: "Editing NotchRootView.swift", tool: "Edit", at: now.addingTimeInterval(-3)),
            ],
            hasHookData: true, isLive: true
        )
        let done = SessionSnapshot(
            id: "b", pid: 2, cwd: "/Users/me/Github/worthies", name: "Web sidebar layout", phase: .done,
            startedAt: now.addingTimeInterval(-3600), updatedAt: now.addingTimeInterval(-30),
            phaseChangedAt: now.addingTimeInterval(-30), hasHookData: true, isLive: true
        )
        let usage = UsageSnapshot(
            fiveHour: UsageWindow(usedPercentage: 34, resetsAt: now.addingTimeInterval(7_980)),
            sevenDay: UsageWindow(usedPercentage: 71, resetsAt: now.addingTimeInterval(356_400)),
            updatedAt: now
        )
        return SessionsState(sessions: ["a": working, "b": done], usage: usage)
    }()

    /// Same sessions with only the primary (working) one switched to another phase.
    static func state(primaryPhase phase: Phase) -> SessionsState {
        var copy = state
        copy.sessions["a"]?.phase = phase
        copy.sessions["b"] = nil
        return copy
    }

    /// Primary session with two subagents running (widens the collapsed island).
    static var stateWithSubagents: SessionsState {
        var copy = state
        copy.sessions["a"]?.activeSubagents = ["x", "y"]
        return copy
    }

    /// A focus 25 minutes in, currently waiting on the user.
    static let focus: FocusSession = {
        var session = FocusEngine.start(at: now.addingTimeInterval(-1_500), usage: UsageSnapshot(
            fiveHour: UsageWindow(usedPercentage: 22, resetsAt: nil), sevenDay: UsageWindow(usedPercentage: 69, resetsAt: nil),
            updatedAt: now.addingTimeInterval(-1_500)))
        for second in stride(from: -1_499, through: 0, by: 1) {
            let phase: Phase = second < -300 ? (second % 240 < -40 ? .working : .done) : .working
            let sessions = [SessionSnapshot(id: "a", cwd: "/p", phase: phase, updatedAt: now, isLive: true)]
            session = FocusEngine.tick(session, sessions: sessions, now: now.addingTimeInterval(Double(second)), nudgeInterval: 60).focus
        }
        return session
    }()

    @MainActor static func view(_ mode: NotchMode, state: SessionsState = state, focus: FocusSession? = nil) -> some View {
        view(ui: NotchUIModel(geometry: geometry, mode: mode), state: state, focus: focus)
    }

    @MainActor static func view(ui: NotchUIModel, state: SessionsState = state, focus: FocusSession? = nil) -> some View {
        let store = SessionStore(state: state)
        return NotchRootView(store: store, focus: FocusStore(sessions: store, settings: FocusSettings(), current: focus), ui: ui)
            .frame(width: geometry.panelFrame.width, height: geometry.panelFrame.height)
            .background(Color(white: 0.85))
    }
}

struct NotchRootView_Previews: PreviewProvider {
    static var previews: some View {
        PreviewData.view(.collapsed).previewDisplayName("Collapsed")
        PreviewData.view(.hover).previewDisplayName("Hover")
        PreviewData.view(.expanded).previewDisplayName("Expanded")
        PreviewData.view(.collapsed, state: PreviewData.stateWithSubagents).previewDisplayName("Collapsed · subagents")
        PreviewData.view(.hover, focus: PreviewData.focus).previewDisplayName("Hover · focus")
        PreviewData.view(.expanded, focus: PreviewData.focus).previewDisplayName("Expanded · focus")
    }
}
#endif
