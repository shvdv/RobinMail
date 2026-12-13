import Foundation

/// Extracts contacts from structured form data found in email bodies.
/// Detects patterns like:
///   First Name: Thomas
///   Last Name: van Dam
///   E-Mail: thomas@example.com
///   Company: Acme Inc
enum BodyContactExtractor {
    /// Extract contacts from structured form data in the email body.
    static func extract(from body: String, sourceFile: String, emailDate: Date?) -> [ExtractedContact] {
        let lines = body.components(separatedBy: "\n").map { $0.trimmed }

        var results: [ExtractedContact] = []

        // Scan for email addresses in labeled fields
        let emailFields = findLabeledEmails(in: lines)

        for emailField in emailFields {
            guard MIMEHeaderParser.isValidEmail(emailField.email) else { continue }

            // Search nearby lines for structured data
            let context = extractContextAroundEmail(lines: lines, emailLineIndex: emailField.lineIndex)
            let domain = emailField.email.split(separator: "@").last.map { String($0).lowercased() } ?? ""

            var evidence: [FieldEvidence] = []

            if let name = context.firstName ?? context.lastName {
                evidence.append(FieldEvidence(
                    fieldName: "name",
                    value: [context.firstName, context.lastName].compactMap { $0 }.joined(separator: " "),
                    source: .signatureBlock,
                    rawText: "Body form data",
                    sourceFile: sourceFile
                ))
                _ = name // suppress unused warning
            }

            if let company = context.company {
                evidence.append(FieldEvidence(
                    fieldName: "company",
                    value: company,
                    source: .signatureBlock,
                    rawText: "Body form data",
                    sourceFile: sourceFile
                ))
            }

            let hasName = context.firstName != nil || context.lastName != nil

            results.append(ExtractedContact(
                email: emailField.email.lowercased(),
                firstName: context.firstName,
                lastName: context.lastName,
                company: context.company,
                title: context.title,
                domain: domain,
                sourceFile: sourceFile,
                evidence: evidence,
                confidenceName: hasName ? .high : .none,
                confidenceCompany: context.company != nil ? .high : .none,
                emailDate: emailDate
            ))
        }

        return results
    }

    // MARK: - Private

    private struct LabeledEmail {
        let email: String
        let lineIndex: Int
    }

    private struct FormContext {
        var firstName: String?
        var lastName: String?
        var company: String?
        var title: String?
    }

    /// Find email addresses that appear in labeled fields like "E-Mail: x@y.com" or "Email: x@y.com".
    private static func findLabeledEmails(in lines: [String]) -> [LabeledEmail] {
        let emailLabelPattern = #"(?i)^(?:e-?mail|email\s*address)\s*:\s*"#
        var results: [LabeledEmail] = []

        for (index, line) in lines.enumerated() {
            if line.matchesRegex(emailLabelPattern) {
                let emails = line.extractMatches(pattern: RegexPatterns.emailPattern)
                for email in emails {
                    results.append(LabeledEmail(email: email, lineIndex: index))
                }
            }
        }

        return results
    }

    /// Look at nearby lines (within a window around the email line) for labeled fields.
    private static func extractContextAroundEmail(lines: [String], emailLineIndex: Int) -> FormContext {
        var context = FormContext()

        // Search within 10 lines before and after the email field
        let start = max(0, emailLineIndex - 10)
        let end = min(lines.count - 1, emailLineIndex + 10)

        for i in start...end {
            let line = lines[i]

            if let value = extractLabeledValue(line, labels: ["first name", "first_name", "firstname", "vorname", "prénom"]) {
                context.firstName = value
            }
            if let value = extractLabeledValue(line, labels: ["last name", "last_name", "lastname", "surname", "family name", "nachname", "nom"]) {
                context.lastName = value
            }
            if let value = extractLabeledValue(line, labels: ["company", "organisation", "organization", "firma", "unternehmen", "entreprise", "bedrijf"]) {
                context.company = value
            }
            if let value = extractLabeledValue(line, labels: ["title", "job title", "position", "function", "rolle", "functie"]) {
                context.title = value
            }

            // Also handle "Name: First Last" (combined name field)
            if context.firstName == nil && context.lastName == nil {
                if let value = extractLabeledValue(line, labels: ["name", "full name"]) {
                    // Don't match if this is actually a first/last/company name label
                    let lower = line.lowercased()
                    if !lower.hasPrefix("first") && !lower.hasPrefix("last") && !lower.hasPrefix("company") {
                        let parsed = NameParser.parseDisplayName(value)
                        if !parsed.firstName.isEmpty {
                            context.firstName = parsed.firstName
                        }
                        if !parsed.lastName.isEmpty {
                            context.lastName = parsed.lastName
                        }
                    }
                }
            }
        }

        return context
    }

    /// Extract the value from a "Label: Value" line.
    private static func extractLabeledValue(_ line: String, labels: [String]) -> String? {
        let lower = line.lowercased()
        for label in labels {
            let prefix = label + ":"
            if lower.hasPrefix(prefix) {
                let value = String(line.dropFirst(prefix.count)).trimmed.strippingHTMLTags
                return value.isEmpty ? nil : value
            }
            // Also check with spaces around colon
            let prefixSpaced = label + " :"
            if lower.hasPrefix(prefixSpaced) {
                let value = String(line.dropFirst(prefixSpaced.count)).trimmed.strippingHTMLTags
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }
}
