import Foundation

enum EvidenceSource: String, Codable, Sendable {
    case fromHeader
    case toHeader
    case ccHeader
    case signatureBlock
    case domainInference
    case displayNameParsing
    case emailLocalPart
    case inlineHeader
}

struct FieldEvidence: Codable, Hashable, Sendable {
    let fieldName: String
    let value: String
    let source: EvidenceSource
    let rawText: String
    let sourceFile: String
}
