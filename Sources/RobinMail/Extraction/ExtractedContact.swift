import Foundation

struct ExtractedContact: Sendable {
    let email: String
    let firstName: String?
    let lastName: String?
    let company: String?
    let title: String?
    let domain: String
    let sourceFile: String
    let evidence: [FieldEvidence]
    let confidenceName: ConfidenceScore
    let confidenceCompany: ConfidenceScore
    let emailDate: Date?
    let linkedInURL: String?
    let phoneNumbers: [String]?
    let emailSubject: String?

    init(
        email: String,
        firstName: String? = nil,
        lastName: String? = nil,
        company: String? = nil,
        title: String? = nil,
        domain: String,
        sourceFile: String,
        evidence: [FieldEvidence] = [],
        confidenceName: ConfidenceScore = .none,
        confidenceCompany: ConfidenceScore = .none,
        emailDate: Date? = nil,
        linkedInURL: String? = nil,
        phoneNumbers: [String]? = nil,
        emailSubject: String? = nil
    ) {
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
        self.company = company
        self.title = title
        self.domain = domain
        self.sourceFile = sourceFile
        self.evidence = evidence
        self.confidenceName = confidenceName
        self.confidenceCompany = confidenceCompany
        self.emailDate = emailDate
        self.linkedInURL = linkedInURL
        self.phoneNumbers = phoneNumbers
        self.emailSubject = emailSubject
    }

    /// Return a copy with the email subject set.
    func withSubject(_ subject: String?) -> ExtractedContact {
        ExtractedContact(
            email: email, firstName: firstName, lastName: lastName,
            company: company, title: title, domain: domain,
            sourceFile: sourceFile, evidence: evidence,
            confidenceName: confidenceName, confidenceCompany: confidenceCompany,
            emailDate: emailDate, linkedInURL: linkedInURL,
            phoneNumbers: phoneNumbers, emailSubject: subject
        )
    }
}
