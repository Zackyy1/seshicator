import ClaudicatorCore
import Foundation

/// Reads Claude Code's live-session registry (`~/.claude/sessions/*.json`).
enum RegistryScanner {
    static func scan(directory: URL = Paths.claudeSessions) -> [RegistryEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap(RegistryEntry.parse)
            .filter { $0.isInteractive && isAlive(pid: $0.pid) }
    }

    /// The registry file can outlive a crashed process, so confirm the PID still exists.
    static func isAlive(pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }
}

enum UsageCache {
    static func load(from url: URL = Paths.usageCache) -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }

    static func save(_ usage: UsageSnapshot, to url: URL = Paths.usageCache) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try encoder.encode(usage).write(to: url, options: .atomic)
        } catch {
            NSLog("Claudicator: could not cache usage: %@", error.localizedDescription)
        }
    }
}
