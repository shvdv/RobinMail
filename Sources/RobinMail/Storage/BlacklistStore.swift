import Foundation

/// Persists blacklist to a JSON file in the app's support directory.
final class BlacklistStore {
    private let fileURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("blacklist.json")
    }

    private static let defaultsSeededKey = "BlacklistDefaultsSeeded"

    func load() -> Blacklist {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            // First launch — return pre-filled defaults so new users
            // see useful example patterns in the exclusions UI.
            UserDefaults.standard.set(true, forKey: Self.defaultsSeededKey)
            return .defaults
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var blacklist = try JSONDecoder().decode(Blacklist.self, from: data)

            // One-time migration: seed default patterns for existing users
            // who have an empty patterns list (e.g. upgraded from a version
            // before defaults were added).
            if !UserDefaults.standard.bool(forKey: Self.defaultsSeededKey) {
                UserDefaults.standard.set(true, forKey: Self.defaultsSeededKey)
                if blacklist.excludedPatterns.isEmpty {
                    blacklist.excludedPatterns = Blacklist.defaults.excludedPatterns
                    save(blacklist)
                }
            }

            return blacklist
        } catch {
            return .defaults
        }
    }

    func save(_ blacklist: Blacklist) {
        do {
            let data = try JSONEncoder().encode(blacklist)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save blacklist: \(error)")
        }
    }
}
