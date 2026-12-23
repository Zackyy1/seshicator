import AppKit
import SeshicatorCore

/// Lets a downloaded app work on its own: puts the bundled hook CLI in ~/.seshicator/bin and has it wire up
/// Claude Code. Runs on first launch and after an update, so hooks the user removed later stay removed.
@MainActor
enum HookSetup {
    static func runIfNeeded() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              let bundled = Bundle.main.url(forAuxiliaryExecutable: "seshicator-hook") else { return }
        let target = Paths.appSupport.appendingPathComponent("bin/seshicator-hook")
        do {
            // Bytes, not copyItem: a copy would keep the quarantine flag and macOS would block the hook.
            let binary = try Data(contentsOf: bundled)
            let current = try? Data(contentsOf: target)
            guard binary != current else { return }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try binary.write(to: target, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            do {
                try install(using: target)
            } catch {
                // Put things back so the next launch tries again.
                if let current {
                    try? current.write(to: target, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
                } else {
                    try? FileManager.default.removeItem(at: target)
                }
                throw error
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Seshicator couldn't connect to Claude Code"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    private static func install(using hook: URL) throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = hook
        process.arguments = ["install"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "Seshicator", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}
