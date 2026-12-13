import Testing
import Foundation
@testable import RobinMail

/// Finds a sample email in both builds: `swift test` keeps the Fixtures folder in
/// its own resource bundle, Xcode copies the files straight into the test bundle.
private func fixtureURL(_ name: String) -> URL? {
    #if SWIFT_PACKAGE
    Bundle.module.url(forResource: name, withExtension: "eml", subdirectory: "Fixtures")
    #else
    Bundle(for: BundleToken.self).url(forResource: name, withExtension: "eml")
    #endif
}

private final class BundleToken {}

struct EMLParserTests {
    let parser = EMLParser()

    @Test("Can parse EML/EMF extensions")
    func canParseEML() {
        #expect(parser.canParse(fileExtension: "eml"))
        #expect(parser.canParse(fileExtension: "EML"))
        #expect(parser.canParse(fileExtension: "emf"))
        #expect(!parser.canParse(fileExtension: "msg"))
    }

    @Test("Parse simple email with From/To/CC")
    func parseSimpleEmail() throws {
        let url = try #require(fixtureURL("sample_simple"))
        let email = try parser.parse(fileAt: url)

        #expect(email.from.count == 1)
        #expect(email.from.first?.address == "jane.doe@acme.com")
        #expect(email.from.first?.displayName == "Jane Doe")
        #expect(email.to.count == 1)
        #expect(email.to.first?.address == "bob@example.org")
        #expect(email.cc.count == 1)
        #expect(email.cc.first?.address == "maria@example.nl")
        #expect(email.subject == "Meeting next week")
        #expect(email.date != nil)
        #expect(email.bodyPlainText?.contains("Best regards") == true)
    }

    @Test("Parse Last, First display name format")
    func parseLastFirstFormat() throws {
        let url = try #require(fixtureURL("sample_lastfirst"))
        let email = try parser.parse(fileAt: url)

        #expect(email.from.first?.displayName == "van der Berg, Pieter")
        #expect(email.from.first?.address == "pieter@voorbeeldbank.nl")
    }

    @Test("Parse multipart email")
    func parseMultipart() throws {
        let url = try #require(fixtureURL("sample_multipart"))
        let email = try parser.parse(fileAt: url)

        #expect(email.from.first?.address == "john@example.org")
        #expect(email.bodyPlainText?.contains("sprint review") == true)
    }
}
