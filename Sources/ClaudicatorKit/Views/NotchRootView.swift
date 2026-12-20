import ClaudicatorCore
import SwiftUI

/// Fills the (transparent) panel; draws the island pinned to the top centre.
struct NotchRootView: View {
    let store: SessionStore
    let focus: FocusStore
    let ui: NotchUIModel

    private static let morph = Animation.spring(response: 0.4, dampingFraction: 0.9)

    var body: some View {
        let visible = NotchUIModel.isVisible(store: store, focus: focus)
        let size = ui.shapeSize(visible: visible)
        let shape = NotchShape(bottomRadius: Layout.bottomRadius(for: ui.mode))

        VStack(spacing: 0) {
            island(visible: visible)
                .frame(width: size.width, height: size.height, alignment: .top)
                .background(IslandSurface(notchHeight: ui.geometry.notchSize.height))
                .clipShape(shape)
                .overlay { IslandEdge(shape: shape, isFocused: focus.isActive) }
                .overlay { if store.primary?.phase == .waiting { shape.stroke(Theme.waiting.opacity(0.6), lineWidth: 1) } }
                .modifier(FlashEffect(flash: store.flash, shape: shape))
                .modifier(FlashEffect(flash: focus.nudge, shape: shape))
                .contentShape(shape)
                .onTapGesture { ui.toggleExpanded() }
                .opacity(visible || ui.geometry.hasNotch ? 1 : 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Self.morph, value: ui.mode)
        .animation(Self.morph, value: visible)
        .animation(Self.morph, value: ui.contentHeights)
        .animation(Self.morph, value: ui.showsSideSlots)
        .onChange(of: store.subagentCount > 0, initial: true) { _, hasAgents in ui.showsSideSlots = hasAgents }
    }

    @ViewBuilder
    private func island(visible: Bool) -> some View {
        let sessions = store.sessions
        VStack(spacing: 0) {
            CollapsedRow(primary: store.primary, otherCount: max(sessions.count - 1, 0), usage: store.usage,
                         subagentCount: store.subagentCount, geometry: ui.geometry,
                         compact: ui.mode == .collapsed, showsSideSlots: ui.showsSideSlots)
                .opacity(visible ? 1 : 0)
            if visible {
                switch ui.mode {
                case .collapsed:
                    EmptyView()
                case .hover:
                    HoverDetail(primary: store.primary, otherCount: max(sessions.count - 1, 0),
                                subagentCount: store.subagentCount, usage: store.usage, focus: focus,
                                showInfo: { ui.mode = .expanded })
                        .measuringHeight(for: .hover, into: ui)
                        .transition(.opacity.combined(with: .offset(y: -8)))
                case .expanded:
                    ExpandedDetail(sessions: sessions, usage: store.usage, focus: focus)
                        .measuringHeight(for: .expanded, into: ui)
                        .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Pure black where it meets the menu bar, easing into warm graphite below, so even the
/// collapsed island reads as its own object rather than a wider camera housing.
private struct IslandSurface: View {
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.black.frame(height: notchHeight * 0.4)
            LinearGradient(colors: [.black, Theme.surfaceBottom], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Hairline around the island that is invisible at the screen edge and fades in toward the bottom.
/// During a focus it takes a faint Claude-orange tint, so a running focus is visible at a glance.
private struct IslandEdge: View {
    let shape: NotchShape
    let isFocused: Bool

    var body: some View {
        let color = isFocused ? Theme.focusEdge : Theme.edge
        shape
            .stroke(LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            .animation(Metrics.tween, value: isFocused)
            .allowsHitTesting(false)
    }
}

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    /// Reports the view's natural height so the island can size itself to fit.
    func measuringHeight(for mode: NotchMode, into ui: NotchUIModel) -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
            .onPreferenceChange(HeightKey.self) { height in
                let rounded = height.rounded(.up)
                if rounded > 0, ui.contentHeights[mode] != rounded { ui.contentHeights[mode] = rounded }
            }
    }
}

/// Finish/attention flash: one hairline pulse in the phase colour, no glow, no bounce.
/// A focus nudge pulses twice in Claude orange, heavier, so it registers from across the room.
private struct FlashEffect: ViewModifier {
    let flash: Flash?
    let shape: NotchShape

    func body(content: Content) -> some View {
        let kind = flash?.kind ?? .done
        content.keyframeAnimator(initialValue: 0.0, trigger: flash?.id) { view, strength in
            view.overlay(shape.stroke(Self.color(kind).opacity(strength), lineWidth: kind == .nudge ? 2.5 : 1.5))
        } keyframes: { _ in
            KeyframeTrack {
                if kind == .nudge {
                    CubicKeyframe(1, duration: 0.15)
                    CubicKeyframe(0.15, duration: 0.35)
                    CubicKeyframe(1, duration: 0.15)
                    CubicKeyframe(1, duration: 0.5)
                    CubicKeyframe(0, duration: 1.2)
                } else {
                    CubicKeyframe(1, duration: 0.2)
                    CubicKeyframe(1, duration: 0.4)
                    CubicKeyframe(0, duration: 1.2)
                }
            }
        }
    }

    private static func color(_ kind: Flash.Kind) -> Color {
        switch kind {
        case .done: return Theme.ready
        case .attention: return Theme.waiting
        case .nudge: return Theme.claude
        }
    }
}
