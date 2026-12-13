import Testing
import Foundation
@testable import RobinMail

struct DuplicateDetectorTests {

    private func makeContact(
        email: String,
        firstName: String = "",
        lastName: String = "",
        company: String = ""
    ) -> Contact {
        Contact(
            id: UUID(),
            email: email,
            firstName: firstName,
            lastName: lastName,
            company: company,
            domain: email.components(separatedBy: "@").last ?? "",
            title: "",
            sourceFiles: Set(["test.eml"]),
            firstSeenDate: Date(),
            lastSeenDate: Date(),
            confidenceName: .medium,
            confidenceCompany: .medium,
            tags: [],
            notes: "",
            evidence: [],
            linkedInURL: "",
            userEdited: false
        )
    }

    @Test("No duplicates in unique contacts")
    func noDuplicates() {
        let contacts = [
            makeContact(email: "alice@acme.com", firstName: "Alice", lastName: "Smith"),
            makeContact(email: "bob@other.com", firstName: "Bob", lastName: "Jones"),
        ]
        let groups = DuplicateDetector.detect(contacts: contacts, dismissedPairs: [])
        #expect(groups.isEmpty)
    }

    @Test("Same local part with similar last name detected")
    func sameLocalPartSimilarName() {
        let contacts = [
            makeContact(email: "jsmith@acme.com", firstName: "John", lastName: "Smith"),
            makeContact(email: "jsmith@other.com", firstName: "John", lastName: "Smith"),
        ]
        let groups = DuplicateDetector.detect(contacts: contacts, dismissedPairs: [])
        #expect(groups.count == 1)
        #expect(groups.first?.contacts.count == 2)
    }

    @Test("Exact full name match detected as duplicate")
    func exactFullNameMatch() {
        let contacts = [
            makeContact(email: "alice@acme.com", firstName: "Alice", lastName: "Johnson"),
            makeContact(email: "a.johnson@other.com", firstName: "Alice", lastName: "Johnson"),
        ]
        let groups = DuplicateDetector.detect(contacts: contacts, dismissedPairs: [])
        #expect(groups.count == 1)
    }

    @Test("Dismissed pairs are excluded")
    func dismissedPairsExcluded() {
        let c1 = makeContact(email: "alice@acme.com", firstName: "Alice", lastName: "Smith")
        let c2 = makeContact(email: "alice@other.com", firstName: "Alice", lastName: "Smith")
        // Pair key uses sorted emails joined by "|"
        let dismissed: Set<String> = ["alice@acme.com|alice@other.com"]
        let groups = DuplicateDetector.detect(contacts: [c1, c2], dismissedPairs: dismissed)
        #expect(groups.isEmpty)
    }

    @Test("Empty input returns no groups")
    func emptyInput() {
        let groups = DuplicateDetector.detect(contacts: [], dismissedPairs: [])
        #expect(groups.isEmpty)
    }

    @Test("Single contact returns no groups")
    func singleContact() {
        let contacts = [makeContact(email: "alice@acme.com", firstName: "Alice")]
        let groups = DuplicateDetector.detect(contacts: contacts, dismissedPairs: [])
        #expect(groups.isEmpty)
    }

    @Test("Same domain with similar names detected")
    func sameDomainSimilarNames() {
        let contacts = [
            makeContact(email: "john.smith@acme.com", firstName: "John", lastName: "Smith"),
            makeContact(email: "j.smith@acme.com", firstName: "J.", lastName: "Smith"),
        ]
        let groups = DuplicateDetector.detect(contacts: contacts, dismissedPairs: [])
        #expect(groups.count == 1)
    }

    @Test("Progress callback is invoked")
    func progressCallback() {
        let contacts = [
            makeContact(email: "a@acme.com", firstName: "Alice", lastName: "Smith"),
            makeContact(email: "b@other.com", firstName: "Bob", lastName: "Jones"),
        ]
        let counter = Counter()
        _ = DuplicateDetector.detect(contacts: contacts, dismissedPairs: []) { _ in
            counter.increment()
        }
        #expect(counter.value > 0)
    }
}

/// Thread-safe counter for @Sendable closures in tests.
private final class Counter: @unchecked Sendable {
    private var _value = 0
    private let lock = NSLock()
    var value: Int { lock.withLock { _value } }
    func increment() { lock.withLock { _value += 1 } }
}
