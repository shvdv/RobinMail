import Testing
import Foundation
@testable import RobinMail

struct ContactStoreTests {
    /// Each test gets its own folder so it never overwrites the user's real
    /// ~/Library/Application Support/RobinMail data, and tests can run in parallel.
    private let tempDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("RobinMailTests-\(UUID().uuidString)", isDirectory: true)

    private func makeContact(
        email: String = "alice@example.com",
        firstName: String = "Alice",
        lastName: String = "Smith",
        company: String = "Acme Inc.",
        tags: [String] = ["client"],
        linkedInURL: String = "https://linkedin.com/in/example-alice-smith",
        userEdited: Bool = false
    ) -> Contact {
        Contact(
            id: UUID(),
            email: email,
            firstName: firstName,
            lastName: lastName,
            company: company,
            domain: email.components(separatedBy: "@").last ?? "",
            title: "Engineer",
            sourceFiles: Set(["test.eml"]),
            firstSeenDate: Date(),
            lastSeenDate: Date(),
            confidenceName: .high,
            confidenceCompany: .medium,
            tags: tags,
            notes: "Test notes",
            evidence: [
                FieldEvidence(
                    fieldName: "name",
                    value: "\(firstName) \(lastName)",
                    source: .fromHeader,
                    rawText: "\(firstName) \(lastName) <\(email)>",
                    sourceFile: "test.eml"
                )
            ],
            linkedInURL: linkedInURL,
            userEdited: userEdited
        )
    }

    @Test("Save and load contacts round-trip")
    func saveAndLoadContacts() {
        let store = ContactStore(directory: tempDirectory)
        let contacts = [
            makeContact(email: "alice@example.com", firstName: "Alice", lastName: "Smith"),
            makeContact(email: "bob@acme.com", firstName: "Bob", lastName: "Jones", company: "Acme"),
            makeContact(email: "carol@test.org", firstName: "Carol", lastName: "Lee",
                        tags: ["vip", "partner"], linkedInURL: "", userEdited: true),
        ]

        store.saveContacts(contacts)
        let loaded = store.loadContacts()

        #expect(loaded.count == 3)
        let alice = loaded.first { $0.email == "alice@example.com" }
        #expect(alice?.firstName == "Alice")
        #expect(alice?.lastName == "Smith")
        #expect(alice?.company == "Acme Inc.")
        #expect(alice?.tags == ["client"])
        #expect(alice?.confidenceName == .high)

        let carol = loaded.first { $0.email == "carol@test.org" }
        #expect(carol?.userEdited == true)
        #expect(carol?.tags == ["vip", "partner"])
    }

    @Test("Save and load deleted emails")
    func saveAndLoadDeletedEmails() {
        let store = ContactStore(directory: tempDirectory)
        let deleted: Set<String> = ["spam@junk.com", "old@removed.org"]
        store.saveDeletedEmails(deleted)
        #expect(store.loadDeletedEmails() == deleted)
    }

    @Test("Empty save returns empty load")
    func emptyLoadReturnsEmpty() {
        let store = ContactStore(directory: tempDirectory)
        store.saveContacts([])
        #expect(store.loadContacts().isEmpty)
        store.saveDeletedEmails([])
        #expect(store.loadDeletedEmails().isEmpty)
    }

    @Test("Save overwrites previous data")
    func overwriteReplacesData() {
        let store = ContactStore(directory: tempDirectory)
        store.saveContacts([
            makeContact(email: "first@test.com", firstName: "First"),
            makeContact(email: "second@test.com", firstName: "Second"),
        ])
        #expect(store.loadContacts().count == 2)

        store.saveContacts([makeContact(email: "only@test.com", firstName: "Only")])
        let loaded = store.loadContacts()
        #expect(loaded.count == 1)
        #expect(loaded.first?.email == "only@test.com")
    }

    @Test("Run log save and load round-trip")
    func runLogSaveAndLoad() {
        let store = RunLogStore(directory: tempDirectory)
        let logs = [
            RunLogEntry(
                id: UUID(), runId: "test-run-001", dateTime: Date(),
                folderPath: "/tmp/emails", filesProcessed: 42,
                newContacts: 18, updatedContacts: 5,
                skippedBlacklisted: 3, excludedDomainsHits: 2
            ),
        ]
        store.save(logs)
        let loaded = store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.filesProcessed == 42)
        #expect(loaded.first?.newContacts == 18)
    }
}
