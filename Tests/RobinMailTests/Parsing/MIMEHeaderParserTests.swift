import Testing
@testable import RobinMail

struct MIMEHeaderParserTests {
    @Test("Parse simple address without display name")
    func parseSimpleAddress() {
        let addresses = MIMEHeaderParser.parseAddressList("jane@acme.com")
        #expect(addresses.count == 1)
        #expect(addresses.first?.address == "jane@acme.com")
        #expect(addresses.first?.displayName == nil)
    }

    @Test("Parse address with quoted display name")
    func parseAddressWithDisplayName() {
        let addresses = MIMEHeaderParser.parseAddressList("\"Jane Doe\" <jane@acme.com>")
        #expect(addresses.count == 1)
        #expect(addresses.first?.address == "jane@acme.com")
        #expect(addresses.first?.displayName == "Jane Doe")
    }

    @Test("Parse address with unquoted display name")
    func parseUnquotedDisplayName() {
        let addresses = MIMEHeaderParser.parseAddressList("Jane Doe <jane@acme.com>")
        #expect(addresses.count == 1)
        #expect(addresses.first?.address == "jane@acme.com")
        #expect(addresses.first?.displayName == "Jane Doe")
    }

    @Test("Parse multiple addresses")
    func parseMultipleAddresses() {
        let addresses = MIMEHeaderParser.parseAddressList(
            "\"Jane Doe\" <jane@acme.com>, Bob <bob@foo.com>, carol@bar.org"
        )
        #expect(addresses.count == 3)
        #expect(addresses[0].address == "jane@acme.com")
        #expect(addresses[1].address == "bob@foo.com")
        #expect(addresses[2].address == "carol@bar.org")
    }

    @Test("Parse comma in quoted display name")
    func parseCommaInQuotedName() {
        let addresses = MIMEHeaderParser.parseAddressList("\"Doe, Jane\" <jane@acme.com>")
        #expect(addresses.count == 1)
        #expect(addresses.first?.displayName == "Doe, Jane")
        #expect(addresses.first?.address == "jane@acme.com")
    }

    @Test("Email validation", arguments: [
        ("jane@acme.com", true),
        ("user.name+tag@example.co.uk", true),
        ("not-an-email", false),
        ("@domain.com", false),
        ("", false),
    ])
    func isValidEmail(email: String, expected: Bool) {
        #expect(MIMEHeaderParser.isValidEmail(email) == expected)
    }

    @Test("Parse RFC 2822 date")
    func parseDate() {
        let date = MIMEHeaderParser.parseDate("Thu, 27 Feb 2025 10:30:00 +0100")
        #expect(date != nil)
    }
}
