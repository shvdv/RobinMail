import Foundation

struct EmailAddress: Hashable, Sendable {
    let displayName: String?
    let address: String

    var domain: String {
        let parts = address.split(separator: "@")
        return parts.count == 2 ? String(parts[1]).lowercased() : ""
    }

    var localPart: String {
        let parts = address.split(separator: "@")
        return parts.count >= 1 ? String(parts[0]).lowercased() : ""
    }
}

struct ParsedEmail: Sendable {
    let filePath: String
    let from: [EmailAddress]
    let to: [EmailAddress]
    let cc: [EmailAddress]
    let subject: String
    let date: Date?
    let bodyPlainText: String?
    let rawHeaders: [String: String]

    var allAddresses: [EmailAddress] {
        from + to + cc
    }
}
