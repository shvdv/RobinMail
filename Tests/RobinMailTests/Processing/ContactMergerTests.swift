import Testing
import Foundation
@testable import RobinMail

struct ContactMergerTests {

    private func makeExtracted(
        email: String,
        firstName: String? = nil,
        lastName: String? = nil,
        company: String? = nil,
        confidenceName: ConfidenceScore = .medium,
        confidenceCompany: ConfidenceScore = .medium,
        sourceFile: String = "test.eml",
        phoneNumbers: [String]? = nil,
        linkedInURL: String? = nil
    ) -> ExtractedContact {
        ExtractedContact(
            email: email,
            firstName: firstName,
            lastName: lastName,
            company: company,
            title: nil,
            domain: email.components(separatedBy: "@").last ?? "",
            sourceFile: sourceFile,
            evidence: [
                FieldEvidence(
                    fieldName: "name",
                    value: "\(firstName ?? "") \(lastName ?? "")",
                    source: .fromHeader,
                    rawText: email,
                    sourceFile: sourceFile
                )
            ],
            confidenceName: confidenceName,
            confidenceCompany: confidenceCompany,
            emailDate: Date(),
            linkedInURL: linkedInURL,
            phoneNumbers: phoneNumbers
        )
    }

    @Test("Single contact merges correctly")
    func singleContact() {
        let contacts = [makeExtracted(email: "alice@acme.com", firstName: "Alice", lastName: "Smith")]
        let (merged, domains) = ContactMerger.merge(contacts)

        #expect(merged.count == 1)
        #expect(merged.first?.email == "alice@acme.com")
        #expect(merged.first?.firstName == "Alice")
        #expect(domains.count == 1)
        #expect(domains.first?.domain == "acme.com")
    }

    @Test("Duplicate emails are merged into one contact")
    func duplicateEmailsMerge() {
        let contacts = [
            makeExtracted(email: "alice@acme.com", firstName: "Alice", sourceFile: "file1.eml"),
            makeExtracted(email: "alice@acme.com", firstName: "Alice", lastName: "Smith", sourceFile: "file2.eml"),
        ]
        let (merged, _) = ContactMerger.merge(contacts)

        #expect(merged.count == 1)
        #expect(merged.first?.sourceFiles.count == 2)
    }

    @Test("Higher confidence name wins during merge")
    func higherConfidenceNameWins() {
        let contacts = [
            makeExtracted(email: "bob@acme.com", firstName: "B", lastName: "", confidenceName: .low),
            makeExtracted(email: "bob@acme.com", firstName: "Bob", lastName: "Jones", confidenceName: .high),
        ]
        let (merged, _) = ContactMerger.merge(contacts)

        #expect(merged.count == 1)
        #expect(merged.first?.firstName == "Bob")
        #expect(merged.first?.lastName == "Jones")
    }

    @Test("Higher confidence company wins during merge")
    func higherConfidenceCompanyWins() {
        let contacts = [
            makeExtracted(email: "carol@acme.com", company: "acme.com", confidenceCompany: .low),
            makeExtracted(email: "carol@acme.com", company: "Acme Corporation", confidenceCompany: .high),
        ]
        let (merged, _) = ContactMerger.merge(contacts)

        #expect(merged.count == 1)
        #expect(merged.first?.company == "Acme Corporation")
    }

    @Test("Domain records count contacts correctly")
    func domainRecordCounting() {
        let contacts = [
            makeExtracted(email: "alice@acme.com", firstName: "Alice"),
            makeExtracted(email: "bob@acme.com", firstName: "Bob"),
            makeExtracted(email: "carol@other.com", firstName: "Carol"),
        ]
        let (_, domains) = ContactMerger.merge(contacts)

        let acme = domains.first { $0.domain == "acme.com" }
        let other = domains.first { $0.domain == "other.com" }
        #expect(acme?.contactCount == 2)
        #expect(other?.contactCount == 1)
    }

    @Test("Empty input returns empty output")
    func emptyInput() {
        let (contacts, domains) = ContactMerger.merge([])
        #expect(contacts.isEmpty)
        #expect(domains.isEmpty)
    }

    @Test("LinkedIn URL is preserved during merge")
    func linkedInPreserved() {
        let contacts = [
            makeExtracted(email: "frank@acme.com", firstName: "Frank", linkedInURL: nil),
            makeExtracted(email: "frank@acme.com", firstName: "Frank", linkedInURL: "https://linkedin.com/in/example-frank"),
        ]
        let (merged, _) = ContactMerger.merge(contacts)
        #expect(merged.first?.linkedInURL == "https://linkedin.com/in/example-frank")
    }

    @Test("Evidence is aggregated from all sources")
    func evidenceAggregation() {
        let contacts = [
            makeExtracted(email: "eve@acme.com", firstName: "Eve", sourceFile: "a.eml"),
            makeExtracted(email: "eve@acme.com", firstName: "Eve", sourceFile: "b.eml"),
        ]
        let (merged, _) = ContactMerger.merge(contacts)
        #expect(merged.first!.evidence.count >= 2)
    }
}
