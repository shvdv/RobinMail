import Foundation

/// Extracts contacts from inline/quoted email headers found in email body text.
/// These appear in email threads when messages are forwarded or replied to, e.g.:
///
///   From: Erik Hansen <erik.hansen@example.no>
///   Sent: Monday, January 15, 2024
///   To: someone@example.com
///   Subject: Re: Something
///
/// Supports English, Dutch, German, French headers.
enum InlineHeaderExtractor {
    /// Header labels that indicate a sender/recipient address line.
    /// Maps label → whether it's a "from" header (true) or "to/cc" header (false).
    private static let addressLabels: [(pattern: String, isFrom: Bool)] = [
        // English
        ("from:", true),
        ("to:", false),
        ("cc:", false),
        // Dutch
        ("van:", true),
        ("aan:", false),
        ("kopie:", false),
        // German
        ("von:", true),
        ("an:", false),
        // French
        ("de :", true),
        ("à :", false),
        ("cc :", false),
    ]

    static func extract(from body: String, sourceFile: String, emailDate: Date?) -> [ExtractedContact] {
        let lines = body.components(separatedBy: "\n")
        var results: [ExtractedContact] = []
        var seenEmails: Set<String> = []

        for line in lines {
            // Strip leading quote markers (">", ">>", "> >") and whitespace
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            while trimmed.hasPrefix(">") {
                trimmed = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            let lower = trimmed.lowercased()

            for (label, _) in addressLabels {
                guard lower.hasPrefix(label) else { continue }

                let value = String(trimmed.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { break }

                // Parse addresses from the value (may contain multiple separated by ;)
                let addresses = parseInlineAddresses(value)
                for addr in addresses {
                    let emailLower = addr.address.lowercased()
                    guard !seenEmails.contains(emailLower) else { continue }
                    seenEmails.insert(emailLower)

                    let (parsedName, nameConfidence) = NameParser.parse(
                        displayName: addr.displayName,
                        email: addr.address
                    )

                    let domain = addr.address.split(separator: "@").last.map { String($0).lowercased() } ?? ""

                    var evidence: [FieldEvidence] = []
                    if !parsedName.firstName.isEmpty || !parsedName.lastName.isEmpty {
                        evidence.append(FieldEvidence(
                            fieldName: "name",
                            value: [parsedName.firstName, parsedName.lastName]
                                .filter { !$0.isEmpty }.joined(separator: " "),
                            source: .inlineHeader,
                            rawText: value,
                            sourceFile: sourceFile
                        ))
                    }

                    results.append(ExtractedContact(
                        email: emailLower,
                        firstName: parsedName.firstName.isEmpty ? nil : parsedName.firstName,
                        lastName: parsedName.lastName.isEmpty ? nil : parsedName.lastName,
                        company: nil,
                        title: parsedName.title,
                        domain: domain,
                        sourceFile: sourceFile,
                        evidence: evidence,
                        confidenceName: nameConfidence,
                        confidenceCompany: .none,
                        emailDate: emailDate
                    ))
                }

                break // matched a label, don't try others for this line
            }
        }

        return results
    }

    /// Parse inline address values which may contain:
    /// - "Display Name" <email@domain.com>
    /// - Display Name <email@domain.com>
    /// - Jansen, Lisa <lisa.jansen@example.com>(Outlook "Last, First" with comma)
    /// - Lisa Jansen [mailto:lisa@example.com] (Outlook mailto format)
    /// - <mailto:lisa@example.com>               (mailto in angle brackets)
    /// - email@domain.com                      (bare address)
    /// - Multiple addresses separated by ";"
    private static func parseInlineAddresses(_ value: String) -> [EmailAddress] {
        // Step 1: Normalize Outlook [mailto:email] → <email>
        var cleaned = value.replacingOccurrences(
            of: #"\[mailto:([^\]]+)\]"#,
            with: "<$1>",
            options: .regularExpression
        )
        // Also handle <mailto:email> → <email>
        cleaned = cleaned.replacingOccurrences(
            of: #"<mailto:([^>]+)>"#,
            with: "<$1>",
            options: .regularExpression
        )

        // Step 2: Find all <email> addresses with their preceding display names.
        // This avoids naive comma-splitting which breaks "Last, First <email>".
        let emailInBracketsPattern = #"<([a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,})>"#
        if let regex = try? NSRegularExpression(pattern: emailInBracketsPattern) {
            let nsString = cleaned as NSString
            let matches = regex.matches(in: cleaned, range: NSRange(location: 0, length: nsString.length))

            if !matches.isEmpty {
                var results: [EmailAddress] = []
                var lastEnd = cleaned.startIndex

                for match in matches {
                    guard let fullRange = Range(match.range, in: cleaned),
                          let emailRange = Range(match.range(at: 1), in: cleaned)
                    else { continue }

                    let email = String(cleaned[emailRange]).lowercased()
                    guard MIMEHeaderParser.isValidEmail(email) else { continue }

                    // Everything between previous match and this <email> is the display name
                    let preceding = String(cleaned[lastEnd..<fullRange.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
                        .trimmingCharacters(in: .whitespaces)
                        .removingQuotes.trimmed

                    results.append(EmailAddress(
                        displayName: preceding.isEmpty ? nil : preceding,
                        address: email
                    ))
                    lastEnd = fullRange.upperBound
                }

                // Check remaining text for bare emails after the last <email>
                let remaining = String(cleaned[lastEnd...]).trimmingCharacters(in: .whitespaces)
                if !remaining.isEmpty {
                    for token in remaining.split(omittingEmptySubsequences: true, whereSeparator: { ",;".contains($0) }) {
                        let bare = String(token).trimmingCharacters(in: .whitespaces)
                        if MIMEHeaderParser.isValidEmail(bare.lowercased()) {
                            results.append(EmailAddress(displayName: nil, address: bare.lowercased()))
                        }
                    }
                }

                return results
            }
        }

        // Step 3: No angle brackets found — split by ; and , for bare emails
        let tokens = cleaned.split(omittingEmptySubsequences: true, whereSeparator: { ",;".contains($0) })
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        var results: [EmailAddress] = []
        for token in tokens {
            if let addr = MIMEHeaderParser.parseAddress(token) {
                results.append(addr)
            }
        }
        return results
    }
}
