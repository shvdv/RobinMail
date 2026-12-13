import Foundation

/// A single company mapping entry: domain → company name + optional auto-tag.
struct CompanyMapping: Codable, Sendable {
    var company: String
    var tag: String?
}

/// Persists a domain → preferred company name (+ optional tag) mapping table.
/// Users can override inferred company names with preferred spellings,
/// and optionally auto-assign a tag to contacts from that domain.
final class CompanyMappingStore {
    private let fileURL: URL
    /// Legacy file that stored [String: String], used for migration.
    private let legacyFileURL: URL
    private(set) var mappings: [String: CompanyMapping] = [:]  // domain → CompanyMapping

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("company_mappings_v2.json")
        self.legacyFileURL = appDir.appendingPathComponent("company_mappings.json")
        self.mappings = load()
    }

    func company(forDomain domain: String) -> String? {
        mappings[domain.lowercased()]?.company
    }

    func tag(forDomain domain: String) -> String? {
        mappings[domain.lowercased()]?.tag
    }

    func mapping(forDomain domain: String) -> CompanyMapping? {
        mappings[domain.lowercased()]
    }

    func setCompany(_ company: String, forDomain domain: String, tag: String? = nil) {
        mappings[domain.lowercased()] = CompanyMapping(company: company, tag: tag)
        save()
    }

    func setTag(_ tag: String?, forDomain domain: String) {
        guard var existing = mappings[domain.lowercased()] else { return }
        existing.tag = tag
        mappings[domain.lowercased()] = existing
        save()
    }

    func removeMapping(forDomain domain: String) {
        mappings.removeValue(forKey: domain.lowercased())
        save()
    }

    private func load() -> [String: CompanyMapping] {
        // Try loading v2 format first
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                return try JSONDecoder().decode([String: CompanyMapping].self, from: data)
            } catch {
                // Fall through to legacy migration
            }
        }

        // Migrate from legacy [String: String] format
        if FileManager.default.fileExists(atPath: legacyFileURL.path) {
            do {
                let data = try Data(contentsOf: legacyFileURL)
                let legacy = try JSONDecoder().decode([String: String].self, from: data)
                let migrated = legacy.mapValues { CompanyMapping(company: $0, tag: nil) }
                // Save in new format
                self.mappings = migrated
                save()
                // Remove legacy file
                try? FileManager.default.removeItem(at: legacyFileURL)
                return migrated
            } catch {
                return [:]
            }
        }

        return [:]
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(mappings)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save company mappings: \(error)")
        }
    }
}
