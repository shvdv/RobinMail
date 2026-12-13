import Foundation

/// Parses .eml files (RFC 5322 format).
/// EML files are plain text with headers separated from body by an empty line.
final class EMLParser: EmailParser, Sendable {
    func canParse(fileExtension: String) -> Bool {
        ["eml", "emf", "emlx"].contains(fileExtension.lowercased())
    }

    func parse(fileAt url: URL) throws -> ParsedEmail {
        let data = try Data(contentsOf: url)

        // Try UTF-8 first, then Latin-1, then ASCII
        guard let rawString = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(data: data, encoding: .ascii)
        else {
            throw ParsingError.unreadableFile(url.path)
        }

        let content: String
        if url.pathExtension.lowercased() == "emlx" {
            content = stripEmlxWrapper(rawString)
        } else {
            content = rawString
        }

        return try parseRawEmail(content, filePath: url.path)
    }

    /// Strip the .emlx format wrapper: remove the byte-count first line
    /// and any Apple plist metadata appended after the email content.
    private func stripEmlxWrapper(_ raw: String) -> String {
        // First line is a decimal byte count — skip it
        guard let firstNewline = raw.firstIndex(of: "\n") else { return raw }
        let firstLine = raw[raw.startIndex..<firstNewline].trimmingCharacters(in: .whitespaces)
        guard firstLine.allSatisfy(\.isNumber) else { return raw }

        var content = String(raw[raw.index(after: firstNewline)...])

        // Remove Apple plist metadata appended after email content
        if let plistRange = content.range(of: "<?xml", options: .backwards) {
            content = String(content[content.startIndex..<plistRange.lowerBound])
        }

        return content
    }

    /// Parse a raw email string directly (used by MboxParser to avoid temp file I/O).
    func parseRawEmail(_ raw: String, filePath: String) throws -> ParsedEmail {
        let (headerSection, bodySection) = splitHeaderAndBody(raw)
        let headers = parseHeaders(headerSection)

        let from = extractAddresses(from: headers, key: "from")
        let to = extractAddresses(from: headers, key: "to")
        let cc = extractAddresses(from: headers, key: "cc")
        let subject = MIMEHeaderParser.decodeRFC2047(headers["subject"]?.trimmed ?? "")
        let date = headers["date"].flatMap { MIMEHeaderParser.parseDate($0) }

        let bodyPlainText = extractPlainTextBody(bodySection, headers: headers)

        return ParsedEmail(
            filePath: filePath,
            from: from,
            to: to,
            cc: cc,
            subject: subject,
            date: date,
            bodyPlainText: bodyPlainText,
            rawHeaders: headers
        )
    }

    /// Split the raw email text into header section and body section.
    /// Headers and body are separated by the first empty line (CRLFCRLF or LFLF).
    private func splitHeaderAndBody(_ raw: String) -> (headers: String, body: String) {
        // Normalize line endings
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")

        // Find first double newline
        if let range = normalized.range(of: "\n\n") {
            let headers = String(normalized[normalized.startIndex..<range.lowerBound])
            let body = String(normalized[range.upperBound...])
            return (headers, body)
        }

        // No body found, entire content is headers
        return (normalized, "")
    }

    /// Parse header section into key-value pairs.
    /// Handles folded headers (continuation lines starting with whitespace).
    private func parseHeaders(_ headerSection: String) -> [String: String] {
        var headers: [String: String] = [:]
        var currentKey: String?
        var currentValue: String = ""

        for line in headerSection.split(separator: "\n", omittingEmptySubsequences: false) {
            let lineStr = String(line)

            // Continuation line (starts with whitespace)
            if lineStr.hasPrefix(" ") || lineStr.hasPrefix("\t") {
                if currentKey != nil {
                    currentValue += " " + lineStr.trimmed
                }
                continue
            }

            // Save previous header
            if let key = currentKey {
                headers[key.lowercased()] = currentValue.trimmed
            }

            // Parse new header line
            if let colonIndex = lineStr.firstIndex(of: ":") {
                currentKey = String(lineStr[lineStr.startIndex..<colonIndex]).trimmed
                currentValue = String(lineStr[lineStr.index(after: colonIndex)...]).trimmed
            } else {
                currentKey = nil
                currentValue = ""
            }
        }

        // Save last header
        if let key = currentKey {
            headers[key.lowercased()] = currentValue.trimmed
        }

        return headers
    }

    private func extractAddresses(from headers: [String: String], key: String) -> [EmailAddress] {
        guard let value = headers[key] else { return [] }
        return MIMEHeaderParser.parseAddressList(value)
    }

    /// Extract plain text body from the body section.
    /// Handles simple text bodies, HTML-only bodies and MIME multipart.
    private func extractPlainTextBody(_ body: String, headers: [String: String]) -> String? {
        let contentType = headers["content-type"] ?? "text/plain"
        let lowerType = contentType.lowercased()

        // Check if this is a multipart message
        if lowerType.contains("multipart") {
            return extractFromMultipart(body, contentType: contentType)
        }

        // Check transfer encoding
        let encoding = headers["content-transfer-encoding"]?.lowercased().trimmed ?? ""
        let decoded = decodeBody(body, encoding: encoding, charset: Self.charsetEncoding(from: contentType))
        if lowerType.hasPrefix("text/html") {
            return Self.htmlToPlainText(decoded).nilIfBlank
        }
        return decoded.nilIfBlank
    }

    /// Extract the best text part from a MIME multipart body.
    /// Prefers text/plain; falls back to text/html converted to plain text.
    /// Skips the preamble/epilogue and attachments.
    private func extractFromMultipart(_ body: String, contentType: String) -> String? {
        guard let boundary = extractBoundary(from: contentType) else {
            return body.nilIfBlank
        }

        var htmlFallback: String?

        for part in Self.splitMultipart(body, boundary: boundary) {
            let (partHeaders, partBody) = splitPartHeaderAndBody(part)
            // Keep the original case: boundaries are case-sensitive.
            let rawPartType = partHeaders["content-type"] ?? "text/plain"
            let partType = rawPartType.lowercased()
            let disposition = partHeaders["content-disposition"]?.lowercased() ?? ""

            if disposition.hasPrefix("attachment") { continue }

            // Recurse into nested multipart (e.g. multipart/alternative inside multipart/mixed)
            if partType.hasPrefix("multipart") {
                if let result = extractFromMultipart(partBody, contentType: rawPartType) {
                    return result
                }
                continue
            }

            let encoding = partHeaders["content-transfer-encoding"]?.lowercased().trimmed ?? ""
            let charset = Self.charsetEncoding(from: rawPartType)

            if partType.hasPrefix("text/plain") {
                if let text = decodeBody(partBody, encoding: encoding, charset: charset).nilIfBlank {
                    return text
                }
            } else if partType.hasPrefix("text/html"), htmlFallback == nil {
                htmlFallback = Self.htmlToPlainText(
                    decodeBody(partBody, encoding: encoding, charset: charset)
                ).nilIfBlank
            }
        }

        return htmlFallback
    }

    /// Split a multipart body into its parts, dropping the preamble (text before the
    /// first boundary) and the epilogue (text after the closing boundary).
    static func splitMultipart(_ body: String, boundary: String) -> [String] {
        let delimiter = "--" + boundary
        let closing = delimiter + "--"
        var parts: [String] = []
        var current: [Substring]? = nil // nil while still in the preamble

        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine == closing {
                if let current { parts.append(current.joined(separator: "\n")) }
                return parts
            }
            if trimmedLine == delimiter {
                if let current { parts.append(current.joined(separator: "\n")) }
                current = []
                continue
            }
            current?.append(line)
        }

        // Unterminated multipart: keep what we have
        if let current, !current.isEmpty {
            parts.append(current.joined(separator: "\n"))
        }
        return parts
    }

    private func splitPartHeaderAndBody(_ part: String) -> (headers: [String: String], body: String) {
        // A part that starts with a blank line has no headers
        if part.hasPrefix("\n") {
            return ([:], String(part.dropFirst()))
        }
        if let range = part.range(of: "\n\n") {
            let headerStr = String(part[part.startIndex..<range.lowerBound])
            let bodyStr = String(part[range.upperBound...])
            return (parseHeaders(headerStr), bodyStr)
        }
        return (parseHeaders(part), "")
    }

    private func extractBoundary(from contentType: String) -> String? {
        // Look for boundary="..." or boundary=...
        let lower = contentType.lowercased()
        guard let boundaryRange = lower.range(of: "boundary=") else { return nil }
        var remaining = String(contentType[boundaryRange.upperBound...]).trimmed
        if remaining.hasPrefix("\"") {
            remaining.removeFirst()
            if let endQuote = remaining.firstIndex(of: "\"") {
                return String(remaining[remaining.startIndex..<endQuote])
            }
        }
        // No quotes: take until semicolon or end
        if let semicolon = remaining.firstIndex(of: ";") {
            return String(remaining[remaining.startIndex..<semicolon]).trimmed
        }
        return remaining.trimmed
    }

    private func decodeBody(_ body: String, encoding: String, charset: String.Encoding) -> String {
        switch encoding {
        case "quoted-printable":
            return Self.decodeBytes(Self.decodeQuotedPrintable(body), charset: charset)
        case "base64":
            let cleaned = body.filter { !$0.isWhitespace }
            guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
                return body
            }
            return Self.decodeBytes([UInt8](data), charset: charset)
        default:
            return body
        }
    }

    /// Decode bytes using the declared charset, falling back to UTF-8 and then Latin-1.
    static func decodeBytes(_ bytes: [UInt8], charset: String.Encoding) -> String {
        if let s = String(bytes: bytes, encoding: charset) { return s }
        if let s = String(bytes: bytes, encoding: .utf8) { return s }
        return String(bytes: bytes, encoding: .isoLatin1) ?? ""
    }

    /// Read the `charset=` parameter of a Content-Type header. Defaults to UTF-8.
    static func charsetEncoding(from contentType: String) -> String.Encoding {
        guard let range = contentType.range(of: "charset=", options: .caseInsensitive) else {
            return .utf8
        }
        var value = String(contentType[range.upperBound...]).trimmed
        if let semicolon = value.firstIndex(of: ";") {
            value = String(value[value.startIndex..<semicolon])
        }
        value = value.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !value.isEmpty else { return .utf8 }
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(value as CFString)
        guard cfEncoding != kCFStringEncodingInvalidId else { return .utf8 }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }

    /// Decode quoted-printable text to raw bytes (RFC 2045).
    /// Works on bytes so multi-byte UTF-8 sequences like =C3=B6 decode correctly.
    static func decodeQuotedPrintable(_ text: String) -> [UInt8] {
        var output: [UInt8] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)

        for (lineIndex, lineSub) in lines.enumerated() {
            var line = Array(lineSub.utf8)
            // Trailing whitespace (and CR) is not significant in QP
            while let last = line.last, last == 0x20 || last == 0x09 || last == 0x0D {
                line.removeLast()
            }
            // Soft line break: line ending with =
            var isSoftBreak = false
            if line.last == UInt8(ascii: "=") {
                isSoftBreak = true
                line.removeLast()
            }

            var i = 0
            while i < line.count {
                if line[i] == UInt8(ascii: "="), i + 2 < line.count,
                   let high = hexValue(line[i + 1]), let low = hexValue(line[i + 2]) {
                    output.append(high << 4 | low)
                    i += 3
                } else {
                    output.append(line[i])
                    i += 1
                }
            }

            if !isSoftBreak && lineIndex < lines.count - 1 {
                output.append(0x0A)
            }
        }

        return output
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
        default: return nil
        }
    }

    /// Convert an HTML body to plain text, keeping line structure so that
    /// signature detection still works on HTML-only emails.
    static func htmlToPlainText(_ html: String) -> String {
        var text = html
        // Drop invisible content
        text = text.replacingOccurrences(
            of: #"(?is)<(style|script|head|title)\b.*?</\1\s*>"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: #"(?s)<!--.*?-->"#, with: "", options: .regularExpression)
        // Turn line-level elements into newlines
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"(?i)</(p|div|tr|li|h[1-6]|table|blockquote)\s*>"#,
            with: "\n",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: "\r", with: "")
        text = text.strippingHTMLTags

        var lines: [String] = []
        var blankRun = 0
        for line in text.components(separatedBy: "\n") {
            let collapsed = line
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
                .trimmed
            if collapsed.isEmpty {
                blankRun += 1
                if blankRun > 1 { continue }
            } else {
                blankRun = 0
            }
            lines.append(collapsed)
        }
        return lines.joined(separator: "\n").trimmed
    }
}
