import Foundation

enum ConfidenceLevel: Int, Comparable, Codable, Sendable {
    case low = 1
    case medium = 2
    case high = 3

    static func < (lhs: ConfidenceLevel, rhs: ConfidenceLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

struct ConfidenceScore: Codable, Hashable, Sendable {
    let level: ConfidenceLevel
    let numericValue: Double

    static let high = ConfidenceScore(level: .high, numericValue: 0.9)
    static let medium = ConfidenceScore(level: .medium, numericValue: 0.6)
    static let low = ConfidenceScore(level: .low, numericValue: 0.3)
    static let none = ConfidenceScore(level: .low, numericValue: 0.0)

    static func higherOf(_ a: ConfidenceScore, _ b: ConfidenceScore) -> ConfidenceScore {
        a.numericValue >= b.numericValue ? a : b
    }
}
