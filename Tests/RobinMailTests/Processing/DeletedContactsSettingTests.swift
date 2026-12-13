import Testing
import Foundation
@testable import RobinMail

/// Tests for the "Keep deleted contacts deleted" setting.
struct DeletedContactsSettingTests {
    private func contact(_ email: String) -> Contact {
        Contact(
            id: UUID(), email: email, firstName: "", lastName: "", company: "",
            domain: email.components(separatedBy: "@").last ?? "", title: "",
            sourceFiles: ["test.eml"], firstSeenDate: Date(), lastSeenDate: Date(),
            confidenceName: .none, confidenceCompany: .none,
            tags: [], notes: "", evidence: [], linkedInURL: ""
        )
    }

    @Test("Setting on: deleted contacts are left out and stay on the list")
    func keepDeletedLeavesThemOut() {
        let imported = [contact("Ana@Example.com"), contact("bob@example.com")]
        let outcome = AppState.applyDeletedSetting(
            to: imported, deleted: ["ana@example.com", "carol@example.com"], keepDeleted: true
        )
        #expect(outcome.contacts.map(\.email) == ["bob@example.com"])
        #expect(outcome.deleted == ["ana@example.com", "carol@example.com"])
    }

    @Test("Setting off: deleted contacts come back and only they leave the list")
    func comeBackRemovesOnlyReturningContacts() {
        let imported = [contact("Ana@Example.com"), contact("bob@example.com")]
        let outcome = AppState.applyDeletedSetting(
            to: imported, deleted: ["ana@example.com", "carol@example.com"], keepDeleted: false
        )
        #expect(outcome.contacts.map(\.email) == ["Ana@Example.com", "bob@example.com"])
        #expect(outcome.deleted == ["carol@example.com"])
    }

    @Test("An empty deleted list changes nothing", arguments: [true, false])
    func emptyListChangesNothing(keepDeleted: Bool) {
        let imported = [contact("ana@example.com")]
        let outcome = AppState.applyDeletedSetting(to: imported, deleted: [], keepDeleted: keepDeleted)
        #expect(outcome.contacts.count == 1)
        #expect(outcome.deleted.isEmpty)
    }
}
