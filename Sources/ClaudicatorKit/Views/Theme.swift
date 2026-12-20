import ClaudicatorCore
import SwiftUI

/// Black glass of the notch, warm graphite underneath, Claude's terracotta as the one accent.
enum Theme {
    // Accent: Claude orange, with a deeper clay shade for the start of gradient fills.
    static let claude = Color(hex: 0xD97757)
    static let clay = Color(hex: 0x9A4A30)

    // Phases: orange = working, amber = asking you something, green = idle / finished.
    static let working = claude
    static let waiting = Color(hex: 0xE8B04B)
    static let ready = Color(hex: 0x4CC38A)
    static let danger = Color(hex: 0xE5484D)
    static let dangerDeep = Color(hex: 0x8F2A2E)

    // Warm neutral ramp.
    static let surfaceBottom = Color(hex: 0x1A1815)
    static let edge = Color(hex: 0xEFE9DE).opacity(0.14)
    static let focusEdge = claude.opacity(0.45)
    static let cardTop = Color(hex: 0x1F1D1A)
    static let cardBottom = Color(hex: 0x1A1816)
    static let track = Color(hex: 0xEFE9DE).opacity(0.08)
    static let hairline = Color(hex: 0xEFE9DE).opacity(0.08)
    static let rail = Color(hex: 0xEFE9DE).opacity(0.14)
    static let primaryText = Color(hex: 0xEFE9DE)
    static let secondaryText = Color(hex: 0xAAA398)
    static let tertiaryText = Color(hex: 0x8A847A)
    /// Text on a filled Claude-orange control.
    static let onAccent = Color(hex: 0x1A1210)

    // Type: three sizes, 400 and 500 only; figures and meta in SF Mono.
    static let titleFont = Font.system(size: 13, weight: .medium)
    static let bodyFont = Font.system(size: 12)
    static let wingFont = Font.system(size: 12, weight: .medium)
    static let metaFont = Font.system(size: 11)
    static let numberFont = Font.system(size: 11, design: .monospaced)
    static let slotFont = Font.system(size: 11, weight: .medium, design: .monospaced)
    static let figureFont = Font.system(size: 20, weight: .medium).monospacedDigit()

    static let dangerThreshold = 85.0

    /// Fill for usage meters: clay → Claude orange, turning red near the limit.
    static func usageGradient(_ percent: Double) -> [Color] {
        percent >= dangerThreshold ? [dangerDeep, danger] : [clay, claude]
    }

    static func usageColor(_ percent: Double) -> Color {
        percent >= dangerThreshold ? danger : claude
    }

    static func color(for phase: Phase) -> Color {
        switch phase {
        case .working: return working
        case .waiting: return waiting
        case .done, .idle: return ready
        }
    }

    static func label(for phase: Phase) -> String {
        switch phase {
        case .working: return "Working"
        case .waiting: return "Needs input"
        case .done: return "Done"
        case .idle: return "Idle"
        }
    }

    static func icon(forTool tool: String?) -> String {
        switch tool {
        case "Bash": return "terminal"
        case "Read": return "doc.text"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "pencil"
        case "Grep", "Glob": return "magnifyingglass"
        case "WebFetch", "WebSearch": return "globe"
        case "Task", "Agent": return "person.2"
        case "TodoWrite": return "checklist"
        case let name? where name.hasPrefix("mcp__"): return "puzzlepiece.extension"
        default: return "gearshape"
        }
    }
}

/// Shared spacing and motion steps, all on the 4pt grid.
enum Metrics {
    static let rowHeight: CGFloat = 16
    static let cardPadding: CGFloat = 12
    static let cardRadius: CGFloat = 12
    static let meterHeight: CGFloat = 6
    static let fade = Animation.easeOut(duration: 0.2)
    static let tween = Animation.easeOut(duration: 0.5)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
