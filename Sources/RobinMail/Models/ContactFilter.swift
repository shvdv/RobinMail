import Foundation

enum ContactFilter: String, CaseIterable, Sendable {
    case all
    case mostActive
    case missingName
    case missingCompany
    case personal
    case corporate

    func matches(_ contact: Contact) -> Bool {
        switch self {
        case .all: true
        case .mostActive: contact.emailFrequency >= 3
        case .missingName: contact.hasIncompleteName
        case .missingCompany: contact.isMissingCompany
        case .personal: contact.isPersonalEmail
        case .corporate: !contact.isPersonalEmail
        }
    }
}
