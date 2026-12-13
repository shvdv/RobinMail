import Testing
import Foundation
@testable import RobinMail

/// Tests for the streaming mbox reader, parallel batch processing, Excel-friendly
/// CSV export, and hidden-contact persistence.
struct ImprovementTests {
    /// Each test writes only inside its own temporary folder.
    private let tempDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("RobinMailTests-\(UUID().uuidString)", isDirectory: true)

    private func makeTempDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        return tempDirectory
    }

    private func removeTempDirectory() {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    private static let sampleMbox = """
    From alice@example.com Mon Jan  1 10:00:00 2024
    From: Alice Smith <alice@example.com>
    To: Bob Jones <bob@acme.com>
    Subject: One

    Hi,
    From my perspective this is fine.

    From bob@acme.com Tue Jan  2 11:00:00 2024
    From: Bob Jones <bob@acme.com>
    To: Carol Lee <carol@test.org>
    Subject: Two

    Hello

    From carol@test.org Wed Jan  3 12:00:00 2024
    From: Carol Lee <carol@test.org>
    To: Alice Smith <alice@example.com>
    Subject: Three

    Bye
    """

    // MARK: - Streaming mbox reader

    @Test("Streaming reader finds the same messages as the in-memory splitter", arguments: [7, 64, 1 << 20])
    func streamingMatchesSplitter(chunkSize: Int) throws {
        let dir = try makeTempDirectory()
        defer { removeTempDirectory() }
        let url = dir.appendingPathComponent("sample.mbox")
        try Self.sampleMbox.write(to: url, atomically: true, encoding: .utf8)

        let reader = try MboxStreamReader(url: url, chunkSize: chunkSize)
        var streamed: [String] = []
        while let message = try reader.nextMessage() {
            streamed.append(message)
        }

        let expected = MboxParser().splitIntoRawMessages(Self.sampleMbox)
        #expect(streamed.count == 3)
        #expect(streamed == expected)
        #expect(streamed[0].contains("From my perspective"))
        #expect(reader.bytesRead == reader.totalBytes)
    }

    @Test("Streaming reader handles CRLF line endings and Latin-1 messages")
    func streamingCRLFAndLatin1() throws {
        let dir = try makeTempDirectory()
        defer { removeTempDirectory() }
        let url = dir.appendingPathComponent("mixed.mbox")

        var data = Data("From a@example.com Mon Jan  1 10:00:00 2024\r\nFrom: a@example.com\r\nSubject: UTF-8\r\n\r\nCaf\u{E9}\r\n\r\n".utf8)
        data.append(Data("From b@example.com Tue Jan  2 11:00:00 2024\r\nFrom: b@example.com\r\nSubject: Latin\r\n\r\n".utf8))
        data.append(contentsOf: [0x4A, 0xFC, 0x72, 0x67, 0x65, 0x6E]) // "Jürgen" in ISO Latin-1
        data.append(Data("\r\n".utf8))
        try data.write(to: url)

        let reader = try MboxStreamReader(url: url, chunkSize: 16)
        let messages = try reader.nextBatch(maxCount: 10)
        #expect(messages.count == 2)
        #expect(messages[0].contains("Caf\u{E9}"))
        #expect(messages[1].contains("J\u{FC}rgen"))
    }

    @Test("Parsing a whole mbox gives one parsed email per message")
    func parseAllStreams() throws {
        let dir = try makeTempDirectory()
        defer { removeTempDirectory() }
        let url = dir.appendingPathComponent("sample.mbox")
        try Self.sampleMbox.write(to: url, atomically: true, encoding: .utf8)

        let parsed = try MboxParser().parseAll(fileAt: url)
        #expect(parsed.map(\.subject) == ["One", "Two", "Three"])
        #expect(parsed[2].filePath.hasSuffix("#2"))
    }

    // MARK: - Parallel batch processing

    @Test("Parallel import gives the same contacts as a one-at-a-time import")
    func parallelMatchesSerial() async throws {
        let dir = try makeTempDirectory()
        defer { removeTempDirectory() }

        var files: [URL] = []
        for i in 0..<40 {
            let raw = """
            From: Person \(i) <person\(i)@company\(i % 7).com>
            To: Shared Contact <shared@example.org>
            Subject: Message \(i)
            Date: Mon, 1 Jan 2024 10:\(String(format: "%02d", i % 60)):00 +0000

            Hello \(i)
            """
            let url = dir.appendingPathComponent("mail_\(i).eml")
            try raw.write(to: url, atomically: true, encoding: .utf8)
            files.append(url)
        }
        let mboxURL = dir.appendingPathComponent("archive.mbox")
        try Self.sampleMbox.write(to: mboxURL, atomically: true, encoding: .utf8)
        files.append(mboxURL)

        let serial = BatchProcessor(parser: EMLParser(), extractor: RuleBasedExtractor(), maxConcurrency: 1)
        let parallel = BatchProcessor(parser: EMLParser(), extractor: RuleBasedExtractor(), maxConcurrency: 8)

        let a = try await serial.process(files: files, blacklist: Blacklist.defaults) { _, _, _ in }
        let b = try await parallel.process(files: files, blacklist: Blacklist.defaults) { _, _, _ in }

        #expect(a.errors.isEmpty)
        #expect(a.contacts.count == b.contacts.count)
        #expect(a.contacts.map(\.email).sorted() == b.contacts.map(\.email).sorted())
        #expect(b.contacts.contains { $0.email == "carol@test.org" })
        #expect(b.runLog.filesProcessed == 41)

        let shared = try #require(b.contacts.first { $0.email == "shared@example.org" })
        #expect(shared.sourceFiles.count == 40)
    }

    @Test("A missing mbox file is reported without stopping the import")
    func missingMboxIsReported() async throws {
        let dir = try makeTempDirectory()
        defer { removeTempDirectory() }
        let eml = dir.appendingPathComponent("one.eml")
        try "From: Dana <dana@example.com>\nSubject: Hi\n\nHello".write(to: eml, atomically: true, encoding: .utf8)
        let missing = dir.appendingPathComponent("gone.mbox")

        let processor = BatchProcessor(parser: EMLParser(), extractor: RuleBasedExtractor())
        let result = try await processor.process(files: [eml, missing], blacklist: Blacklist.defaults) { _, _, _ in }

        #expect(result.contacts.contains { $0.email == "dana@example.com" })
        #expect(result.errors.count == 1)
        #expect(result.errors.first?.hasPrefix("gone.mbox") == true)
    }

    // MARK: - CSV export

    private func makeContact(email: String, firstName: String = "Ana", company: String = "Café Noir", phones: [String] = []) -> Contact {
        var contact = Contact(
            id: UUID(),
            email: email,
            firstName: firstName,
            lastName: "Müller",
            company: company,
            domain: email.components(separatedBy: "@").last ?? "",
            title: "",
            sourceFiles: ["test.eml"],
            firstSeenDate: Date(),
            lastSeenDate: Date(),
            confidenceName: .high,
            confidenceCompany: .medium,
            tags: [],
            notes: "",
            evidence: [],
            linkedInURL: "",
            userEdited: false
        )
        contact.phoneNumbers = phones
        return contact
    }

    @Test("CSV starts with a UTF-8 byte order mark and uses CRLF line endings")
    func csvHasBOMAndCRLF() {
        let csv = CSVExporter.makeCSV(contacts: [makeContact(email: "ana@example.com")], preset: .standard)
        #expect(csv.hasPrefix("\u{FEFF}Email,"))
        #expect(csv.contains("\r\nana@example.com,Ana,Müller,Café Noir,"))
        #expect(csv.hasSuffix("\r\n"))
    }

    @Test("Standard CSV keeps phone numbers and values exactly as stored")
    func standardCSVKeepsValues() {
        let contact = makeContact(email: "ana@example.com", company: "=SUM(A1)", phones: ["+31612345678"])
        let csv = CSVExporter.makeCSV(contacts: [contact], preset: .standard)
        #expect(csv.contains(",+31612345678"))
        #expect(csv.contains(",=SUM(A1),"))
    }

    @Test("Excel CSV keeps the + on phone numbers and neutralises formulas")
    func excelCSVProtectsCells() {
        let contact = makeContact(email: "ana@example.com", firstName: "+Ana", company: "=SUM(A1)", phones: ["+31612345678", "0201234567"])
        let csv = CSVExporter.makeCSV(contacts: [contact], preset: .excel)
        #expect(csv.contains(#","=""+31612345678""","=""0201234567"""#))
        #expect(csv.contains(",'+Ana,"))
        #expect(csv.contains(",'=SUM(A1),"))
    }

    // MARK: - Hidden contacts

    @Test("Hidden contacts are saved and loaded with the rest of the data")
    func hiddenContactsRoundTrip() throws {
        _ = try makeTempDirectory()
        defer { removeTempDirectory() }
        let store = ContactStore(directory: tempDirectory)
        #expect(store.loadHiddenContacts().isEmpty)

        let contact = makeContact(email: "ana@example.com")
        store.saveHiddenContacts(["ana@example.com": contact])

        let reloaded = ContactStore(directory: tempDirectory).loadHiddenContacts()
        let restored = try #require(reloaded["ana@example.com"])
        #expect(restored.id == contact.id)
        #expect(restored.company == "Café Noir")
    }

    // MARK: - Tags

    @Test("Tag store returns saved tags without re-reading the file")
    func tagStoreCachesTags() throws {
        _ = try makeTempDirectory()
        defer { removeTempDirectory() }
        let store = TagStore(directory: tempDirectory)
        #expect(store.load() == TagStore.defaultTags)

        store.save(["VIP", "Press"])
        try FileManager.default.removeItem(at: tempDirectory.appendingPathComponent("tags.json"))
        #expect(store.load() == ["VIP", "Press"])
        #expect(TagStore(directory: tempDirectory).load() == TagStore.defaultTags)
    }
}
