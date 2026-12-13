import Foundation

/// Persists contacts, the deleted-email set and hidden contacts to JSON files
/// in the app's support directory.
final class ContactStore {
    private let contactsFileURL: URL
    private let deletedEmailsFileURL: URL
    private let hiddenContactsFileURL: URL

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// The app's support folder. Tests pass their own temporary folder so they
    /// never touch the user's real data.
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("RobinMail", isDirectory: true)
    }

    init(directory: URL = defaultDirectory) {
        let appDir = directory
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.contactsFileURL = appDir.appendingPathComponent("contacts.json")
        self.deletedEmailsFileURL = appDir.appendingPathComponent("deleted_emails.json")
        self.hiddenContactsFileURL = appDir.appendingPathComponent("hidden_contacts.json")
    }

    // MARK: - Contacts

    func loadContacts() -> [Contact] {
        guard FileManager.default.fileExists(atPath: contactsFileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: contactsFileURL)
            return try Self.makeDecoder().decode([Contact].self, from: data)
        } catch {
            print("Failed to load contacts: \(error)")
            return []
        }
    }

    func saveContacts(_ contacts: [Contact]) {
        do {
            let data = try Self.makeEncoder().encode(contacts)
            try data.write(to: contactsFileURL, options: .atomic)
        } catch {
            print("Failed to save contacts: \(error)")
        }
    }

    // MARK: - Deleted Emails

    func loadDeletedEmails() -> Set<String> {
        guard FileManager.default.fileExists(atPath: deletedEmailsFileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: deletedEmailsFileURL)
            return try JSONDecoder().decode(Set<String>.self, from: data)
        } catch {
            print("Failed to load deleted emails: \(error)")
            return []
        }
    }

    func saveDeletedEmails(_ emails: Set<String>) {
        do {
            let data = try JSONEncoder().encode(emails)
            try data.write(to: deletedEmailsFileURL, options: .atomic)
        } catch {
            print("Failed to save deleted emails: \(error)")
        }
    }

    // MARK: - Hidden Contacts

    /// Contacts removed by hiding, keyed by lowercased email, so unhiding can bring
    /// them back after a restart without re-reading the original email files.
    func loadHiddenContacts() -> [String: Contact] {
        guard FileManager.default.fileExists(atPath: hiddenContactsFileURL.path) else { return [:] }
        do {
            let data = try Data(contentsOf: hiddenContactsFileURL)
            return try Self.makeDecoder().decode([String: Contact].self, from: data)
        } catch {
            print("Failed to load hidden contacts: \(error)")
            return [:]
        }
    }

    func saveHiddenContacts(_ contacts: [String: Contact]) {
        do {
            let data = try Self.makeEncoder().encode(contacts)
            try data.write(to: hiddenContactsFileURL, options: .atomic)
        } catch {
            print("Failed to save hidden contacts: \(error)")
        }
    }
}
