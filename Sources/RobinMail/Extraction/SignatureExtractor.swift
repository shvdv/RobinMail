import Foundation

/// Extracts contacts from email body signatures.
enum SignatureExtractor {
    /// Parsed signature data used for cross-referencing with header-extracted contacts.
    struct SignatureData {
        let name: String?
        let company: String?
        let title: String?
        let emails: [String]
        let linkedInURL: String?
        let phoneNumbers: [String]
        let rawBlock: String
    }

    /// Parse the signature block from a body without creating contacts.
    /// Used by RuleBasedExtractor for cross-referencing.
    static func parseSignature(from body: String, headerAddresses: [EmailAddress]) -> SignatureData? {
        guard let sigBlock = SignatureBlockDetector.detectSignature(in: body) else {
            return nil
        }

        let lines = sigBlock.components(separatedBy: "\n").map { $0.trimmed }
        let sigEmails = sigBlock.extractMatches(pattern: RegexPatterns.emailPattern)
            .map { $0.lowercased() }
        let linkedInURLs = sigBlock.extractMatches(pattern: RegexPatterns.linkedInURLPattern)
        let (name, company, title) = parseSignatureBlock(lines: lines, headerAddresses: headerAddresses)

        // Extract phone numbers, filtering out fax lines and short matches
        let rawPhones = extractPhoneNumbers(from: sigBlock, lines: lines)

        return SignatureData(
            name: name,
            company: company,
            title: title,
            emails: sigEmails,
            linkedInURL: linkedInURLs.first,
            phoneNumbers: rawPhones,
            rawBlock: String(sigBlock.prefix(200))
        )
    }

    static func extract(from body: String, headerAddresses: [EmailAddress], sourceFile: String, emailDate: Date?) -> [ExtractedContact] {
        guard let sigData = parseSignature(from: body, headerAddresses: headerAddresses) else {
            return []
        }

        var contacts: [ExtractedContact] = []

        // Match signature info to header addresses or create contacts from signature emails
        let targetEmails: [String]
        if !sigData.emails.isEmpty {
            targetEmails = sigData.emails
        } else {
            targetEmails = headerAddresses.prefix(1).map { $0.address.lowercased() }
        }

        for email in targetEmails {
            guard MIMEHeaderParser.isValidEmail(email) else { continue }
            let domain = email.split(separator: "@").last.map { String($0).lowercased() } ?? ""

            var evidence: [FieldEvidence] = []

            if let name = sigData.name {
                evidence.append(FieldEvidence(
                    fieldName: "name",
                    value: name,
                    source: .signatureBlock,
                    rawText: sigData.rawBlock,
                    sourceFile: sourceFile
                ))
            }

            if let company = sigData.company {
                evidence.append(FieldEvidence(
                    fieldName: "company",
                    value: company,
                    source: .signatureBlock,
                    rawText: sigData.rawBlock,
                    sourceFile: sourceFile
                ))
            }

            let parsedName = sigData.name.map { NameParser.parseDisplayName($0) }

            contacts.append(ExtractedContact(
                email: email,
                firstName: parsedName?.firstName.nilIfBlank,
                lastName: parsedName?.lastName.nilIfBlank,
                company: sigData.company,
                title: sigData.title,
                domain: domain,
                sourceFile: sourceFile,
                evidence: evidence,
                confidenceName: sigData.name != nil ? .medium : .none,
                confidenceCompany: sigData.company != nil ? .medium : .none,
                emailDate: emailDate,
                linkedInURL: sigData.linkedInURL,
                phoneNumbers: sigData.phoneNumbers.isEmpty ? nil : sigData.phoneNumbers
            ))
        }

        return contacts
    }

    /// Extract phone numbers from a signature block, filtering out fax numbers.
    /// Only scans the sender's own contact card — stops at boundaries that
    /// indicate quoted replies, forwarded content, or disclaimers.
    private static func extractPhoneNumbers(from sigBlock: String, lines: [String]) -> [String] {
        var phones: [String] = []
        var seen: Set<String> = []
        var consecutiveBlankLines = 0

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()

            // Stop at quoted content (another person's reply)
            if trimmed.hasPrefix(">") { break }

            // Stop at "Sent from" / "Get Outlook" device markers
            if lower.hasPrefix("sent from") || lower.hasPrefix("get outlook") { break }

            // Stop at forwarded message markers
            if lower.hasPrefix("begin forwarded") || lower.contains("original message") { break }

            // Stop at "On <date> <person> wrote:" reply markers
            if lower.hasPrefix("on ") && lower.hasSuffix("wrote:") { break }

            // Track blank line gaps — 2+ consecutive blanks means a new section
            if trimmed.isEmpty {
                consecutiveBlankLines += 1
                if consecutiveBlankLines >= 2 { break }
                continue
            }
            consecutiveBlankLines = 0

            // Stop at disclaimer / legal text
            if looksLikeDisclaimer(lower) { break }

            // Skip fax lines
            if lower.contains("fax") { continue }

            let matches = line.extractMatches(pattern: RegexPatterns.phonePattern)
            for match in matches {
                // Filter by actual digit count: min 7, max 15 (E.164 standard)
                let digitCount = match.filter { $0.isNumber }.count
                guard digitCount >= 7, digitCount <= 15 else { continue }

                let normalized = String(match.filter { $0.isNumber || $0 == "+" })
                guard !normalized.isEmpty, !seen.contains(normalized) else { continue }
                seen.insert(normalized)
                phones.append(normalized)
            }
        }

        return phones
    }

    /// Parse signature block lines to extract name, company, and title.
    private static func parseSignatureBlock(
        lines: [String],
        headerAddresses: [EmailAddress]
    ) -> (name: String?, company: String?, title: String?) {
        var name: String?
        var company: String?
        var title: String?

        let nonEmptyLines = lines.filter { !$0.isEmpty }
        guard !nonEmptyLines.isEmpty else { return (nil, nil, nil) }

        // Only scan the first 10 meaningful lines — beyond that is usually
        // disclaimers, legal text, or forwarded content.
        for (index, line) in nonEmptyLines.prefix(10).enumerated() {
            let lower = line.lowercased()

            // Stop processing if we hit a disclaimer / legal notice
            if looksLikeDisclaimer(lower) { break }

            // Skip lines that are just email or phone
            if line.matchesRegex(#"^[\s]*"# + RegexPatterns.emailPattern + #"[\s]*$"#) { continue }
            if line.matchesRegex(#"^[\s]*"# + RegexPatterns.phonePattern + #"[\s]*$"#) { continue }
            if lower.hasPrefix("tel:") || lower.hasPrefix("phone:") || lower.hasPrefix("mob:") || lower.hasPrefix("fax:") { continue }
            if lower.hasPrefix("http") || lower.hasPrefix("www.") { continue }

            // Skip very long lines — real name/company/title lines are short
            if line.count > 80 { continue }

            // First meaningful line is often the name
            if name == nil && index < 3 && looksLikeName(line) {
                name = line.strippingHTMLTags
                continue
            }

            // Check for title
            if title == nil && looksLikeTitle(line) {
                title = line.strippingHTMLTags
                continue
            }

            // Check for company
            if company == nil && looksLikeCompany(line, headerAddresses: headerAddresses) {
                company = line.strippingHTMLTags
                continue
            }
        }

        return (name, company, title)
    }

    /// Detect lines that start a disclaimer / legal notice section.
    private static func looksLikeDisclaimer(_ lowerLine: String) -> Bool {
        let disclaimerPhrases = [
            "information in this e", "information in this m",
            "this e-mail", "this email", "this message",
            "confidential", "privileged", "intended for",
            "disclaimer", "legal notice", "legal disclaimer",
            "if you are not the", "if you have received this",
            "not the intended recipient", "addressee only",
            "unauthorized", "unauthorised",
            "do not copy", "do not distribute", "do not disclose",
            "does not accept responsibility", "no liability",
            "views expressed", "opinions expressed",
            "virus", "viruses", "malware",
            "automatically generated", "auto-generated",
            "please consider the environment",
        ]
        return disclaimerPhrases.contains(where: { lowerLine.contains($0) })
    }

    private static func looksLikeName(_ line: String) -> Bool {
        let words = line.split(separator: " ")
        guard words.count >= 1 && words.count <= 5 else { return false }

        // Reject lines starting with common non-name words
        let nonNameStarts: Set<String> = [
            "your", "the", "our", "my", "this", "dear", "hello", "hi",
            "team", "best", "kind", "regards", "thanks", "sincerely",
            "from", "sent", "date", "subject", "to", "cc", "bcc",
        ]
        if let firstWord = words.first?.lowercased(), nonNameStarts.contains(firstWord) {
            return false
        }

        // Reject lines containing words that indicate non-name content
        // (phone labels, devices, meeting/dial-in tools, addresses, etc.)
        let nonNameWords: Set<String> = [
            "mobile", "phone", "cell", "office", "direct", "fax", "toll",
            "touch", "dial", "call", "conference", "meeting", "zoom",
            "skype", "teams", "webex", "click", "join", "download",
            "password", "passcode", "pin", "link", "url",
            "street", "avenue", "floor", "suite", "building", "box",
            "iphone", "android", "samsung", "huawei", "device",
            "sent", "forwarded", "reply", "original", "message",
            "confidential", "disclaimer", "notice", "warning",
            "unsubscribe", "subscribe", "preferences",
            "number", "extension", "voicemail", "landline",
        ]
        let lowerWords = words.map { String($0).lowercased() }
        if lowerWords.contains(where: { nonNameWords.contains($0) }) {
            return false
        }

        // Reject lines that look like labeled data ("First Name: X", "Company: Y")
        if line.contains(":") { return false }

        let alphaRatio = Double(line.filter { $0.isLetter || $0 == " " || $0 == "." || $0 == "-" }.count)
            / Double(max(1, line.count))
        return alphaRatio > 0.8 && line.count <= 50
    }

    private static func looksLikeTitle(_ line: String) -> Bool {
        let lower = line.lowercased()
        let words = lower.split(separator: " ").map(String.init)
        return words.contains(where: { RegexPatterns.titleKeywords.contains($0) })
    }

    private static func looksLikeCompany(_ line: String, headerAddresses: [EmailAddress]) -> Bool {
        let lower = line.lowercased()

        // Reject lines that look like labeled data ("Company: X", "Your submitted data:")
        if line.contains(":") { return false }

        // Reject lines with disclaimer/legal keywords
        if looksLikeDisclaimer(lower) { return false }

        let companyIndicators = ["inc", "ltd", "llc", "corp", "gmbh", "b.v.", "bv", "n.v.", "nv",
                                  "co.", "group", "partners", "consulting", "solutions", "services",
                                  "technologies", "systems", "u.a."]
        if companyIndicators.contains(where: { lower.contains($0) }) {
            return true
        }
        for addr in headerAddresses {
            let domainParts = addr.domain.split(separator: ".").first.map(String.init) ?? ""
            if !domainParts.isEmpty && lower.contains(domainParts.lowercased()) {
                return true
            }
        }

        // No positive indicator found — don't guess.
        // The fallback of accepting any short line was too permissive.
        return false
    }
}
