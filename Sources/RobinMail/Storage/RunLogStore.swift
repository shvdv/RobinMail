import Foundation

/// Persists run log entries to a JSON file in the app's support directory.
final class RunLogStore {
    private let fileURL: URL

    /// The app's support folder. Tests pass their own temporary folder so they
    /// never touch the user's real data.
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("RobinMail", isDirectory: true)
    }

    init(directory: URL = defaultDirectory) {
        let appDir = directory
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("run_logs.json")
    }

    func load() -> [RunLogEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([RunLogEntry].self, from: data)
        } catch {
            print("Failed to load run logs: \(error)")
            return []
        }
    }

    func save(_ logs: [RunLogEntry]) {
        do {
            let data = try JSONEncoder().encode(logs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save run logs: \(error)")
        }
    }
}
