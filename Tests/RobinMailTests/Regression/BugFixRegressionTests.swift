import Testing
import Foundation
@testable import RobinMail

/// Regression tests for parsing and extraction bugs fixed in the bug-hunt pass.
struct BugFixRegressionTests {

    private let parser = EMLParser()

    private func parse(_ raw: String) throws -> ParsedEmail {
        try parser.parseRawEmail(raw, filePath: "test.eml")
    }

    // MARK: - Body decoding

    @Test func testQuotedPrintableDecodesMultiByteUTF8() throws {
        let raw = """
        From: a@acme.com
        To: b@acme.com
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: quoted-printable

        Groeten,
        J=C3=B6rg M=C3=BCller
        """
        let email = try parse(raw)
        #expect(email.bodyPlainText == "Groeten,\nJörg Müller")
    }

    @Test func testQuotedPrintableSoftLineBreak() {
        let bytes = EMLParser.decodeQuotedPrintable("Hello=\nWorld")
        #expect(String(bytes: bytes, encoding: .utf8) == "HelloWorld")
    }

    @Test func testBase64BodyUsesDeclaredCharset() throws {
        let latin1 = "Jörg".data(using: .isoLatin1)!.base64EncodedString()
        let raw = """
        From: a@acme.com
        Content-Type: text/plain; charset="iso-8859-1"
        Content-Transfer-Encoding: base64

        \(latin1)
        """
        #expect(try parse(raw).bodyPlainText == "Jörg")
    }

    @Test func testMultipartSkipsPreambleAndFindsNestedPlainText() throws {
        let raw = """
        From: a@acme.com
        Content-Type: multipart/mixed; boundary="Outer_ABC"

        This is a multi-part message in MIME format.

        --Outer_ABC
        Content-Type: multipart/alternative; boundary="Inner_XYZ"

        --Inner_XYZ
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: quoted-printable

        Hello from J=C3=B6rg
        --Inner_XYZ
        Content-Type: text/html; charset=utf-8

        <p>Hello from J&ouml;rg</p>
        --Inner_XYZ--

        --Outer_ABC
        Content-Type: application/pdf; name="a.pdf"
        Content-Disposition: attachment; filename="a.pdf"
        Content-Transfer-Encoding: base64

        JVBERi0xLjQK
        --Outer_ABC--
        """
        #expect(try parse(raw).bodyPlainText == "Hello from Jörg")
    }

    @Test func testHTMLOnlyBodyKeepsLinesAndDropsStyles() throws {
        let raw = """
        From: a@acme.com
        Content-Type: text/html; charset=utf-8

        <html><head><style>p { color: red; }</style></head>
        <body><p>Kind regards,</p><p>Jane Doe<br>Acme Corporation</p></body></html>
        """
        let body = try #require(try parse(raw).bodyPlainText)
        #expect(!body.contains("color"))
        #expect(body.contains("Kind regards,\n"))
        #expect(body.contains("Jane Doe\nAcme Corporation"))
    }

    // MARK: - Headers

    @Test func testAdjacentEncodedWordsAreJoinedWithoutSpace() {
        let decoded = MIMEHeaderParser.decodeRFC2047("=?UTF-8?Q?J=C3=B6ns?= =?UTF-8?Q?son?=")
        #expect(decoded == "Jönsson")
    }

    @Test func testEncodedDisplayNameWithCommaStaysOneAddress() {
        // "Müller, Jörg" encoded; the comma must not split the address list
        let encodedName = "=?UTF-8?B?\(Data("Müller, Jörg".utf8).base64EncodedString())?="
        let list = MIMEHeaderParser.parseAddressList("\(encodedName) <jorg@acme.de>, bob@acme.de")
        #expect(list.map(\.address) == ["jorg@acme.de", "bob@acme.de"])
        #expect(list.first?.displayName == "Müller, Jörg")
    }

    @Test func testDateWithTrailingCommentParses() {
        #expect(MIMEHeaderParser.parseDate("Mon, 1 Jan 2024 10:00:00 +0100 (CET)") != nil)
    }

    // MARK: - Mbox

    @Test func testMboxDoesNotSplitOnBodyLineStartingWithFrom() {
        let mbox = """
        From alice@acme.com Mon Jan  1 10:00:00 2024
        From: alice@acme.com
        Subject: One

        Hi,
        From my perspective this is fine.

        From bob@acme.com Tue Jan  2 11:00:00 2024
        From: bob@acme.com
        Subject: Two

        Hello
        """
        let messages = MboxParser().splitIntoRawMessages(mbox)
        #expect(messages.count == 2)
        #expect(messages[0].contains("From my perspective"))
    }

    @Test func testAppleMailExportMboxFileIsDiscovered() {
        let url = URL(fileURLWithPath: "/tmp/Inbox.mbox/mbox")
        #expect(FileDiscovery.isEmailFile(url))
        #expect(FileDiscovery.isMboxFile(url))
        #expect(!FileDiscovery.isEmailFile(URL(fileURLWithPath: "/tmp/notes/mbox")))
    }

    // MARK: - Extraction

    private func extract(_ raw: String) throws -> [String: ExtractedContact] {
        let contacts = RuleBasedExtractor().extract(from: try parse(raw))
        return Dictionary(contacts.map { ($0.email, $0) }, uniquingKeysWith: { a, _ in a })
    }

    @Test func testQuotedSignatureIsNotAttributedToSenderOrRecipients() throws {
        let raw = """
        From: Alice Smith <alice@acme.com>
        To: Bob <bob@gmail.com>
        Subject: Re: Plans

        Hi Bob,

        Sounds good.

        Best regards,
        Alice Smith
        Acme Corporation

        From: Carol Jones <carol@other.com>
        Sent: Monday, January 1, 2024 10:00
        To: Alice Smith <alice@acme.com>
        Subject: Plans

        Hi Alice,

        Kind regards,
        Carol Jones
        Other Group Ltd
        """
        let contacts = try extract(raw)
        #expect(contacts["alice@acme.com"]?.company == "Acme Corporation")
        #expect(contacts["bob@gmail.com"]?.company == nil)
    }

    @Test func testRecipientDoesNotInheritSendersTitleOrCompany() throws {
        let raw = """
        From: Alice Smith <alice@acme.com>
        To: Bob Jansen <bob@gmail.com>
        Subject: Hello

        Hi Bob,

        Best regards,
        Alice Smith
        Sales Director
        Acme Corporation
        """
        let contacts = try extract(raw)
        #expect(contacts["alice@acme.com"]?.title == "Sales Director")
        #expect(contacts["bob@gmail.com"]?.title == nil)
        #expect(contacts["bob@gmail.com"]?.company == nil)
    }

    @Test func testCompanyInferenceIgnoresSubdomains() {
        #expect(DomainCompanyInferrer.inferCompany(from: "acme.com") == "Acme")
        #expect(DomainCompanyInferrer.inferCompany(from: "mail.acme.com") == "Acme")
        #expect(DomainCompanyInferrer.inferCompany(from: "my-company.co.uk") == "My Company")
        #expect(DomainCompanyInferrer.inferCompany(from: "eu.acme.co.uk") == "Acme")
    }

    @Test func testDomainEnrichmentKeepsPhoneAndLinkedIn() {
        let contact = ExtractedContact(
            email: "jane@acme.com",
            domain: "acme.com",
            sourceFile: "x",
            linkedInURL: "https://linkedin.com/in/example-jane-doe",
            phoneNumbers: ["+31612345678"],
            emailSubject: "Hi"
        )
        let enriched = DomainCompanyInferrer.enrich(contact)
        #expect(enriched.company == "Acme")
        #expect(enriched.phoneNumbers == ["+31612345678"])
        #expect(enriched.linkedInURL == "https://linkedin.com/in/example-jane-doe")
        #expect(enriched.emailSubject == "Hi")
    }

    // MARK: - Names

    @Test func testCapitalizedNameKeepsParticlesAndMixedCase() {
        #expect("jansen van der berg".capitalizedName == "Jansen van der Berg")
        #expect("van dam".capitalizedName == "van Dam")
        #expect("o'brien".capitalizedName == "O'Brien")
        #expect("McDonald".capitalizedName == "McDonald")
        #expect("JOHN".capitalizedName == "John")
        #expect("anne-marie".capitalizedName == "Anne-Marie")
        #expect("R.C.".capitalizedName == "R.C.")
    }

    // MARK: - Merging

    @Test func testMergeDoesNotDuplicateEvidence() {
        let evidence = FieldEvidence(
            fieldName: "name", value: "Jane Doe", source: .fromHeader,
            rawText: "Jane Doe", sourceFile: "a.eml"
        )
        var contact = makeContact(evidence: [evidence], tags: ["Customer"])
        let again = makeContact(evidence: [evidence], tags: ["Partner", "Customer"])
        contact.merge(with: again)
        contact.merge(with: again)
        #expect(contact.evidence.count == 1)
        #expect(contact.tags == ["Customer", "Partner"])
    }

    private func makeContact(evidence: [FieldEvidence], tags: [String]) -> Contact {
        Contact(
            id: UUID(), email: "jane@acme.com", firstName: "Jane", lastName: "Doe",
            company: "Acme", domain: "acme.com", title: "",
            sourceFiles: ["a.eml"], firstSeenDate: Date(), lastSeenDate: Date(),
            confidenceName: .medium, confidenceCompany: .low,
            tags: tags, notes: "", evidence: evidence, linkedInURL: ""
        )
    }
}
