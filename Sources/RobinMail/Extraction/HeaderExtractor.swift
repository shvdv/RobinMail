import Foundation

/// Extracts contacts from email headers (From, To, CC).
enum HeaderExtractor {
    static func extract(from email: ParsedEmail) -> [ExtractedContact] {
        var contacts: [ExtractedContact] = []

        for addr in email.from {
            if let contact = extractContact(from: addr, source: .fromHeader, sourceFile: email.filePath, emailDate: email.date) {
                contacts.append(contact)
            }
        }
        for addr in email.to {
            if let contact = extractContact(from: addr, source: .toHeader, sourceFile: email.filePath, emailDate: email.date) {
                contacts.append(contact)
            }
        }
        for addr in email.cc {
            if let contact = extractContact(from: addr, source: .ccHeader, sourceFile: email.filePath, emailDate: email.date) {
                contacts.append(contact)
            }
        }

        return contacts
    }

    private static func extractContact(
        from addr: EmailAddress,
        source: EvidenceSource,
        sourceFile: String,
        emailDate: Date?
    ) -> ExtractedContact? {
        guard MIMEHeaderParser.isValidEmail(addr.address) else { return nil }

        let (parsedName, nameConfidence) = NameParser.parse(displayName: addr.displayName, email: addr.address)

        var evidence: [FieldEvidence] = []

        if !parsedName.firstName.isEmpty || !parsedName.lastName.isEmpty {
            let evidenceSource: EvidenceSource = addr.displayName != nil ? source : .emailLocalPart
            evidence.append(FieldEvidence(
                fieldName: "name",
                value: [parsedName.firstName, parsedName.lastName].filter { !$0.isEmpty }.joined(separator: " "),
                source: evidenceSource,
                rawText: addr.displayName ?? addr.address,
                sourceFile: sourceFile
            ))
        }

        return ExtractedContact(
            email: addr.address.lowercased(),
            firstName: parsedName.firstName.isEmpty ? nil : parsedName.firstName,
            lastName: parsedName.lastName.isEmpty ? nil : parsedName.lastName,
            company: nil,
            title: parsedName.title,
            domain: addr.domain,
            sourceFile: sourceFile,
            evidence: evidence,
            confidenceName: nameConfidence,
            confidenceCompany: .none,
            emailDate: emailDate
        )
    }
}
