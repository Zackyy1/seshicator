import SeshicatorCore
import Foundation

/// Edits ~/.claude/settings.json in place, after writing a timestamped backup next to it.
enum Installer {
    static func run(install: Bool) -> Int32 {
        let url = Paths.claudeSettings
        do {
            let original = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : Data("{}".utf8)
            guard let settings = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                return fail("\(url.path) is not a JSON object; not touching it.")
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try backup(original, of: url)

            let updated: [String: Any]
            if install {
                let result = SettingsInstaller.install(into: settings, hookBinary: executablePath())
                updated = result.settings
                if !result.statuslineInstalled {
                    print("Note: you already have a statusLine; left it alone. Usage % will not update until it forwards to seshicator-hook.")
                }
            } else {
                updated = SettingsInstaller.uninstall(from: settings)
            }

            let data = try JSONSerialization.data(withJSONObject: updated, options: [.prettyPrinted, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            print(install ? "Installed Seshicator hooks into \(url.path)" : "Removed Seshicator hooks from \(url.path)")
            return 0
        } catch {
            return fail("Could not update \(url.path): \(error.localizedDescription)")
        }
    }

    private static func backup(_ data: Data, of url: URL) throws {
        let stamp = Int(Date().timeIntervalSince1970)
        let target = url.deletingLastPathComponent().appendingPathComponent("settings.json.seshicator-backup-\(stamp)")
        try data.write(to: target)
        print("Backup: \(target.path)")
    }

    private static func executablePath() -> String {
        URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data("seshicator-hook: \(message)\n".utf8))
        return 1
    }
}
