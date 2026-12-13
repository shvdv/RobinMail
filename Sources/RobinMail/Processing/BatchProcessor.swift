import Foundation

/// Orchestrates processing of email files from a folder.
/// Runs as an actor for thread safety, reports progress to the UI.
///
/// Files, and batches of messages inside an mbox, are parsed in parallel on all
/// CPU cores. Results are always combined in file and message order, so an import
/// gives the same contacts as a one-at-a-time run. Mbox files are read as a stream,
/// so a large mailbox never has to fit in memory in one piece.
actor BatchProcessor {
    private let emlParser: EMLParser
    private let extractor: ContactExtractorProtocol
    /// How many files or message batches are worked on at the same time.
    private let maxConcurrency: Int
    /// Messages per parallel work item when reading an mbox.
    private let mboxBatchSize = 200

    init(parser: EmailParser, extractor: ContactExtractorProtocol, maxConcurrency: Int? = nil) {
        self.emlParser = EMLParser()
        self.extractor = extractor
        self.maxConcurrency = max(1, maxConcurrency ?? ProcessInfo.processInfo.activeProcessorCount)
    }

    struct ProcessingResult: Sendable {
        let contacts: [Contact]
        let domains: [DomainRecord]
        let runLog: RunLogEntry
        let errors: [String]
    }

    /// What one file, or one batch of mbox messages, produced.
    private struct Outcome: Sendable {
        var extracted: [ExtractedContact] = []
        var blacklisted = 0
        var excludedDomains = 0
        var errors: [String] = []

        mutating func append(_ other: Outcome) {
            extracted.append(contentsOf: other.extracted)
            blacklisted += other.blacklisted
            excludedDomains += other.excludedDomains
            errors.append(contentsOf: other.errors)
        }
    }

    func process(
        folder: URL,
        blacklist: Blacklist,
        onProgress: @Sendable (Int, Int, String) -> Void
    ) async throws -> ProcessingResult {
        let files = FileDiscovery.findEmailFiles(in: folder)
        guard !files.isEmpty else {
            return ProcessingResult(
                contacts: [],
                domains: [],
                runLog: makeRunLog(folder: folder, filesProcessed: 0, newContacts: 0, blacklisted: 0, excludedDomains: 0),
                errors: ["No email files found in folder"]
            )
        }
        return try await processFiles(files, runFolder: folder, blacklist: blacklist, onProgress: onProgress)
    }

    /// Process an explicit list of file URLs (no folder discovery).
    func process(
        files: [URL],
        blacklist: Blacklist,
        onProgress: @Sendable (Int, Int, String) -> Void
    ) async throws -> ProcessingResult {
        let runFolder = files.first?.deletingLastPathComponent() ?? URL(fileURLWithPath: "/")
        guard !files.isEmpty else {
            return ProcessingResult(
                contacts: [],
                domains: [],
                runLog: makeRunLog(folder: runFolder, filesProcessed: 0, newContacts: 0, blacklisted: 0, excludedDomains: 0),
                errors: ["No email files provided"]
            )
        }
        return try await processFiles(files, runFolder: runFolder, blacklist: blacklist, onProgress: onProgress)
    }

    // MARK: - Pipeline

    private func processFiles(
        _ files: [URL],
        runFolder: URL,
        blacklist: Blacklist,
        onProgress: @Sendable (Int, Int, String) -> Void
    ) async throws -> ProcessingResult {
        let totalFiles = files.count
        var outcomes = [Outcome?](repeating: nil, count: totalFiles)

        // Phase 1: single-message files (.eml, .emlx, .emf), in parallel
        let messageFiles = files.enumerated().filter { !FileDiscovery.isMboxFile($0.element) }
        let parser = emlParser
        let extractor = extractor
        let concurrency = maxConcurrency
        var done = 0

        try await withThrowingTaskGroup(of: (Int, Outcome).self) { group in
            var next = 0
            func addNext() {
                guard next < messageFiles.count else { return }
                let (index, url) = messageFiles[next]
                next += 1
                group.addTask {
                    (index, Self.processMessageFile(url, parser: parser, extractor: extractor, blacklist: blacklist))
                }
            }

            for _ in 0..<min(concurrency, messageFiles.count) { addNext() }

            while let finished = try await group.next() {
                let (index, outcome) = finished
                try Task.checkCancellation()
                outcomes[index] = outcome
                done += 1
                onProgress(done, totalFiles, files[index].lastPathComponent)
                addNext()
            }
        }

        // Phase 2: mbox files, one at a time; each is split into message batches
        // that are processed in parallel
        for (index, url) in files.enumerated() where FileDiscovery.isMboxFile(url) {
            try Task.checkCancellation()
            do {
                outcomes[index] = try await processMbox(fileURL: url, blacklist: blacklist, onProgress: onProgress)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // One unreadable mbox must not abort the whole import
                outcomes[index] = Outcome(errors: ["\(url.lastPathComponent): \(error.localizedDescription)"])
            }
        }

        // Combine in file order
        var combined = Outcome()
        for outcome in outcomes {
            if let outcome { combined.append(outcome) }
        }

        onProgress(0, 0, "Merging \(combined.extracted.count) extracted contacts\u{2026}")
        await Task.yield()

        let (contacts, domains) = ContactMerger.merge(combined.extracted)

        return ProcessingResult(
            contacts: contacts,
            domains: domains,
            runLog: makeRunLog(
                folder: runFolder,
                filesProcessed: totalFiles,
                newContacts: contacts.count,
                blacklisted: combined.blacklisted,
                excludedDomains: combined.excludedDomains
            ),
            errors: combined.errors
        )
    }

    // MARK: - Mbox Processing

    /// Stream an mbox file and process its messages in parallel batches.
    /// At most `maxConcurrency` batches are held in memory at once.
    private func processMbox(
        fileURL: URL,
        blacklist: Blacklist,
        onProgress: @Sendable (Int, Int, String) -> Void
    ) async throws -> Outcome {
        let fileName = fileURL.lastPathComponent
        let filePath = fileURL.path
        let reader = try MboxStreamReader(url: fileURL)
        let parser = emlParser
        let extractor = extractor
        let batchSize = mboxBatchSize
        let concurrency = maxConcurrency

        onProgress(0, 100, "\(fileName) \u{2014} reading\u{2026}")

        var batchOutcomes: [Int: Outcome] = [:]
        var batchCount = 0
        var emailCount = 0

        try await withThrowingTaskGroup(of: (Int, Outcome).self) { group in
            var inFlight = 0
            while true {
                let batch = try reader.nextBatch(maxCount: batchSize)
                if batch.isEmpty { break }

                let batchIndex = batchCount
                let firstMessageIndex = emailCount
                batchCount += 1
                emailCount += batch.count

                group.addTask {
                    (batchIndex, Self.processMboxMessages(
                        batch, firstIndex: firstMessageIndex, filePath: filePath,
                        parser: parser, extractor: extractor, blacklist: blacklist
                    ))
                }
                inFlight += 1

                if inFlight >= concurrency, let finished = try await group.next() {
                    batchOutcomes[finished.0] = finished.1
                    inFlight -= 1
                }

                let percent = reader.totalBytes > 0
                    ? Int(min(100, reader.bytesRead * 100 / reader.totalBytes))
                    : 0
                onProgress(percent, 100, "\(fileName) \u{2014} email \(emailCount) (\(percent)%)")
            }

            while let finished = try await group.next() {
                batchOutcomes[finished.0] = finished.1
            }
        }

        var result = Outcome()
        for index in 0..<batchCount {
            if let outcome = batchOutcomes[index] { result.append(outcome) }
        }

        onProgress(100, 100, "\(fileName) \u{2014} \(emailCount) emails processed")
        return result
    }

    // MARK: - Workers (run off the actor, in parallel)

    private static func processMessageFile(
        _ url: URL,
        parser: EMLParser,
        extractor: ContactExtractorProtocol,
        blacklist: Blacklist
    ) -> Outcome {
        var outcome = Outcome()
        do {
            let parsed = try parser.parse(fileAt: url)
            collect(extractor.extract(from: parsed), blacklist: blacklist, into: &outcome)
        } catch {
            outcome.errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
        }
        return outcome
    }

    private static func processMboxMessages(
        _ messages: [String],
        firstIndex: Int,
        filePath: String,
        parser: EMLParser,
        extractor: ContactExtractorProtocol,
        blacklist: Blacklist
    ) -> Outcome {
        var outcome = Outcome()
        for (offset, raw) in messages.enumerated() {
            let sourceFile = "\(filePath)#\(firstIndex + offset)"
            // Skip unparseable messages silently
            guard let parsed = try? parser.parseRawEmail(raw, filePath: sourceFile) else { continue }
            collect(extractor.extract(from: parsed), blacklist: blacklist, into: &outcome)
        }
        return outcome
    }

    private static func collect(_ contacts: [ExtractedContact], blacklist: Blacklist, into outcome: inout Outcome) {
        for contact in contacts {
            if blacklist.isExcluded(email: contact.email, domain: contact.domain) {
                if blacklist.excludedDomains.contains(contact.domain.lowercased()) {
                    outcome.excludedDomains += 1
                }
                outcome.blacklisted += 1
                continue
            }
            outcome.extracted.append(contact)
        }
    }

    // MARK: - Helpers

    private func makeRunLog(
        folder: URL,
        filesProcessed: Int,
        newContacts: Int,
        blacklisted: Int,
        excludedDomains: Int
    ) -> RunLogEntry {
        RunLogEntry(
            id: UUID(),
            runId: String(UUID().uuidString.prefix(8)),
            dateTime: Date(),
            folderPath: folder.path,
            filesProcessed: filesProcessed,
            newContacts: newContacts,
            updatedContacts: 0,
            skippedBlacklisted: blacklisted,
            excludedDomainsHits: excludedDomains
        )
    }
}
