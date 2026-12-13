import Foundation

/// Persists email pairs that the user has dismissed as "not a match" (potential duplicates).
/// Stored as a JSON array of sorted email pair strings like "alice@a.com|bob@b.com".
final class DismissedDuplicatesStore {
    private let fileURL: URL

    init() {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first!
        let appDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("dismissed_duplicates.json")
    }

    func load() -> Set<String> {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(Set<String>.self, from: data)
        } catch {
            return []
        }
    }

    func save(_ pairs: Set<String>) {
        do {
            let data = try JSONEncoder().encode(pairs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save dismissed duplicates: \(error)")
        }
    }
}
