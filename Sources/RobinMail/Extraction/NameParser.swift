import Foundation

struct ParsedName: Sendable {
    let firstName: String
    let lastName: String
    let title: String?
    let suffix: String?
}

/// Parses display names into structured name components.
/// Handles formats like:
/// - "First Last"
/// - "Last, First"
/// - "Dr. First Last Jr."
/// - "First M. Last"
/// - "Anna Jansen van der Berg" (name particles)
/// - Infers from email local parts like "jane.doe" or "thomas.van.dam"
enum NameParser {
    /// Name particles common in Dutch, German, French, Spanish, Portuguese, Italian names.
    static let nameParticles: Set<String> = [
        "van", "von", "de", "del", "den", "der", "des", "di", "du",
        "het", "te", "ter", "ten", "la", "le", "les", "el", "al",
        "da", "das", "do", "dos", "op",
    ]

    static func parse(displayName: String?, email: String) -> (name: ParsedName, confidence: ConfidenceScore) {
        if let displayName = displayName?.trimmed, !displayName.isEmpty {
            let parsed = parseDisplayName(displayName)
            if !parsed.firstName.isEmpty || !parsed.lastName.isEmpty {
                // Display name from header is medium confidence — it's unverified.
                // Only signature/form confirmation upgrades to high.
                let confidence: ConfidenceScore = .medium

                // If the display name only gave us initials for the first name,
                // try the email to get a full first name instead.
                if isInitial(parsed.firstName), let inferred = inferFromEmail(email),
                   !isInitial(inferred.name.firstName), !inferred.name.firstName.isEmpty
                {
                    let blended = ParsedName(
                        firstName: inferred.name.firstName,
                        lastName: parsed.lastName.isEmpty ? inferred.name.lastName : parsed.lastName,
                        title: parsed.title,
                        suffix: parsed.suffix
                    )
                    return (blended, confidence)
                }

                // If the display name has zero overlap with the email local part
                // and the email gives a plausible name, prefer the email-inferred name.
                // This catches device/app names like "One Mobile", "Samsung Galaxy", "iPhone"
                // being used as display names instead of real person names.
                if let inferred = inferFromEmail(email),
                   !inferred.name.firstName.isEmpty,
                   !displayNameMatchesEmail(parsed, email: email)
                {
                    return (inferred.name, inferred.confidence)
                }

                return (parsed, confidence)
            }
        }

        // Fallback: infer from email local part
        if let inferred = inferFromEmail(email) {
            return (inferred.name, inferred.confidence)
        }

        return (ParsedName(firstName: "", lastName: "", title: nil, suffix: nil), .none)
    }

    /// Check if a parsed display name has any plausible overlap with the email local part.
    /// Returns true if at least one name component appears in the email.
    private static func displayNameMatchesEmail(_ name: ParsedName, email: String) -> Bool {
        let localPart = email.split(separator: "@").first.map { String($0).lowercased() } ?? ""
        guard !localPart.isEmpty else { return true } // Can't check, assume match

        let firstName = name.firstName.lowercased()
        let lastName = name.lastName.lowercased()

        // Check if any name component (3+ chars) appears in the email local part
        if firstName.count >= 3, localPart.contains(firstName) { return true }
        if lastName.count >= 3, localPart.contains(lastName) { return true }

        // Check if the email local part contains the first letter + part of the name
        // e.g. "shalabh" matching first initial "s" from "Shalabh" - too loose, skip

        // Check reverse: does the local part (split by separators) match any name component?
        let localParts = localPart.split(omittingEmptySubsequences: true) { "._-".contains($0) }
            .map(String.init)
        for part in localParts {
            if part.count >= 3 {
                if firstName.count >= 3, firstName.hasPrefix(part) || part.hasPrefix(firstName) { return true }
                if lastName.count >= 3, lastName.hasPrefix(part) || part.hasPrefix(lastName) { return true }
            }
        }

        return false
    }

    /// Returns true if the string looks like initials rather than a full name.
    /// E.g., "J.", "R.C.", "W.H.", "A", "RC" (1-2 uppercase letters).
    static func isInitial(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }

        // Single character like "J" or "A"
        if trimmed.count == 1 && trimmed.first!.isUppercase { return true }

        // Pattern: one or more initials separated by dots, e.g. "J.", "R.C.", "W.H."
        let noDots = trimmed.replacingOccurrences(of: ".", with: "")
        if noDots.count <= 3 && noDots.allSatisfy({ $0.isUppercase || $0.isLetter }) && trimmed.contains(".") {
            return true
        }

        return false
    }

    static func parseDisplayName(_ displayName: String) -> ParsedName {
        var cleaned = displayName.removingQuotes.trimmed.strippingHTMLTags

        // Remove email addresses that may be embedded in angle brackets
        cleaned = cleaned.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        ).trimmed

        // Strip orphaned angle brackets (remnants of malformed headers,
        // e.g. "user@domain.com >" from broken "user@domain.com> <user@domain.com>")
        // Also strip colons and semicolons that leak from header labels or separators.
        cleaned = cleaned.replacingOccurrences(of: "<", with: "")
            .replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: ";", with: "").trimmed

        // Remove parenthetical content
        cleaned = cleaned.replacingOccurrences(
            of: #"\([^)]*\)"#,
            with: "",
            options: .regularExpression
        ).trimmed

        // If the display name is itself an email address (e.g. 'Eva.Visser@example.nl'),
        // discard it so we fall through to email inference which splits properly.
        if MIMEHeaderParser.isValidEmail(cleaned) {
            return ParsedName(firstName: "", lastName: "", title: nil, suffix: nil)
        }

        // If the display name contains an email address mixed with other text,
        // strip the email parts so only real name words remain.
        let rawParts = cleaned.split(separator: " ").map(String.init)
        let nameOnly = rawParts.filter { !$0.contains("@") }
        if nameOnly.count < rawParts.count {
            cleaned = nameOnly.joined(separator: " ").trimmed
            if cleaned.isEmpty {
                return ParsedName(firstName: "", lastName: "", title: nil, suffix: nil)
            }
        }

        guard !cleaned.isEmpty else {
            return ParsedName(firstName: "", lastName: "", title: nil, suffix: nil)
        }

        // Extract and remove title prefixes
        var title: String?
        let words = cleaned.split(separator: " ").map(String.init)
        var workingWords = words

        if let first = workingWords.first, RegexPatterns.nameTitles.contains(first.lowercased().replacingOccurrences(of: ".", with: "")) || RegexPatterns.nameTitles.contains(first.lowercased()) {
            title = first
            workingWords.removeFirst()
        }

        // Extract and remove suffixes
        var suffix: String?
        if let last = workingWords.last, RegexPatterns.nameSuffixes.contains(last.lowercased().replacingOccurrences(of: ".", with: "")) || RegexPatterns.nameSuffixes.contains(last.lowercased()) {
            suffix = last
            workingWords.removeLast()
        }

        guard !workingWords.isEmpty else {
            return ParsedName(firstName: "", lastName: "", title: title, suffix: suffix)
        }

        // Check for "Last, First" format
        let joinedCleaned = workingWords.joined(separator: " ")
        if joinedCleaned.contains(",") {
            let commaParts = joinedCleaned.split(separator: ",", maxSplits: 1).map { String($0).trimmed }
            if commaParts.count == 2 {
                let lastName = String(commaParts[0]).trimmed
                let firstName = String(commaParts[1]).trimmed
                return ParsedName(firstName: firstName, lastName: lastName, title: title, suffix: suffix)
            }
        }

        // "First Last" or "First Middle Last" or "First Particle(s) Last"
        if workingWords.count == 1 {
            return ParsedName(firstName: workingWords[0], lastName: "", title: title, suffix: suffix)
        }

        let firstName = workingWords[0]

        // Check for name particles starting from index 1.
        // E.g., "Anna Jansen van der Berg" → first="Anna", last="Jansen van der Berg"
        // E.g., "Thomas van Dam" → first="Thomas", last="van Dam"
        let remaining = Array(workingWords.dropFirst())
        let lastNameParts = buildLastNameWithParticles(remaining)

        return ParsedName(firstName: firstName, lastName: lastNameParts, title: title, suffix: suffix)
    }

    /// Build the last name from remaining words, recognizing name particles.
    /// "Jansen van der Berg" → "Jansen van der Berg"
    /// "van Dam" → "van Dam"
    /// "M. Last" → "Last" (single initial + last name, skip initial)
    private static func buildLastNameWithParticles(_ words: [String]) -> String {
        guard !words.isEmpty else { return "" }

        // Find where particles start
        for i in 0..<words.count {
            if nameParticles.contains(words[i].lowercased()) {
                // Everything from this particle onward is the last name
                if i == 0 {
                    // All remaining words start with a particle: "van Dam"
                    return words.joined(separator: " ")
                } else {
                    // Some regular words before particle: "Jansen van der Berg"
                    return words[i...].joined(separator: " ")
                }
            }
        }

        // No particles found — use just the last word
        return words.last!
    }

    struct InferredName {
        let name: ParsedName
        let confidence: ConfidenceScore
    }

    static func inferFromEmail(_ email: String) -> InferredName? {
        let localPart = email.split(separator: "@").first.map(String.init) ?? ""
        guard !localPart.isEmpty else { return nil }

        // Try "first.last" or "first_last" or "first-last"
        let separators: [Character] = [".", "_", "-"]
        for sep in separators {
            let parts = localPart.split(separator: sep).map(String.init)
            if parts.count >= 2 {
                // Check if middle parts are name particles
                // "thomas.van.dam" → first="Thomas", last="van Dam"
                let firstName = parts[0].capitalizingFirst()
                let remainingParts = Array(parts.dropFirst())

                // Build last name recognizing particles
                let lastName = buildLastNameFromEmailParts(remainingParts)

                if isLikelyName(firstName) && !lastName.isEmpty {
                    return InferredName(
                        name: ParsedName(firstName: firstName, lastName: lastName, title: nil, suffix: nil),
                        confidence: .low
                    )
                }
            }
        }

        // No separator found (e.g. "johnsmith@example.com") — use the whole
        // local part as first name so the contact isn't left completely unnamed.
        let capitalized = localPart.capitalizingFirst()
        if isLikelyName(capitalized) {
            return InferredName(
                name: ParsedName(firstName: capitalized, lastName: "", title: nil, suffix: nil),
                confidence: .low
            )
        }

        return nil
    }

    /// Build last name from email parts, recognizing particles.
    /// ["van", "dam"] → "van Dam"
    /// ["doe"] → "Doe"
    /// ["van", "der", "berg"] → "van der Berg"
    private static func buildLastNameFromEmailParts(_ parts: [String]) -> String {
        guard !parts.isEmpty else { return "" }

        var result: [String] = []
        for part in parts {
            if nameParticles.contains(part.lowercased()) {
                result.append(part.lowercased())
            } else if isLikelyName(part.capitalizingFirst()) {
                result.append(part.capitalizingFirst())
            }
        }

        // Must have at least one non-particle word
        let hasNonParticle = result.contains(where: { !nameParticles.contains($0.lowercased()) })
        return hasNonParticle ? result.joined(separator: " ") : ""
    }

    private static func isLikelyName(_ s: String) -> Bool {
        guard s.count >= 2, s.count <= 30 else { return false }
        return s.allSatisfy { $0.isLetter }
    }
}
