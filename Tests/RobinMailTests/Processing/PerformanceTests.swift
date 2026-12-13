import Testing
import Foundation
@testable import RobinMail

// MARK: - Performance / Stress Tests

/// Measures throughput and timing of each pipeline stage at various scales.
/// Run with: swift test --filter PerformanceTests
struct PerformanceTests {

    // MARK: - Test Email Generator

    /// Generates realistic test email strings with varied senders, recipients, and signatures.
    private static func generateEmails(count: Int) -> [String] {
        let companies = ["acme.com", "techcorp.nl", "startup.io", "bigbank.co.uk", "design.studio",
                         "health.org", "edu.university.nl", "legal-partners.com", "media.group", "retail.shop"]
        let firstNames = ["Alice", "Bob", "Carol", "David", "Eve", "Frank", "Grace", "Hank", "Iris", "Jack",
                          "Karen", "Leo", "Maria", "Nick", "Olivia", "Peter", "Quinn", "Rachel", "Steve", "Tina"]
        let lastNames = ["Smith", "Johnson", "Williams", "Brown", "Jones", "Garcia", "Miller", "Davis",
                         "Rodriguez", "Martinez", "Anderson", "Taylor", "Thomas", "Moore", "Jackson",
                         "Martin", "Lee", "Thompson", "White", "Harris"]
        let titles = ["CEO", "CTO", "Product Manager", "Senior Developer", "Sales Director",
                      "Marketing Lead", "HR Manager", "Legal Counsel", "VP Engineering", "Designer"]

        return (0..<count).map { i in
            let firstName = firstNames[i % firstNames.count]
            let lastName = lastNames[i % lastNames.count]
            let domain = companies[i % companies.count]
            let toFirst = firstNames[(i + 7) % firstNames.count]
            let toLast = lastNames[(i + 3) % lastNames.count]
            let toDomain = companies[(i + 5) % companies.count]
            let title = titles[i % titles.count]
            let phone = "+31 6 \(1000 + i) \(2000 + i)"

            return """
            From: "\(firstName) \(lastName)" <\(firstName.lowercased()).\(lastName.lowercased())@\(domain)>
            To: "\(toFirst) \(toLast)" <\(toFirst.lowercased())@\(toDomain)>
            CC: info@\(domain)
            Subject: Project update #\(i)
            Date: Thu, 27 Feb 2025 \(10 + (i % 12)):30:00 +0100
            Content-Type: text/plain; charset="utf-8"
            Message-ID: <msg-\(i)@\(domain)>

            Hi \(toFirst),

            Here is the latest update on the project. Please review and let me know your thoughts.

            Best regards,
            \(firstName) \(lastName)
            \(title)
            \(domain.split(separator: ".").first.map { String($0).capitalized } ?? domain)
            Tel: \(phone)
            \(firstName.lowercased()).\(lastName.lowercased())@\(domain)
            https://linkedin.com/in/\(firstName.lowercased())-\(lastName.lowercased())-\(i)
            """
        }
    }

    // MARK: - Timing Helper

    private static func measure(_ label: String, block: () throws -> Void) rethrows -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        try block()
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        return elapsed
    }

    private static func measureAsync(_ label: String, block: () async throws -> Void) async rethrows -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        try await block()
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        return elapsed
    }

    // MARK: - Parse Throughput

    @Test("Parse throughput: 1,000 emails")
    func parseThroughput1K() throws {
        let emails = Self.generateEmails(count: 1_000)
        let parser = EMLParser()

        let elapsed = try Self.measure("Parse 1K") {
            for (i, raw) in emails.enumerated() {
                _ = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
            }
        }

        let rate = Double(emails.count) / elapsed
        print("⏱ Parse 1,000 emails: \(String(format: "%.2f", elapsed))s (\(String(format: "%.0f", rate)) emails/sec)")
    }

    @Test("Parse throughput: 10,000 emails")
    func parseThroughput10K() throws {
        let emails = Self.generateEmails(count: 10_000)
        let parser = EMLParser()

        let elapsed = try Self.measure("Parse 10K") {
            for (i, raw) in emails.enumerated() {
                _ = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
            }
        }

        let rate = Double(emails.count) / elapsed
        print("⏱ Parse 10,000 emails: \(String(format: "%.2f", elapsed))s (\(String(format: "%.0f", rate)) emails/sec)")
    }

    // MARK: - Extraction Throughput

    @Test("Extract throughput: 1,000 emails")
    func extractThroughput1K() throws {
        let emails = Self.generateEmails(count: 1_000)
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()
        var totalContacts = 0

        let elapsed = try Self.measure("Extract 1K") {
            for (i, raw) in emails.enumerated() {
                let parsed = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
                let contacts = extractor.extract(from: parsed)
                totalContacts += contacts.count
            }
        }

        let rate = Double(emails.count) / elapsed
        print("⏱ Parse + Extract 1,000 emails: \(String(format: "%.2f", elapsed))s (\(String(format: "%.0f", rate)) emails/sec, \(totalContacts) contacts extracted)")
    }

    // MARK: - Merge Scaling

    @Test("Merge scaling: 1,000 and 10,000 contacts")
    func mergeScaling() throws {
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()

        // Generate and extract 1K contacts
        let emails1K = Self.generateEmails(count: 1_000)
        var extracted1K: [ExtractedContact] = []
        for (i, raw) in emails1K.enumerated() {
            let parsed = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
            extracted1K.append(contentsOf: extractor.extract(from: parsed))
        }

        let elapsed1K = Self.measure("Merge 1K") {
            _ = ContactMerger.merge(extracted1K)
        }
        print("⏱ Merge \(extracted1K.count) extracted contacts: \(String(format: "%.3f", elapsed1K))s")

        // Generate and extract 10K contacts
        let emails10K = Self.generateEmails(count: 10_000)
        var extracted10K: [ExtractedContact] = []
        for (i, raw) in emails10K.enumerated() {
            let parsed = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
            extracted10K.append(contentsOf: extractor.extract(from: parsed))
        }

        let elapsed10K = Self.measure("Merge 10K") {
            _ = ContactMerger.merge(extracted10K)
        }
        print("⏱ Merge \(extracted10K.count) extracted contacts: \(String(format: "%.3f", elapsed10K))s")
    }

    // MARK: - Duplicate Detection Scaling

    @Test("Duplicate detection scaling: 500, 1K, 2K contacts")
    func duplicateDetectionScaling() throws {
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()

        // Build a pool of merged contacts at various sizes
        let emails = Self.generateEmails(count: 5_000)
        var allExtracted: [ExtractedContact] = []
        for (i, raw) in emails.enumerated() {
            let parsed = try parser.parseRawEmail(raw, filePath: "test-\(i).eml")
            allExtracted.append(contentsOf: extractor.extract(from: parsed))
        }
        let (allMerged, _) = ContactMerger.merge(allExtracted)

        for size in [500, 1_000, 2_000] {
            let subset = Array(allMerged.prefix(min(size, allMerged.count)))
            let elapsed = Self.measure("Dedup \(size)") {
                _ = DuplicateDetector.detect(contacts: subset, dismissedPairs: [])
            }
            print("⏱ Duplicate detection on \(subset.count) contacts: \(String(format: "%.3f", elapsed))s")
        }
    }

    // MARK: - Full Pipeline (End-to-End)

    @Test("Full pipeline: 1,000 emails with per-stage timing")
    func fullPipeline1K() throws {
        let emails = Self.generateEmails(count: 1_000)
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()

        let totalStart = CFAbsoluteTimeGetCurrent()

        // Stage 1: Parse
        var parsed: [ParsedEmail] = []
        let parseTime = try Self.measure("Parse") {
            for (i, raw) in emails.enumerated() {
                parsed.append(try parser.parseRawEmail(raw, filePath: "test-\(i).eml"))
            }
        }

        // Stage 2: Extract
        var extracted: [ExtractedContact] = []
        let extractTime = Self.measure("Extract") {
            for email in parsed {
                extracted.append(contentsOf: extractor.extract(from: email))
            }
        }

        // Stage 3: Merge
        var merged: [Contact] = []
        let mergeTime = Self.measure("Merge") {
            let result = ContactMerger.merge(extracted)
            merged = result.contacts
        }

        // Stage 4: Duplicate detection
        let dedupTime = Self.measure("Dedup") {
            _ = DuplicateDetector.detect(contacts: merged, dismissedPairs: [])
        }

        let totalElapsed = CFAbsoluteTimeGetCurrent() - totalStart

        print("""

        ═══════════════════════════════════════════════
        FULL PIPELINE: 1,000 emails → \(merged.count) contacts
        ═══════════════════════════════════════════════
        Parse:              \(String(format: "%6.3f", parseTime))s
        Extract:            \(String(format: "%6.3f", extractTime))s
        Merge:              \(String(format: "%6.3f", mergeTime))s
        Duplicate detect:   \(String(format: "%6.3f", dedupTime))s
        ───────────────────────────────────────────────
        TOTAL:              \(String(format: "%6.3f", totalElapsed))s
        Throughput:          \(String(format: "%.0f", Double(emails.count) / totalElapsed)) emails/sec
        ═══════════════════════════════════════════════

        """)
    }

    // MARK: - Full Pipeline 5K

    @Test("Full pipeline: 5,000 emails with per-stage timing")
    func fullPipeline5K() throws {
        let emails = Self.generateEmails(count: 5_000)
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()

        let totalStart = CFAbsoluteTimeGetCurrent()

        var parsed: [ParsedEmail] = []
        let parseTime = try Self.measure("Parse") {
            for (i, raw) in emails.enumerated() {
                parsed.append(try parser.parseRawEmail(raw, filePath: "test-\(i).eml"))
            }
        }

        var extracted: [ExtractedContact] = []
        let extractTime = Self.measure("Extract") {
            for email in parsed {
                extracted.append(contentsOf: extractor.extract(from: email))
            }
        }

        var merged: [Contact] = []
        let mergeTime = Self.measure("Merge") {
            let result = ContactMerger.merge(extracted)
            merged = result.contacts
        }

        let dedupTime = Self.measure("Dedup") {
            _ = DuplicateDetector.detect(contacts: merged, dismissedPairs: [])
        }

        let totalElapsed = CFAbsoluteTimeGetCurrent() - totalStart

        print("""

        ═══════════════════════════════════════════════
        FULL PIPELINE: 5,000 emails → \(merged.count) contacts
        ═══════════════════════════════════════════════
        Parse:              \(String(format: "%6.3f", parseTime))s
        Extract:            \(String(format: "%6.3f", extractTime))s
        Merge:              \(String(format: "%6.3f", mergeTime))s
        Duplicate detect:   \(String(format: "%6.3f", dedupTime))s
        ───────────────────────────────────────────────
        TOTAL:              \(String(format: "%6.3f", totalElapsed))s
        Throughput:          \(String(format: "%.0f", Double(emails.count) / totalElapsed)) emails/sec
        ═══════════════════════════════════════════════

        """)
    }

    // MARK: - Full Pipeline 10K

    @Test("Full pipeline: 10,000 emails with per-stage timing")
    func fullPipeline10K() throws {
        let emails = Self.generateEmails(count: 10_000)
        let parser = EMLParser()
        let extractor = RuleBasedExtractor()

        let totalStart = CFAbsoluteTimeGetCurrent()

        var parsed: [ParsedEmail] = []
        let parseTime = try Self.measure("Parse") {
            for (i, raw) in emails.enumerated() {
                parsed.append(try parser.parseRawEmail(raw, filePath: "test-\(i).eml"))
            }
        }

        var extracted: [ExtractedContact] = []
        let extractTime = Self.measure("Extract") {
            for email in parsed {
                extracted.append(contentsOf: extractor.extract(from: email))
            }
        }

        var merged: [Contact] = []
        let mergeTime = Self.measure("Merge") {
            let result = ContactMerger.merge(extracted)
            merged = result.contacts
        }

        let dedupTime = Self.measure("Dedup") {
            _ = DuplicateDetector.detect(contacts: merged, dismissedPairs: [])
        }

        let totalElapsed = CFAbsoluteTimeGetCurrent() - totalStart

        print("""

        ═══════════════════════════════════════════════
        FULL PIPELINE: 10,000 emails → \(merged.count) contacts
        ═══════════════════════════════════════════════
        Parse:              \(String(format: "%6.3f", parseTime))s
        Extract:            \(String(format: "%6.3f", extractTime))s
        Merge:              \(String(format: "%6.3f", mergeTime))s
        Duplicate detect:   \(String(format: "%6.3f", dedupTime))s
        ───────────────────────────────────────────────
        TOTAL:              \(String(format: "%6.3f", totalElapsed))s
        Throughput:          \(String(format: "%.0f", Double(emails.count) / totalElapsed)) emails/sec
        ═══════════════════════════════════════════════

        """)
    }

    // MARK: - BatchProcessor End-to-End

    @Test("BatchProcessor end-to-end: 1,000 temp .eml files")
    func batchProcessorE2E() async throws {
        let emails = Self.generateEmails(count: 1_000)

        // Write temp files
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("robinmail-perf-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var fileURLs: [URL] = []
        for (i, raw) in emails.enumerated() {
            let url = tempDir.appendingPathComponent("email_\(i).eml")
            try raw.write(to: url, atomically: true, encoding: .utf8)
            fileURLs.append(url)
        }

        let processor = BatchProcessor(parser: EMLParser(), extractor: RuleBasedExtractor())

        let elapsed = try await Self.measureAsync("BatchProcessor") {
            let result = try await processor.process(
                files: fileURLs,
                blacklist: Blacklist.defaults
            ) { _, _, _ in }

            print("⏱ BatchProcessor: \(result.contacts.count) contacts, \(result.domains.count) domains, \(result.errors.count) errors")
        }

        let rate = Double(emails.count) / elapsed
        print("⏱ BatchProcessor 1,000 files: \(String(format: "%.2f", elapsed))s (\(String(format: "%.0f", rate)) files/sec)")
    }
}
