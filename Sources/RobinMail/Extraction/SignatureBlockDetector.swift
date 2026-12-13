import Foundation

/// Detects the signature portion of an email body.
/// Looks for common delimiters: "--", "___", "Best regards,", etc.
enum SignatureBlockDetector {
    /// Detect the signature portion of an email body.
    /// Returns the substring identified as the signature, or nil.
    static func detectSignature(in body: String) -> String? {
        // Only look at the sender's own text. In replies and forwards the bottom of
        // the body is quoted mail from someone else, and its signature must not be
        // attributed to the sender.
        let lines = ownContentLines(of: body)
        guard lines.count > 2 else { return nil }

        // Search from the end backwards, looking for a signature delimiter
        // within the last 30 lines (signatures are typically at the bottom)
        let searchRange = max(0, lines.count - 30)

        for i in (searchRange..<lines.count).reversed() {
            let line = lines[i].trimmed.lowercased()

            for delimiter in RegexPatterns.signatureDelimiters {
                if line == delimiter || line.hasPrefix(delimiter) {
                    // Found a delimiter, take everything from here to the end
                    let sigLines = Array(lines[(i + 1)...])
                    let signature = sigLines.joined(separator: "\n").trimmed
                    if !signature.isEmpty {
                        return signature
                    }
                    // If lines after delimiter are empty, include the delimiter line
                    // and some context before it
                    break
                }
            }

            // Also detect "-- " (RFC 3676 sig delimiter) exactly
            if lines[i].trimmed == "--" || lines[i] == "-- " {
                let sigLines = Array(lines[(i + 1)...])
                let signature = sigLines.joined(separator: "\n").trimmed
                if !signature.isEmpty {
                    return signature
                }
            }
        }

        // Fallback: look for a block at the end that contains contact info patterns
        // (email, phone) within the last 10 lines
        let lastLines = Array(lines.suffix(10))
        let lastBlock = lastLines.joined(separator: "\n")
        let hasEmail = lastBlock.matchesRegex(RegexPatterns.emailPattern)
        let hasPhone = lastBlock.matchesRegex(RegexPatterns.phonePattern)

        if hasEmail || hasPhone {
            return lastBlock.trimmed
        }

        return nil
    }

    // MARK: - Quoted content

    /// Lines of the body written by the sender, i.e. everything before the first
    /// quoted reply, forwarded message, or inline Outlook-style header block.
    static func ownContentLines(of body: String) -> [String] {
        let lines = body.components(separatedBy: "\n")
        guard let cut = quotedContentStart(in: lines) else { return lines }
        return Array(lines[..<cut])
    }

    /// Index of the first line that starts quoted or forwarded content, if any.
    static func quotedContentStart(in lines: [String]) -> Int? {
        for (i, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = line.lowercased()

            if line.hasPrefix(">") { return i }

            if separatorMarkers.contains(where: { lower.contains($0) }) && line.count < 80 {
                return i
            }

            // "On Mon, 1 Jan 2024, Jane <jane@x.com> wrote:" and translations
            if replyMarkerSuffixes.contains(where: { lower.hasSuffix($0) }) && line.count < 200 {
                return i
            }

            // Outlook-style inline header block: "From: …" followed by "Sent:"/"To:"/…
            if inlineFromLabels.contains(where: { lower.hasPrefix($0) }) {
                let following = lines[(i + 1)..<min(lines.count, i + 5)]
                let hasHeaderLine = following.contains { next in
                    let n = next.trimmingCharacters(in: .whitespaces).lowercased()
                    return inlineFollowingLabels.contains(where: { n.hasPrefix($0) })
                }
                if hasHeaderLine { return i }
            }
        }
        return nil
    }

    private static let separatorMarkers = [
        "-----original message-----", "----- original message -----",
        "-----oorspronkelijk bericht-----", "-----ursprüngliche nachricht-----",
        "-----message d'origine-----",
        "begin forwarded message", "---------- forwarded message",
        "doorgestuurd bericht", "weitergeleitete nachricht", "message transféré",
    ]

    private static let replyMarkerSuffixes = [
        "wrote:", "schreef:", "schrieb:", "a écrit :", "a écrit:",
    ]

    private static let inlineFromLabels = ["from:", "van:", "von:", "de:", "de :"]

    private static let inlineFollowingLabels = [
        "sent:", "date:", "to:", "subject:", "cc:",
        "verzonden:", "datum:", "aan:", "onderwerp:",
        "gesendet:", "an:", "betreff:",
        "envoyé :", "envoyé:", "à :", "objet :",
    ]
}
