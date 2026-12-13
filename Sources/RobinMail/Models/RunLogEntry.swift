import Foundation

struct RunLogEntry: Identifiable, Codable, Sendable {
    let id: UUID
    let runId: String
    let dateTime: Date
    let folderPath: String
    let filesProcessed: Int
    let newContacts: Int
    let updatedContacts: Int
    let skippedBlacklisted: Int
    let excludedDomainsHits: Int
}
