import Foundation

struct DomainRecord: Identifiable, Hashable, Sendable {
    let id: UUID
    var domain: String
    var preferredCompany: String
    var contactCount: Int
    var lastSeenDate: Date
}
