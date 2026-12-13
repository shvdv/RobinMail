import Foundation

/// Exports contacts to CSV format.
enum CSVExporter {
    enum Preset: String {
        /// Plain CSV for contact apps (Google Contacts, Outlook, Apple Contacts, CRMs).
        case standard = "Standard"
        /// CSV tuned for opening directly in Excel: phone numbers stay text
        /// (keeping the leading +) and values that Excel would run as a formula are neutralised.
        case excel = "Excel"
    }

    /// Byte order mark so Excel reads the file as UTF-8 (accented names stay intact).
    static let utf8BOM = "\u{FEFF}"

    static func export(contacts: [Contact], preset: Preset, to url: URL) throws {
        let csv = makeCSV(contacts: contacts, preset: preset)
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Builds the CSV text, including the UTF-8 byte order mark.
    /// Rows end with CRLF, as RFC 4180 and Excel expect.
    static func makeCSV(contacts: [Contact], preset: Preset) -> String {
        let maxPhones = max(1, contacts.map(\.phoneNumbers.count).max() ?? 0)
        var lines: [String] = [headers(maxPhones: maxPhones).map { escapeCSV($0) }.joined(separator: ",")]

        for contact in contacts {
            let text = [
                contact.email,
                contact.firstName,
                contact.lastName,
                contact.company,
                contact.title,
                contact.domain,
                contact.tags.joined(separator: "; "),
                contact.linkedInURL,
            ].map { cell(textValue: $0, preset: preset) }

            let phones = (0..<maxPhones).map { i in
                cell(phone: i < contact.phoneNumbers.count ? contact.phoneNumbers[i] : "", preset: preset)
            }
            lines.append((text + phones).joined(separator: ","))
        }

        return utf8BOM + lines.joined(separator: "\r\n") + "\r\n"
    }

    static func copyAsTable(contacts: [Contact]) -> String {
        let maxPhones = max(1, contacts.map(\.phoneNumbers.count).max() ?? 0)
        var lines: [String] = [headers(maxPhones: maxPhones).joined(separator: "\t")]
        for contact in contacts {
            var row = [contact.email, contact.firstName, contact.lastName, contact.company, contact.title, contact.domain, contact.tags.joined(separator: ", "), contact.linkedInURL].map(Self.sanitizeForTable)
            for i in 0..<maxPhones {
                row.append(i < contact.phoneNumbers.count ? contact.phoneNumbers[i] : "")
            }
            lines.append(row.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Cells

    private static func headers(maxPhones: Int) -> [String] {
        ["Email", "First Name", "Last Name", "Company", "Title", "Domain", "Tags", "LinkedIn"]
            + (1...maxPhones).map { "Phone \($0)" }
    }

    private static func cell(textValue value: String, preset: Preset) -> String {
        switch preset {
        case .standard:
            return escapeCSV(value)
        case .excel:
            // A leading = + - @ (or tab/CR) makes Excel evaluate the cell as a formula.
            // A leading apostrophe stops that, as OWASP recommends for spreadsheet exports.
            if let first = value.first, "=+-@\t\r".contains(first) {
                return escapeCSV("'" + value)
            }
            return escapeCSV(value)
        }
    }

    private static func cell(phone value: String, preset: Preset) -> String {
        guard preset == .excel, !value.isEmpty else { return escapeCSV(value) }
        // Phones are normalised to digits with an optional leading +.
        // Excel would read "+31612345678" as the number 31612345678, so write it
        // as a text formula that shows exactly the stored number.
        let digitsOnly = value.allSatisfy { $0.isASCII && ($0.isNumber || $0 == "+") }
        guard digitsOnly else { return cell(textValue: value, preset: preset) }
        return escapeCSV("=\"\(value)\"")
    }

    static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    /// Tabs and line breaks inside a value would break the pasted table's columns.
    private static func sanitizeForTable(_ value: String) -> String {
        value.replacingOccurrences(of: #"[\t\r\n]+"#, with: " ", options: .regularExpression)
    }
}
