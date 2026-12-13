import Foundation

/// Reason two contacts were flagged as potential duplicates.
enum DuplicateMatchReason: Sendable, Hashable {
    case exactNameMatch
    case sameNameSameDomain
    case similarName(similarity: Double)
    case initialExpansionMatch
    case sameEmailLocalPart

    var label: String {
        switch self {
        case .exactNameMatch: "Exact name match"
        case .sameNameSameDomain: "Same name & domain"
        case .similarName: "Similar name"
        case .initialExpansionMatch: "Initial matches full name"
        case .sameEmailLocalPart: "Same email prefix"
        }
    }
}

/// Confidence that a potential duplicate group represents the same person.
enum DuplicateMatchConfidence: String, Sendable, Comparable, CaseIterable {
    case high = "High"
    case medium = "Medium"
    case low = "Low"

    static func < (lhs: Self, rhs: Self) -> Bool {
        order(lhs) < order(rhs)
    }

    private static func order(_ c: DuplicateMatchConfidence) -> Int {
        switch c {
        case .low: return 0
        case .medium: return 1
        case .high: return 2
        }
    }

    static func fromScore(_ score: Int) -> DuplicateMatchConfidence {
        if score >= 55 { return .high }
        if score >= 35 { return .medium }
        return .low
    }
}

/// A group of contacts suspected to be the same person.
struct DuplicateGroup: Identifiable, Sendable {
    let id: UUID
    let contacts: [Contact]
    let reasons: Set<DuplicateMatchReason>
    let confidence: DuplicateMatchConfidence
    let score: Int

    /// The sorted email pairs that comprise this group, for dismissal tracking.
    var emailPairs: Set<String> {
        var pairs: Set<String> = []
        for i in 0..<contacts.count {
            for j in (i + 1)..<contacts.count {
                let sorted = [contacts[i].email.lowercased(), contacts[j].email.lowercased()].sorted()
                pairs.insert(sorted.joined(separator: "|"))
            }
        }
        return pairs
    }

    /// Human-readable summary of why these contacts are flagged.
    var reasonsSummary: String {
        reasons.map(\.label).sorted().joined(separator: ", ")
    }
}
