import Foundation
import Testing
@testable import ClaudicatorCore

private let hook = "/u/.claudicator/bin/claudicator-hook"

private func commands(_ settings: [String: Any], _ event: String) -> [String] {
    let groups = (settings["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? []
    return groups.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
}

@Suite struct SettingsInstallerTests {
    @Test func installsAllHooksAndStatusline() {
        let result = SettingsInstaller.install(into: ["model": "opus"], hookBinary: hook)
        for name in SettingsInstaller.events {
            #expect(commands(result.settings, name) == ["\(hook) event"])
        }
        #expect((result.settings["statusLine"] as? [String: Any])?["command"] as? String == "\(hook) statusline")
        #expect(result.statuslineInstalled)
        #expect(result.settings["model"] as? String == "opus")
    }

    @Test func isIdempotentAndPreservesForeignHooks() {
        let existing: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
        let once = SettingsInstaller.install(into: existing, hookBinary: hook).settings
        let twice = SettingsInstaller.install(into: once, hookBinary: hook).settings
        #expect(commands(twice, "Stop") == ["say done", "\(hook) event"])
    }

    @Test func leavesForeignStatuslineAlone() {
        let existing: [String: Any] = ["statusLine": ["type": "command", "command": "my-line"]]
        let result = SettingsInstaller.install(into: existing, hookBinary: hook)
        #expect((result.settings["statusLine"] as? [String: Any])?["command"] as? String == "my-line")
        #expect(!result.statuslineInstalled)
    }

    @Test func uninstallRemovesOnlyOurEntries() {
        let existing: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
        let installed = SettingsInstaller.install(into: existing, hookBinary: hook).settings
        let removed = SettingsInstaller.uninstall(from: installed)
        #expect(commands(removed, "Stop") == ["say done"])
        #expect(commands(removed, "PreToolUse").isEmpty)
        #expect((removed["hooks"] as? [String: Any])?["PreToolUse"] == nil)
        #expect(removed["statusLine"] == nil)
    }
}
