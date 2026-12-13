import Foundation

/// Merges extracted contacts by email address,
/// combining evidence and picking the highest-confidence values.
enum ContactMerger {
    static func merge(_ extracted: [ExtractedContact]) -> (contacts: [Contact], domains: [DomainRecord]) {
        // Group by lowercased email
        var grouped: [String: [ExtractedContact]] = [:]
        for contact in extracted {
            let key = contact.email.lowercased()
            grouped[key, default: []].append(contact)
        }

        let now = Date()
        var contacts: [Contact] = []
        var domainCounts: [String: (company: String, count: Int, lastSeen: Date)] = [:]

        for (email, group) in grouped {
            let merged = mergeGroup(email: email, group: group, now: now)
            contacts.append(merged)

            // Track domain aggregates
            let domain = merged.domain
            if !domain.isEmpty {
                var entry = domainCounts[domain] ?? (company: "", count: 0, lastSeen: now)
                entry.count += 1
                if !merged.company.isEmpty {
                    entry.company = merged.company
                }
                entry.lastSeen = max(entry.lastSeen, merged.lastSeenDate)
                domainCounts[domain] = entry
            }
        }

        // Sort contacts by last seen date (newest first)
        contacts.sort { $0.lastSeenDate > $1.lastSeenDate }

        // Build domain records
        let domains = domainCounts.map { (domain, info) in
            DomainRecord(
                id: UUID(),
                domain: domain,
                preferredCompany: info.company,
                contactCount: info.count,
                lastSeenDate: info.lastSeen
            )
        }.sorted { $0.contactCount > $1.contactCount }

        return (contacts, domains)
    }

    private static func mergeGroup(email: String, group: [ExtractedContact], now: Date) -> Contact {
        // Pick best values across all occurrences
        var bestFirstName = ""
        var bestLastName = ""
        var bestCompany = ""
        var bestTitle = ""
        var bestLinkedInURL = ""
        var allPhoneNumbers: [String] = []
        var seenPhones: Set<String> = []
        var bestNameConfidence = ConfidenceScore.none
        var bestCompanyConfidence = ConfidenceScore.none
        var allSourceFiles: Set<String> = []
        var allSourceSubjects: [String: String] = [:]
        var allEvidence: [FieldEvidence] = []
        let allTags: [String] = []

        // Track earliest and latest email dates
        var earliestDate: Date?
        var latestDate: Date?

        for contact in group {
            allSourceFiles.insert(contact.sourceFile)
            if let subject = contact.emailSubject {
                allSourceSubjects[contact.sourceFile] = subject
            }
            allEvidence.append(contentsOf: contact.evidence)

            if contact.confidenceName.numericValue > bestNameConfidence.numericValue {
                bestFirstName = contact.firstName ?? ""
                bestLastName = contact.lastName ?? ""
                bestNameConfidence = contact.confidenceName
            }

            if contact.confidenceCompany.numericValue > bestCompanyConfidence.numericValue {
                bestCompany = contact.company ?? ""
                bestCompanyConfidence = contact.confidenceCompany
            }

            if let t = contact.title, t.count > bestTitle.count {
                bestTitle = t
            }

            if bestLinkedInURL.isEmpty, let url = contact.linkedInURL, !url.isEmpty {
                bestLinkedInURL = url
            }

            if let phones = contact.phoneNumbers {
                for phone in phones where !seenPhones.contains(phone) {
                    seenPhones.insert(phone)
                    allPhoneNumbers.append(phone)
                }
            }

            // Track first/last seen from email dates
            if let emailDate = contact.emailDate {
                if let earliest = earliestDate {
                    earliestDate = min(earliest, emailDate)
                } else {
                    earliestDate = emailDate
                }
                if let latest = latestDate {
                    latestDate = max(latest, emailDate)
                } else {
                    latestDate = emailDate
                }
            }
        }

        let domain = group.first?.domain ?? ""

        return Contact(
            id: UUID(),
            email: email,
            firstName: bestFirstName,
            lastName: bestLastName,
            company: bestCompany,
            domain: domain,
            title: bestTitle,
            sourceFiles: allSourceFiles,
            firstSeenDate: earliestDate ?? now,
            lastSeenDate: latestDate ?? now,
            confidenceName: bestNameConfidence,
            confidenceCompany: bestCompanyConfidence,
            tags: allTags,
            notes: "",
            evidence: allEvidence,
            linkedInURL: bestLinkedInURL,
            phoneNumbers: allPhoneNumbers,
            sourceSubjects: allSourceSubjects
        )
    }
}
