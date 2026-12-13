import Foundation

/// Parses RFC 5322 email header fields, specifically address lists.
enum MIMEHeaderParser {
    /// Parse an address list header value like:
    /// "Jane Doe" <jane@acme.com>, "Bob Smith" <bob@foo.com>
    /// Jane Doe <jane@acme.com>
    /// jane@acme.com
    /// "Doe, Jane" <jane@acme.com>
    static func parseAddressList(_ headerValue: String) -> [EmailAddress] {
        var results: [EmailAddress] = []
        // Split first, then decode each address. A decoded display name can
        // contain commas or quotes (e.g. "Müller, Jörg") that would otherwise
        // break the address list apart.
        let tokens = splitAddresses(headerValue)
        for token in tokens {
            if let addr = parseAddress(decodeRFC2047(token).trimmed) {
                results.append(addr)
            }
        }
        return results
    }

    /// Parse a single address token into an EmailAddress.
    static func parseAddress(_ raw: String) -> EmailAddress? {
        let s = raw.trimmed
        guard !s.isEmpty else { return nil }

        // Format: "Display Name" <email@domain.com> or Display Name <email@domain.com>
        if let angleBracketRange = s.range(of: #"<[^>]+>"#, options: .regularExpression) {
            let emailPart = s[angleBracketRange].dropFirst().dropLast()
            let email = String(emailPart).trimmed.lowercased()
            guard isValidEmail(email) else { return nil }

            let displayPart = String(s[s.startIndex..<angleBracketRange.lowerBound]).trimmed.removingQuotes.trimmed
            let displayName = displayPart.isEmpty ? nil : displayPart
            return EmailAddress(displayName: displayName, address: email)
        }

        // Format: bare email address
        let bare = s.removingQuotes.trimmed
        if isValidEmail(bare) {
            return EmailAddress(displayName: nil, address: bare.lowercased())
        }

        return nil
    }

    /// Split a header value into individual address tokens, respecting quoted strings.
    private static func splitAddresses(_ value: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        var depth = 0 // angle bracket depth

        for ch in value {
            switch ch {
            case "\"":
                inQuotes.toggle()
                current.append(ch)
            case "<" where !inQuotes:
                depth += 1
                current.append(ch)
            case ">" where !inQuotes:
                depth = max(0, depth - 1)
                current.append(ch)
            case "," where !inQuotes && depth == 0:
                let trimmed = current.trimmed
                if !trimmed.isEmpty {
                    tokens.append(trimmed)
                }
                current = ""
            default:
                current.append(ch)
            }
        }

        let trimmed = current.trimmed
        if !trimmed.isEmpty {
            tokens.append(trimmed)
        }

        return tokens
    }

    /// Basic email validation.
    static func isValidEmail(_ email: String) -> Bool {
        let pattern = #"^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$"#
        return email.matchesRegex(pattern)
    }

    /// Date formatters are expensive to create, so build them once and reuse them.
    /// (DateFormatter is thread-safe for parsing on macOS 10.9+.)
    private static let dateFormatters: [DateFormatter] = makeDateFormatters()
    private static let isoFormatter = ISO8601DateFormatter()

    /// Parse an RFC 2822 date string.
    static func parseDate(_ dateString: String) -> Date? {
        var trimmed = dateString.trimmed
        var parsed: Date?
        for formatter in dateFormatters {
            if let date = formatter.date(from: trimmed) {
                parsed = date
                break
            }
        }
        // Retry without a trailing comment such as "(CET)" or "(UTC)"
        if parsed == nil {
            trimmed = trimmed.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
            for formatter in dateFormatters {
                if let date = formatter.date(from: trimmed) {
                    parsed = date
                    break
                }
            }
        }
        // Try ISO 8601 as fallback
        if parsed == nil {
            parsed = isoFormatter.date(from: trimmed)
        }
        // Cap future dates at now — some emails have bogus Date headers (e.g. 2099)
        if let date = parsed, date > Date() {
            return Date()
        }
        return parsed
    }

    // MARK: - RFC 2047 Encoded-Word Decoding

    /// Decodes RFC 2047 encoded-words in a header value.
    /// Handles patterns like `=?utf-8?B?base64text?=` and `=?utf-8?Q?quotedtext?=`.
    static func decodeRFC2047(_ rawValue: String) -> String {
        // RFC 2047 §6.2: whitespace between two adjacent encoded-words is ignored.
        // Long names are often split into several encoded-words; without this the
        // decoded result gets a stray space (e.g. "Jöns son" instead of "Jönsson").
        let value = rawValue.replacingOccurrences(
            of: #"(\?=)\s+(=\?)"#,
            with: "$1$2",
            options: .regularExpression
        )

        // Pattern: =?charset?encoding?encoded-text?=
        let pattern = #"=\?([^?]+)\?([BbQq])\?([^?]*)\?="#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }

        let nsValue = value as NSString
        let matches = regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length))
        guard !matches.isEmpty else { return value }

        var result = value
        // Process matches in reverse to preserve ranges
        for match in matches.reversed() {
            guard match.numberOfRanges == 4,
                  let fullRange = Range(match.range, in: result),
                  let charsetRange = Range(match.range(at: 1), in: result),
                  let encodingRange = Range(match.range(at: 2), in: result),
                  let textRange = Range(match.range(at: 3), in: result)
            else { continue }

            let charset = String(result[charsetRange]).lowercased()
            let encoding = String(result[encodingRange]).uppercased()
            let encodedText = String(result[textRange])

            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            let nsEncoding = cfEncoding != kCFStringEncodingInvalidId
                ? CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                : String.Encoding.utf8.rawValue
            let stringEncoding = String.Encoding(rawValue: nsEncoding)

            var decoded: String?
            if encoding == "B" {
                // Base64
                if let data = Data(base64Encoded: encodedText) {
                    decoded = String(data: data, encoding: stringEncoding)
                }
            } else if encoding == "Q" {
                // Quoted-printable (RFC 2047 variant: underscores = spaces)
                decoded = decodeRFC2047QP(encodedText, encoding: stringEncoding)
            }

            if let decoded {
                result.replaceSubrange(fullRange, with: decoded)
            }
        }

        // RFC 2047: whitespace between adjacent encoded-words should be removed
        result = result.replacingOccurrences(
            of: #"(?<=\S)\s+(?=\S)"#,
            with: " ",
            options: .regularExpression
        )

        return result
    }

    /// Decodes RFC 2047 quoted-printable encoded text.
    /// In RFC 2047 QP, underscores represent spaces and =XX are hex bytes.
    private static func decodeRFC2047QP(_ text: String, encoding: String.Encoding) -> String? {
        // Replace underscores with spaces per RFC 2047
        let withSpaces = text.replacingOccurrences(of: "_", with: " ")

        var bytes: [UInt8] = []
        var i = withSpaces.startIndex
        while i < withSpaces.endIndex {
            if withSpaces[i] == "=" {
                let hexStart = withSpaces.index(after: i)
                if let hexEnd = withSpaces.index(hexStart, offsetBy: 2, limitedBy: withSpaces.endIndex) {
                    let hex = String(withSpaces[hexStart..<hexEnd])
                    if let byte = UInt8(hex, radix: 16) {
                        bytes.append(byte)
                        i = hexEnd
                        continue
                    }
                }
            }
            // Regular ASCII character
            for byte in String(withSpaces[i]).utf8 {
                bytes.append(byte)
            }
            i = withSpaces.index(after: i)
        }

        return String(bytes: bytes, encoding: encoding)
    }

    private static func makeDateFormatters() -> [DateFormatter] {
        let patterns = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss z",
            "dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm Z",
            "EEE, dd MMM yyyy HH:mm:ss Z (z)",
            "EEE, dd MMM yyyy HH:mm:ss Z (zzz)",
        ]
        return patterns.map { pattern in
            let f = DateFormatter()
            f.dateFormat = pattern
            f.locale = Locale(identifier: "en_US_POSIX")
            return f
        }
    }
}
