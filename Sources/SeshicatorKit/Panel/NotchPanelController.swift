import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class NotchUIModel {
    var mode: NotchMode = .collapsed
    var geometry: NotchGeometry
    /// Measured height of the detail below the top row, per mode, so the island hugs its content.
    var contentHeights: [NotchMode: CGFloat] = [:]
    /// True while subagents run, which widens the collapsed island by one slot per side.
    var showsSideSlots = false

    init(geometry: NotchGeometry, mode: NotchMode = .collapsed) {
        self.geometry = geometry
        self.mode = mode
    }

    func shapeSize(visible: Bool) -> CGSize {
        geometry.shapeSize(for: mode, visible: visible, contentHeight: contentHeights[mode], sideSlots: showsSideSlots)
    }

    func shapeRect(visible: Bool) -> CGRect {
        geometry.shapeRect(for: mode, visible: visible, contentHeight: contentHeights[mode], sideSlots: showsSideSlots)
    }

    func toggleExpanded() {
        mode = mode == .expanded ? .hover : .expanded
    }

    /// The island shows while any Claude session is live, or while a focus runs without one.
    static func isVisible(store: SessionStore, focus: FocusStore) -> Bool {
        store.isVisible || focus.isActive
    }
}

/// Borderless, non-activating panel that floats over the menu bar and never steals focus.
final class NotchPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click act immediately instead of only activating the window.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the panel and turns mouse position into hover / collapse transitions.
/// The panel ignores the mouse except over the island, so the menu bar stays usable.
/// While another app is fullscreen the island stays out of the way, and only peeks out
/// (with a sound) when a session finishes, needs the user, or a focus nudges.
@MainActor
final class NotchPanelController {
    private static let hoverDelay: TimeInterval = 0.12
    private static let collapseDelay: TimeInterval = 0.3
    private static let hitSlop: CGFloat = 4
    /// How long the island stays out over a fullscreen app after an alert.
    private static let peekDuration: TimeInterval = 6
    private static let fadeDuration: TimeInterval = 0.25

    private let store: SessionStore
    private let focus: FocusStore
    private let ui: NotchUIModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var pendingTransition: DispatchWorkItem?
    private let fullscreen: FullscreenMonitor
    private var pendingPeekEnd: DispatchWorkItem?
    private var isPanelHidden = false
    private var seenFlashID: UUID?
    private var seenNudgeID: UUID?

    init?(store: SessionStore, focus: FocusStore) {
        guard let geometry = NotchGeometry.current() else { return nil }
        self.store = store
        self.focus = focus
        self.ui = NotchUIModel(geometry: geometry)
        self.panel = NotchPanel(frame: geometry.panelFrame)
        self.fullscreen = FullscreenMonitor(screenFrame: geometry.screenFrame)

        let host = FirstMouseHostingView(rootView: NotchRootView(store: store, focus: focus, ui: ui))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()

        installMouseMonitors()
        observeScreenChanges()
        observeVisibility()
        observeAlerts()
        fullscreen.onChange = { [weak self] _ in self?.updateForMouse() }
        fullscreen.start()
    }

    private func installMouseMonitors() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateForMouse() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateForMouse() }
            return event
        }) { monitors.append(local) }
    }

    private func observeScreenChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    private var isVisible: Bool { NotchUIModel.isVisible(store: store, focus: focus) }

    /// Collapse when the last session disappears (and no focus keeps the island up); resize
    /// and re-hit-test when subagent side slots come and go, even if the mouse stays put.
    private func observeVisibility() {
        withObservationTracking {
            _ = isVisible
            _ = store.subagentCount > 0
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if !self.isVisible { self.ui.mode = .collapsed }
                self.ui.showsSideSlots = self.store.subagentCount > 0
                self.updateForMouse()
                self.observeVisibility()
            }
        }
    }

    private func relayout() {
        guard let geometry = NotchGeometry.current() else { return }
        ui.geometry = geometry
        panel.setFrame(geometry.panelFrame, display: true)
        fullscreen.screenFrame = geometry.screenFrame
    }

    // MARK: Fullscreen

    private var isPeeking: Bool { pendingPeekEnd != nil }

    /// Hidden over a fullscreen app, unless peeking for an alert or the user is hovering it.
    private var shouldHide: Bool { fullscreen.isActive && !isPeeking && ui.mode == .collapsed }

    private func observeAlerts() {
        withObservationTracking {
            _ = store.flash
            _ = focus.nudge
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.handleAlerts()
                self.observeAlerts()
            }
        }
    }

    private func handleAlerts() {
        let isSessionAlert = store.flash?.id != seenFlashID
        let isNudge = focus.nudge?.id != seenNudgeID
        seenFlashID = store.flash?.id
        seenNudgeID = focus.nudge?.id
        guard fullscreen.isActive, isSessionAlert || isNudge else { return }
        // Nudges already play their own sound; finish/attention are silent outside fullscreen,
        // where the island is in plain sight, so they only get one here.
        if isSessionAlert, focus.settings.isSoundEnabled { FocusStore.play(focus.settings.soundName) }
        peek()
    }

    private func peek() {
        pendingPeekEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingPeekEnd = nil
            self.updateForMouse()
        }
        pendingPeekEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.peekDuration, execute: work)
        updateForMouse()
    }

    private func setPanelHidden(_ hidden: Bool) {
        guard hidden != isPanelHidden else { return }
        isPanelHidden = hidden
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = hidden ? 0 : 1
        }
    }

    private func updateForMouse() {
        let hidden = shouldHide
        setPanelHidden(hidden)
        let visible = isVisible && !hidden
        let rect = ui.shapeRect(visible: visible).insetBy(dx: -Self.hitSlop, dy: -Self.hitSlop)
        let inside = visible && rect.contains(NSEvent.mouseLocation)
        panel.ignoresMouseEvents = !inside

        if inside {
            if ui.mode == .collapsed { schedule(after: Self.hoverDelay) { $0.ui.mode = .hover } }
            else { cancelPending() }
        } else if ui.mode != .collapsed {
            schedule(after: Self.collapseDelay) { $0.ui.mode = .collapsed }
        } else {
            cancelPending()
        }
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping (NotchPanelController) -> Void) {
        guard pendingTransition == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingTransition = nil
            action(self)
            self.updateForMouse()
        }
        pendingTransition = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelPending() {
        pendingTransition?.cancel()
        pendingTransition = nil
    }
}
