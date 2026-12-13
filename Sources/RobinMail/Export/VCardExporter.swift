import Foundation

/// Exports contacts to vCard 3.0 format (.vcf) for import into Apple Contacts and other apps.
enum VCardExporter {
    static func export(contacts: [Contact], to url: URL) throws {
        let vcards = contacts.map { makeVCard($0) }
        let output = vcards.joined(separator: "\n")
        try output.write(to: url, atomically: true, encoding: .utf8)
    }

    static func makeVCard(_ contact: Contact) -> String {
        var lines: [String] = []
        lines.append("BEGIN:VCARD")
        lines.append("VERSION:3.0")

        let fn = contact.fullName.isEmpty ? contact.email : contact.fullName
        lines.append("FN:\(escapeVCard(fn))")
        lines.append("N:\(escapeVCard(contact.lastName));\(escapeVCard(contact.firstName));;;")
        lines.append("EMAIL;TYPE=INTERNET:\(contact.email)")

        if !contact.company.isEmpty {
            lines.append("ORG:\(escapeVCard(contact.company))")
        }
        if !contact.title.isEmpty {
            lines.append("TITLE:\(escapeVCard(contact.title))")
        }
        if !contact.linkedInURL.isEmpty {
            lines.append("URL;TYPE=LINKEDIN:\(contact.linkedInURL)")
        }
        for phone in contact.phoneNumbers {
            lines.append("TEL;TYPE=VOICE:\(escapeVCard(phone))")
        }
        if !contact.tags.isEmpty {
            lines.append("NOTE:\(escapeVCard(contact.tags.joined(separator: ", ")))")
        }

        lines.append("END:VCARD")
        return lines.joined(separator: "\r\n")
    }

    private static func escapeVCard(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
