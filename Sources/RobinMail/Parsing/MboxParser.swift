import Foundation

/// Parses .mbox files (mailbox format).
/// An mbox file contains multiple emails separated by "From " lines at the start of each message.
final class MboxParser: EmailParser, Sendable {
    private let emlParser = EMLParser()

    func canParse(fileExtension: String) -> Bool {
        fileExtension.lowercased() == "mbox"
    }

    func parse(fileAt url: URL) throws -> ParsedEmail {
        // mbox files contain multiple messages — return the first one.
        // For batch processing, use parseAll() instead.
        let messages = try parseAll(fileAt: url)
        guard let first = messages.first else {
            throw ParsingError.invalidFormat("Empty mbox file")
        }
        return first
    }

    /// Parse all messages from an mbox file. The file is read as a stream,
    /// one message at a time.
    func parseAll(fileAt url: URL) throws -> [ParsedEmail] {
        let reader = try MboxStreamReader(url: url)
        var results: [ParsedEmail] = []
        var index = 0
        while let rawMessage = try reader.nextMessage() {
            let sourceFile = "\(url.path)#\(index)"
            index += 1
            if let parsed = try? emlParser.parseRawEmail(rawMessage, filePath: sourceFile) {
                results.append(parsed)
            }
        }
        return results
    }

    /// Split mbox content into individual raw message strings.
    /// Messages are delimited by lines starting with "From " (note the space).
    /// Public so BatchProcessor can split first, then parse+extract with yielding.
    func splitIntoRawMessages(_ content: String) -> [String] {
        splitMessages(content)
    }

    private func splitMessages(_ content: String) -> [String] {
        let lines = content.components(separatedBy: "\n")
        var messages: [String] = []
        var currentLines: [String] = []
        var previousLineBlank = true

        for line in lines {
            if Self.isMessageSeparator(line, previousLineBlank: previousLineBlank) {
                // Start of a new message: the "From " separator line itself is not part of it
                if !currentLines.isEmpty {
                    messages.append(currentLines.joined(separator: "\n"))
                }
                currentLines = []
            } else {
                currentLines.append(line)
            }
            previousLineBlank = line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        if !currentLines.isEmpty {
            messages.append(currentLines.joined(separator: "\n"))
        }

        return messages.filter { !$0.trimmed.isEmpty }
    }

    /// An mbox message separator looks like "From sender@example.com Mon Jan  1 10:00:00 2024".
    /// Body lines such as "From my perspective…" are not escaped as ">From " by every
    /// mail client, so a bare "From " prefix is not enough: we require a time stamp after
    /// a blank line, or the full "From <addr> <Day> <Mon> <d> <hh:mm[:ss]> … <yyyy>" form.
    static func isMessageSeparator(_ line: String, previousLineBlank: Bool) -> Bool {
        guard line.hasPrefix("From ") else { return false }
        if line.range(
            of: #"^From \S+\s+[A-Za-z]{3},? +[A-Za-z]{3} +\d{1,2} +\d{1,2}:\d{2}(:\d{2})?.*\d{4}\s*$"#,
            options: .regularExpression
        ) != nil {
            return true
        }
        return previousLineBlank
            && line.range(of: #"^From \S+ .*\d{1,2}:\d{2}"#, options: .regularExpression) != nil
    }
}
