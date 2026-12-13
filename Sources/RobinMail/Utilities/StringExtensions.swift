import Foundation

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isBlank: Bool {
        trimmed.isEmpty
    }

    var nilIfBlank: String? {
        isBlank ? nil : trimmed
    }

    func matchesRegex(_ pattern: String) -> Bool {
        range(of: pattern, options: .regularExpression) != nil
    }

    func extractMatches(pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(startIndex..., in: self)
        return regex.matches(in: self, range: range).compactMap { match in
            guard let range = Range(match.range, in: self) else { return nil }
            return String(self[range])
        }
    }

    func capitalizingFirst() -> String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }

    /// Capitalizes name parts properly:
    /// - Full words: "JOHN" → "John", "anne-marie" → "Anne-Marie", "o'brien" → "O'Brien"
    /// - Initials stay uppercase: "R.C." → "R.C.", "j." → "J.", "RC" → "RC" (2 uppercase letters)
    /// - Words already in mixed case are kept as written: "McDonald", "DeVries", "Van Damme"
    /// - Name particles that are not the first word stay lowercase: "VAN DER BERG" → "van der Berg"
    var capitalizedName: String {
        let trimmed = self.trimmed
        guard !trimmed.isEmpty else { return trimmed }
        let words = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let lastIndex = words.count - 1
        return words.enumerated()
            .map { index, wordStr in
                // Check if this word looks like initials (e.g. "R.C.", "J.", "RC", "A")
                if NameParser.isInitial(wordStr) {
                    return wordStr.uppercased()
                }
                // Respect deliberate mixed case typed by the person
                if wordStr.isMixedCase {
                    return wordStr
                }
                // Dutch/German/French particles in the middle of a name stay lowercase
                if index > 0, index < lastIndex, NameParser.nameParticles.contains(wordStr.lowercased()) {
                    return wordStr.lowercased()
                }
                if index == 0, lastIndex > 0, NameParser.nameParticles.contains(wordStr.lowercased()),
                   wordStr == wordStr.lowercased() {
                    // A lowercase leading particle ("van Dam") is kept lowercase
                    return wordStr
                }
                return wordStr.split(separator: "-", omittingEmptySubsequences: true)
                    .map { part in
                        let partStr = String(part)
                        if NameParser.isInitial(partStr) {
                            return partStr.uppercased()
                        }
                        return partStr.capitalizedNamePart
                    }
                    .joined(separator: "-")
            }
            .joined(separator: " ")
    }

    /// "o'brien" → "O'Brien", "smith" → "Smith"
    private var capitalizedNamePart: String {
        let lower = lowercased()
        let pieces = lower.split(separator: "'", omittingEmptySubsequences: false)
        if pieces.count == 2, pieces[0].count == 1, !pieces[1].isEmpty {
            return pieces[0].uppercased() + "'" + pieces[1].prefix(1).uppercased() + pieces[1].dropFirst()
        }
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// True when the string has both uppercase and lowercase letters, e.g. "McDonald".
    var isMixedCase: Bool {
        let letters = filter(\.isLetter)
        return letters.contains(where: \.isUppercase) && letters.contains(where: \.isLowercase)
    }

    /// Strips HTML/XML tags and decodes common HTML entities.
    var strippingHTMLTags: String {
        // Remove HTML/XML tags
        var result = replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        )
        // Decode common HTML entities
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"),
            ("&nbsp;", " "),
        ]
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        // Decode numeric entities like &#60; &#x3C;
        if let regex = try? NSRegularExpression(pattern: #"&#x?[0-9a-fA-F]+;"#) {
            let nsResult = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: nsResult.length))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: result) else { continue }
                let entity = String(result[range])
                let numStr = entity.dropFirst(entity.contains("x") ? 3 : 2).dropLast()
                let radix = entity.contains("x") ? 16 : 10
                if let code = UInt32(numStr, radix: radix), let scalar = Unicode.Scalar(code) {
                    result.replaceSubrange(range, with: String(scalar))
                }
            }
        }
        return result.trimmed
    }

    var removingQuotes: String {
        var s = self
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            s.removeFirst()
            s.removeLast()
        }
        return s
    }
}
