import Foundation

/// Infers company name from email domain.
/// Skips free email providers (gmail, outlook, etc.)
enum DomainCompanyInferrer {
    static func enrich(_ contact: ExtractedContact) -> ExtractedContact {
        // If contact already has a company, keep it
        if contact.company != nil && !contact.company!.isEmpty {
            return contact
        }

        let domain = contact.domain.lowercased()
        guard !RegexPatterns.freeEmailProviders.contains(domain) else {
            return contact
        }

        let inferred = inferCompany(from: domain)
        guard !inferred.isEmpty else { return contact }

        var evidence = contact.evidence
        evidence.append(FieldEvidence(
            fieldName: "company",
            value: inferred,
            source: .domainInference,
            rawText: domain,
            sourceFile: contact.sourceFile
        ))

        return ExtractedContact(
            email: contact.email,
            firstName: contact.firstName,
            lastName: contact.lastName,
            company: inferred,
            title: contact.title,
            domain: contact.domain,
            sourceFile: contact.sourceFile,
            evidence: evidence,
            confidenceName: contact.confidenceName,
            confidenceCompany: .low,
            emailDate: contact.emailDate,
            linkedInURL: contact.linkedInURL,
            phoneNumbers: contact.phoneNumbers,
            emailSubject: contact.emailSubject
        )
    }

    /// Second-level labels used under country TLDs, e.g. "co" in "acme.co.uk".
    private static let countrySecondLevels: Set<String> = [
        "co", "com", "net", "org", "ac", "gov", "edu", "or", "ne", "go", "ltd", "plc", "nhs",
    ]

    /// "acme.com" → "Acme", "my-company.co.uk" → "My Company", "mail.acme.com" → "Acme"
    static func inferCompany(from domain: String) -> String {
        let parts = domain.lowercased().split(separator: ".").map(String.init)
        guard !parts.isEmpty else { return "" }

        // Use the registrable name, not a subdomain: "mail.acme.com" → "acme",
        // "eu.acme.co.uk" → "acme".
        var index = max(0, parts.count - 2)
        if parts.count >= 3, parts[parts.count - 1].count == 2,
           countrySecondLevels.contains(parts[parts.count - 2]) {
            index = parts.count - 3
        }
        let domainName = parts[index]

        // Split on hyphens and capitalize
        let words = domainName.split(separator: "-").map { String($0).capitalizingFirst() }
        return words.joined(separator: " ")
    }
}
