import Testing
import Foundation
@testable import RobinMail

struct HeaderExtractorTests {

    private func makeParsedEmail(
        from: [(String, String?)] = [],
        to: [(String, String?)] = [],
        cc: [(String, String?)] = [],
        subject: String = "Test",
        body: String? = nil
    ) -> ParsedEmail {
        ParsedEmail(
            filePath: "test.eml",
            from: from.map { EmailAddress(displayName: $0.1, address: $0.0) },
            to: to.map { EmailAddress(displayName: $0.1, address: $0.0) },
            cc: cc.map { EmailAddress(displayName: $0.1, address: $0.0) },
            subject: subject,
            date: Date(),
            bodyPlainText: body,
            rawHeaders: [:]
        )
    }

    @Test("Extract from From header")
    func extractFromHeader() {
        let email = makeParsedEmail(from: [("jane@acme.com", "Jane Doe")])
        let contacts = HeaderExtractor.extract(from: email)

        #expect(contacts.count == 1)
        #expect(contacts.first?.email == "jane@acme.com")
        #expect(contacts.first?.firstName == "Jane")
        #expect(contacts.first?.lastName == "Doe")
    }

    @Test("Extract from To header")
    func extractFromToHeader() {
        let email = makeParsedEmail(
            from: [("sender@acme.com", "Sender")],
            to: [("bob@example.com", "Bob Smith")]
        )
        let contacts = HeaderExtractor.extract(from: email)

        #expect(contacts.count == 2)
        let bob = contacts.first { $0.email == "bob@example.com" }
        #expect(bob != nil)
        #expect(bob?.firstName == "Bob")
    }

    @Test("Extract from CC header")
    func extractFromCCHeader() {
        let email = makeParsedEmail(
            from: [("sender@acme.com", "Sender")],
            cc: [("carol@test.org", "Carol Lee")]
        )
        let contacts = HeaderExtractor.extract(from: email)
        let carol = contacts.first { $0.email == "carol@test.org" }
        #expect(carol != nil)
        #expect(carol?.firstName == "Carol")
    }

    @Test("Multiple headers combined")
    func multipleHeaders() {
        let email = makeParsedEmail(
            from: [("alice@acme.com", "Alice")],
            to: [("bob@acme.com", "Bob")],
            cc: [("carol@acme.com", "Carol")]
        )
        let contacts = HeaderExtractor.extract(from: email)
        #expect(contacts.count == 3)
    }

    @Test("No display name infers from email")
    func noDisplayNameInfersFromEmail() {
        let email = makeParsedEmail(from: [("jane.doe@acme.com", nil)])
        let contacts = HeaderExtractor.extract(from: email)

        #expect(contacts.count == 1)
        #expect(contacts.first?.firstName == "Jane")
        #expect(contacts.first?.lastName == "Doe")
    }

    @Test("Empty headers return no contacts")
    func emptyHeaders() {
        let email = makeParsedEmail()
        let contacts = HeaderExtractor.extract(from: email)
        #expect(contacts.isEmpty)
    }

    @Test("Evidence source is fromHeader for From, toHeader for To")
    func evidenceSourceTypes() {
        let email = makeParsedEmail(
            from: [("sender@acme.com", "Sender")],
            to: [("recipient@acme.com", "Recipient")]
        )
        let contacts = HeaderExtractor.extract(from: email)

        let sender = contacts.first { $0.email == "sender@acme.com" }
        let recipient = contacts.first { $0.email == "recipient@acme.com" }
        #expect(sender?.evidence.first?.source == .fromHeader)
        #expect(recipient?.evidence.first?.source == .toHeader)
    }
}
