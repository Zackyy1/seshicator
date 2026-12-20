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
@MainActor
final class NotchPanelController {
    private static let hoverDelay: TimeInterval = 0.12
    private static let collapseDelay: TimeInterval = 0.3
    private static let hitSlop: CGFloat = 4

    private let store: SessionStore
    private let focus: FocusStore
    private let ui: NotchUIModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var pendingTransition: DispatchWorkItem?

    init?(store: SessionStore, focus: FocusStore) {
        guard let geometry = NotchGeometry.current() else { return nil }
        self.store = store
        self.focus = focus
        self.ui = NotchUIModel(geometry: geometry)
        self.panel = NotchPanel(frame: geometry.panelFrame)

        let host = FirstMouseHostingView(rootView: NotchRootView(store: store, focus: focus, ui: ui))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()

        installMouseMonitors()
        observeScreenChanges()
        observeVisibility()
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
    }

    private func updateForMouse() {
        let visible = isVisible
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
