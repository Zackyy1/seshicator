#if DEBUG
import Foundation

/// The story, cued against caption chunks (indices match `script.json` lines):
///  0 If you're running Claude Code   6 So I turned the notch            12 And the second it's done or needs you,
///  1 on a MacBook,                    7 into a tiny Claude dashboard!    13 it gives you a little nudge,
///  2 I made something for you.        8 You can see what Claude          14 so you jump right back in.
///  3 I'd give Claude a task,          9 is working on right now,         15 Honestly?
///  4 grab a coffee,                  10 and how much of your             16 I don't babysit the terminal anymore.
///  5 and come back way after…        11 usage limit is left.             17 What would you want it to show?
@MainActor
enum PromoScenes {
    static func schedule(on d: PromoDirector) {
        before(d)
        dashboard(d)
        nudge(d)
    }

    /// 0–5: a plain MacBook, no island yet. Task, coffee, Claude long finished.
    private static func before(_ d: PromoDirector) {
        let l2 = d.line(2), l3 = d.line(3), l4 = d.line(4), l5 = d.line(5)
        d.at(l2.start) { d.move(.medium, duration: 1.2) }
        d.type("redesign the onboarding flow", from: l3.start, to: l3.end)
        d.at(l3.end + 0.05) { d.commitTyping() }
        d.at(l3.end + 0.3) { d.append(TermLine(text: "⏺ On it!", style: .plain)) }
        d.at(l4.start) { d.showChip("+25 min", symbol: "cup.and.saucer.fill") }
        d.at(l4.start + 0.3) { d.append(TermLine(text: "⏺ Done. Onboarding redesigned.", style: .bright)) }
        d.at(l5.start) {
            d.append(TermLine(text: "  ✓ finished 22 min ago", style: .dim))
            d.move(.terminal)
        }
    }

    /// 6–11: the island appears in the notch, shows the work, then the usage panel.
    private static func dashboard(_ d: PromoDirector) {
        let l6 = d.line(6), l7 = d.line(7), l8 = d.line(8), l9 = d.line(9), l10 = d.line(10)
        d.at(l6.start) { d.move(.notch) }
        d.at(l6.start + 0.25) { d.openSession() }
        d.at(l7.start) { d.hook(.userPromptSubmit, prompt: "now add a dark mode") }
        d.at(l7.start + 0.35) {
            d.setMode(.hover)
            d.focus.start()
        }
        let steps: [(TimeInterval, String, String)] = [
            (l8.start, "Read", "Reading SettingsView.swift"),
            (l9.start, "Edit", "Editing Theme.swift"),
            (l9.start + l9.duration * 0.6, "Bash", "Running tests"),
        ]
        for (time, tool, activity) in steps {
            d.at(time) { d.hook(.preToolUse, tool: tool, activity: activity) }
        }
        d.at(l10.start) {
            d.setUsage(fiveHour: 78, resetsIn: 10_800)
            d.setMode(.expanded)
            d.move(.expanded, duration: 0.6)
        }
    }

    /// 12–17: Claude finishes, the nudge, back to work, pull out to the whole laptop.
    private static func nudge(_ d: PromoDirector) {
        let l12 = d.line(12), l13 = d.line(13), l14 = d.line(14), l15 = d.line(15)
        d.at(l12.start) {
            d.setMode(.hover)
            d.move(.notch, duration: 0.6)
        }
        d.at(l12.start + l12.duration * 0.35) {
            d.hook(.stop)
            d.append(TermLine(text: "⏺ Dark mode is in. Tests pass.", style: .bright))
        }
        d.at(l13.start + 0.1) { d.ping() }
        d.at(l14.start) {
            d.setMode(.collapsed)
            d.move(.medium, duration: 0.7)
        }
        d.type("now add tests", from: l14.start + 0.2, to: l14.end)
        d.at(l14.end + 0.1) {
            d.commitTyping()
            d.hook(.userPromptSubmit, prompt: "now add tests")
        }
        d.at(l15.start) { d.move(.wide, duration: 1.4) }
    }
}
#endif
