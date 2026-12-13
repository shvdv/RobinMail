import Foundation

/// Persists domain alias mappings (old domain → new domain).
/// When a company changes its name/domain, this allows converting
/// email addresses so contacts from the old domain are treated
/// as belonging to the new domain.
final class DomainAliasStore {
    private let fileURL: URL
    private(set) var aliases: [String: String] = [:]  // oldDomain → newDomain (lowercased)

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("domain_aliases.json")
        self.aliases = load()
    }

    func load() -> [String: String] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [:] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([String: String].self, from: data)
        } catch {
            return [:]
        }
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(aliases)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save domain aliases: \(error)")
        }
    }

    func addAlias(from oldDomain: String, to newDomain: String) {
        aliases[oldDomain.lowercased()] = newDomain.lowercased()
        save()
    }

    func removeAlias(oldDomain: String) {
        aliases.removeValue(forKey: oldDomain.lowercased())
        save()
    }

    /// Returns the new domain if the given domain has an alias, otherwise returns the domain unchanged.
    func resolvedDomain(for domain: String) -> String {
        aliases[domain.lowercased()] ?? domain
    }

    /// Replaces the domain part of an email address if it has an alias.
    /// E.g., "user@oldcompany.nl" → "user@newcompany.nl"
    func resolvedEmail(for email: String) -> String {
        let lowered = email.lowercased()
        guard let atIndex = lowered.firstIndex(of: "@") else { return email }
        let domain = String(lowered[lowered.index(after: atIndex)...])
        guard let newDomain = aliases[domain] else { return email }
        let localPart = String(email[email.startIndex..<email.firstIndex(of: "@")!])
        return "\(localPart)@\(newDomain)"
    }
}
