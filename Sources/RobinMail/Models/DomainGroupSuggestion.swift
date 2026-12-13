import Foundation

/// A suggestion to group related domains under one company name.
struct DomainGroupSuggestion: Identifiable, Sendable {
    let id: UUID
    let baseName: String
    let suggestedCompany: String
    let domains: [String]
    let totalContacts: Int
}
