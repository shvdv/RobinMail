import Foundation

/// Persists user-defined tags to a JSON file in the app's support directory.
final class TagStore {
    private let fileURL: URL
    /// In-memory copy so views can read tags on every redraw without touching the disk.
    private var cachedTags: [String]?

    static let defaultTags = ["Customer", "Prospect", "Partner", "Vendor", "Internal"]

    init(directory: URL = ContactStore.defaultDirectory) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.fileURL = directory.appendingPathComponent("tags.json")
    }

    func load() -> [String] {
        if let cachedTags { return cachedTags }
        let tags = loadFromDisk()
        cachedTags = tags
        return tags
    }

    private func loadFromDisk() -> [String] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Self.defaultTags
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let tags = try JSONDecoder().decode([String].self, from: data)
            return tags.isEmpty ? Self.defaultTags : tags
        } catch {
            return Self.defaultTags
        }
    }

    func save(_ tags: [String]) {
        cachedTags = tags.isEmpty ? Self.defaultTags : tags
        do {
            let data = try JSONEncoder().encode(tags)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save tags: \(error)")
        }
    }

    func addTag(_ tag: String) -> [String] {
        var tags = load()
        let trimmed = tag.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !tags.contains(trimmed) else { return tags }
        tags.append(trimmed)
        save(tags)
        return tags
    }

    func removeTag(_ tag: String) -> [String] {
        var tags = load()
        tags.removeAll { $0 == tag }
        save(tags)
        return tags
    }

    func reorderTags(_ tags: [String]) {
        save(tags)
    }
}
