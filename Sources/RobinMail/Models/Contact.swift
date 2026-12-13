import Foundation

struct Contact: Identifiable, Hashable, Sendable, Codable {
    let id: UUID
    var email: String
    var firstName: String
    var lastName: String
    var company: String
    var domain: String
    var title: String
    var sourceFiles: Set<String>
    var firstSeenDate: Date
    var lastSeenDate: Date
    var confidenceName: ConfidenceScore
    var confidenceCompany: ConfidenceScore
    var tags: [String]
    var notes: String
    var evidence: [FieldEvidence]
    var linkedInURL: String
    var phoneNumbers: [String]
    /// Maps source file paths to their email subject lines.
    var sourceSubjects: [String: String]
    /// Number of emails this contact appeared in (cached from sourceFiles.count for sort performance).
    var emailFrequency: Int = 0
    /// Whether the user has manually edited this contact's fields.
    /// When true, re-imports will not overwrite name/company.
    var userEdited: Bool = false

    // MARK: - Codable (backwards-compatible)

    enum CodingKeys: String, CodingKey {
        case id, email, firstName, lastName, company, domain, title
        case sourceFiles, firstSeenDate, lastSeenDate
        case confidenceName, confidenceCompany
        case tags, notes, evidence, linkedInURL, phoneNumbers, sourceSubjects, userEdited
    }

    init(id: UUID, email: String, firstName: String, lastName: String,
         company: String, domain: String, title: String,
         sourceFiles: Set<String>, firstSeenDate: Date, lastSeenDate: Date,
         confidenceName: ConfidenceScore, confidenceCompany: ConfidenceScore,
         tags: [String], notes: String, evidence: [FieldEvidence],
         linkedInURL: String, phoneNumbers: [String] = [],
         sourceSubjects: [String: String] = [:], userEdited: Bool = false)
    {
        self.id = id
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
        self.company = company
        self.domain = domain
        self.title = title
        self.sourceFiles = sourceFiles
        self.firstSeenDate = firstSeenDate
        self.lastSeenDate = lastSeenDate
        self.confidenceName = confidenceName
        self.confidenceCompany = confidenceCompany
        self.tags = tags
        self.notes = notes
        self.evidence = evidence
        self.linkedInURL = linkedInURL
        self.phoneNumbers = phoneNumbers
        self.sourceSubjects = sourceSubjects
        self.emailFrequency = sourceFiles.count
        self.userEdited = userEdited
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        email = try c.decode(String.self, forKey: .email)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = try c.decode(String.self, forKey: .lastName)
        company = try c.decode(String.self, forKey: .company)
        domain = try c.decode(String.self, forKey: .domain)
        title = try c.decode(String.self, forKey: .title)
        sourceFiles = try c.decode(Set<String>.self, forKey: .sourceFiles)
        firstSeenDate = try c.decode(Date.self, forKey: .firstSeenDate)
        lastSeenDate = try c.decode(Date.self, forKey: .lastSeenDate)
        confidenceName = try c.decode(ConfidenceScore.self, forKey: .confidenceName)
        confidenceCompany = try c.decode(ConfidenceScore.self, forKey: .confidenceCompany)
        tags = try c.decode([String].self, forKey: .tags)
        notes = try c.decode(String.self, forKey: .notes)
        evidence = try c.decode([FieldEvidence].self, forKey: .evidence)
        linkedInURL = try c.decode(String.self, forKey: .linkedInURL)
        phoneNumbers = try c.decodeIfPresent([String].self, forKey: .phoneNumbers) ?? []
        sourceSubjects = try c.decodeIfPresent([String: String].self, forKey: .sourceSubjects) ?? [:]
        emailFrequency = sourceFiles.count
        userEdited = try c.decodeIfPresent(Bool.self, forKey: .userEdited) ?? false
    }

    var fullName: String {
        [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    var isPersonalEmail: Bool {
        RegexPatterns.freeEmailProviders.contains(domain.lowercased())
    }

    /// Completely missing name (no first name and no last name).
    var isMissingName: Bool {
        firstName.isEmpty && lastName.isEmpty
    }

    /// Incomplete name: either fully missing, or only first name, or only last name.
    var hasIncompleteName: Bool {
        firstName.isEmpty || lastName.isEmpty
    }

    var isMissingCompany: Bool {
        company.isEmpty
    }

    var hasLinkedIn: Bool {
        !linkedInURL.isEmpty
    }

    var hasPhoneNumbers: Bool {
        !phoneNumbers.isEmpty
    }

    /// Joined tags string for sortable table column.
    var tagsJoined: String {
        tags.sorted().joined(separator: ", ")
    }

    mutating func merge(with other: Contact) {
        // If user manually edited this contact, preserve their changes
        // and only update metadata (source files, dates, evidence, tags).
        if !userEdited {
            // Prefer full first names over initials, even from lower-confidence sources
            let selfHasInitial = NameParser.isInitial(firstName)
            let otherHasInitial = NameParser.isInitial(other.firstName)

            if selfHasInitial && !otherHasInitial && !other.firstName.isEmpty {
                firstName = other.firstName
                if !other.lastName.isEmpty {
                    lastName = other.lastName
                }
                confidenceName = ConfidenceScore.higherOf(confidenceName, other.confidenceName)
            } else if !selfHasInitial && otherHasInitial {
                confidenceName = ConfidenceScore.higherOf(confidenceName, other.confidenceName)
            } else if other.confidenceName.numericValue > confidenceName.numericValue {
                firstName = other.firstName
                lastName = other.lastName
                confidenceName = other.confidenceName
            }
            if other.confidenceCompany.numericValue > confidenceCompany.numericValue {
                company = other.company
                confidenceCompany = other.confidenceCompany
            }
            if other.title.count > title.count {
                title = other.title
            }
        }
        sourceFiles.formUnion(other.sourceFiles)
        emailFrequency = sourceFiles.count
        sourceSubjects.merge(other.sourceSubjects) { existing, _ in existing }
        if other.firstSeenDate < firstSeenDate {
            firstSeenDate = other.firstSeenDate
        }
        if other.lastSeenDate > lastSeenDate {
            lastSeenDate = other.lastSeenDate
        }
        // Only add evidence we don't have yet. Re-importing the same emails (or a
        // folder-monitor rescan of a growing mbox) would otherwise duplicate every
        // record each time, growing contacts.json without bound.
        var knownEvidence = Set(evidence)
        for record in other.evidence where knownEvidence.insert(record).inserted {
            evidence.append(record)
        }
        // Keep existing tag order; add new tags at the end
        for tag in other.tags where !tags.contains(tag) {
            tags.append(tag)
        }
        if linkedInURL.isEmpty && !other.linkedInURL.isEmpty {
            linkedInURL = other.linkedInURL
        }
        // Merge phone numbers (union, no duplicates)
        let existingPhones = Set(phoneNumbers)
        for phone in other.phoneNumbers where !existingPhones.contains(phone) {
            phoneNumbers.append(phone)
        }
    }
}
