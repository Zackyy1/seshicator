import ClaudicatorCore
import Foundation
import Observation

/// A one-off visual signal (finish, attention, focus nudge). `id` changes on every flash.
struct Flash: Equatable {
    enum Kind { case done, attention, nudge }
    let id = UUID()
    let kind: Kind
}

@MainActor
@Observable
final class SessionStore {
    static let registryPollInterval: TimeInterval = 1.5

    private(set) var state: SessionsState
    private(set) var flash: Flash?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored var onUsageChange: ((UsageSnapshot) -> Void)?

    init(state: SessionsState = .empty) {
        self.state = state
    }

    var sessions: [SessionSnapshot] { SessionReducer.visibleSessions(state) }
    var primary: SessionSnapshot? { sessions.first }
    var usage: UsageSnapshot? { state.usage }
    var isVisible: Bool { primary != nil }
    /// Subagents running right now across all visible sessions.
    var subagentCount: Int { sessions.reduce(0) { $0 + $1.subagentCount } }

    func start() {
        refreshRegistry()
        timer = Timer.scheduledTimer(withTimeInterval: Self.registryPollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshRegistry() }
        }
    }

    func receive(_ message: WireMessage) {
        switch message {
        case .hook(let event):
            let previous = state.sessions[event.sessionId]?.phase
            state = SessionReducer.apply(event, to: state)
            signalTransition(from: previous, to: state.sessions[event.sessionId]?.phase)
        case .usage(let usage):
            let next = SessionReducer.apply(usage: usage, to: state)
            guard next != state else { return }
            state = next
            onUsageChange?(usage)
        }
    }

    func refreshRegistry() {
        let next = SessionReducer.merge(registry: RegistryScanner.scan(), into: state, now: Date())
        if next != state { state = next }
    }

    private func signalTransition(from previous: Phase?, to current: Phase?) {
        guard previous != current else { return }
        switch current {
        case .done: flash = Flash(kind: .done)
        case .waiting: flash = Flash(kind: .attention)
        default: break
        }
    }

    #if DEBUG
    /// Lets previews fire the glow without a real session.
    func simulateFlash(_ kind: Flash.Kind) { flash = Flash(kind: kind) }

    /// Lets the promo stage mark scripted sessions live without scanning the real registry.
    func simulateRegistry(_ entries: [RegistryEntry]) {
        state = SessionReducer.merge(registry: entries, into: state, now: Date())
    }
    #endif
}
