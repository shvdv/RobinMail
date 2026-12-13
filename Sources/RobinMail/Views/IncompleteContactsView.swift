import SwiftUI

/// Step 3 of the post-import workflow: review contacts that are missing
/// a name or company and fill in the gaps before export.
struct IncompleteContactsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss

    @State private var filter: IncompleteFilter = .all
    @State private var skippedIDs: Set<UUID> = []
    @State private var initialCount: Int = 0

    enum IncompleteFilter: String, CaseIterable {
        case all = "All"
        case incompleteName = "Incomplete Name"
        case missingCompany = "Missing Company"
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            if incompleteContacts.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    filterBar
                    Divider()
                    contactList
                }
            }

            Divider()

            HStack {
                if !skippedIDs.isEmpty {
                    Button("Show Skipped (\(skippedIDs.count))") {
                        skippedIDs.removeAll()
                    }
                    .controlSize(.small)
                    .help("Show contacts you previously skipped")
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 720, height: 560)
        .onAppear {
            if initialCount == 0 {
                initialCount = allIncompleteContacts.count
            }
        }
    }

    // MARK: - Data

    /// All incomplete contacts (ignoring filter and skipped).
    private var allIncompleteContacts: [Contact] {
        appState.allContacts.filter { $0.hasIncompleteName || $0.isMissingCompany }
    }

    /// Filtered and non-skipped incomplete contacts.
    private var incompleteContacts: [Contact] {
        allIncompleteContacts
            .filter { !skippedIDs.contains($0.id) }
            .filter { contact in
                switch filter {
                case .all: return true
                case .incompleteName: return contact.hasIncompleteName
                case .missingCompany: return contact.isMissingCompany
                }
            }
    }

    private var incompleteNameCount: Int {
        allIncompleteContacts.filter { !skippedIDs.contains($0.id) && $0.hasIncompleteName }.count
    }

    private var missingCompanyCount: Int {
        allIncompleteContacts.filter { !skippedIDs.contains($0.id) && $0.isMissingCompany }.count
    }

    private var completedCount: Int {
        max(0, initialCount - allIncompleteContacts.count)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Incomplete Contacts")
                    .font(.headline)
                Text("Fill in missing name or company data before export")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if completedCount > 0 {
                HStack(spacing: 8) {
                    Text("\(incompleteContacts.count) remaining")
                        .font(.caption)
                        .foregroundStyle(incompleteContacts.isEmpty ? .green : .orange)
                        .fontWeight(.medium)
                    Text("\(completedCount) completed")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                .monospacedDigit()
            } else {
                Text("\(incompleteContacts.count) contact\(incompleteContacts.count == 1 ? "" : "s") to review")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding()
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40))
                .foregroundStyle(.green.opacity(0.7))
            if completedCount > 0 {
                Text("All contacts reviewed!")
                    .font(.body)
                    .foregroundStyle(.secondary)
                Text("You completed \(completedCount) contact\(completedCount == 1 ? "" : "s").")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("All contacts have name and company data")
                    .font(.body)
                    .foregroundStyle(.secondary)
                Text("No missing data to fill in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        HStack(spacing: 8) {
            Text("Filter:")
                .font(.caption)
                .foregroundStyle(.secondary)

            filterButton(label: "All", count: incompleteContacts.count, filterValue: .all)
            filterButton(label: "Incomplete Name", count: incompleteNameCount, filterValue: .incompleteName)
            filterButton(label: "Missing Company", count: missingCompanyCount, filterValue: .missingCompany)

            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func filterButton(label: String, count: Int, filterValue: IncompleteFilter) -> some View {
        Button(action: { filter = filterValue }) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption)
                if filterValue != .all {
                    Text("\(count)")
                        .font(.caption)
                        .monospacedDigit()
                }
            }
            .fontWeight(filter == filterValue ? .semibold : .regular)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                filter == filterValue
                    ? Color.accentColor.opacity(0.15)
                    : Color.secondary.opacity(0.08)
            )
            .foregroundStyle(filter == filterValue ? Color.accentColor : .secondary)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Contact List

    private var contactList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(spacing: 12) {
                ForEach(incompleteContacts) { contact in
                    IncompleteContactRow(
                        contact: contact,
                        onSave: { updated in
                            appState.updateContact(updated)
                        },
                        onSkip: {
                            _ = skippedIDs.insert(contact.id)
                        }
                    )
                }
            }
            .padding()
        }
    }
}

// MARK: - Incomplete Contact Row

struct IncompleteContactRow: View {
    let contact: Contact
    let onSave: (Contact) -> Void
    let onSkip: () -> Void

    @State private var firstName: String = ""
    @State private var lastName: String = ""
    @State private var company: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: email + badges
            HStack(spacing: 8) {
                Image(systemName: "pencil.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                Text(contact.email)
                    .font(.system(size: 13, weight: .medium))
                Text(contact.domain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 4) {
                    if contact.isMissingName {
                        missingBadge("Name")
                    } else if contact.firstName.isEmpty {
                        missingBadge("First Name")
                    } else if contact.lastName.isEmpty {
                        missingBadge("Last Name")
                    }
                    if contact.isMissingCompany {
                        missingBadge("Company")
                    }
                }
            }

            // Editable fields
            VStack(spacing: 6) {
                if contact.hasIncompleteName {
                    HStack(spacing: 8) {
                        fieldLabel("First Name")
                        TextField("First name", text: $firstName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                        fieldLabel("Last Name")
                        TextField("Last name", text: $lastName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }
                } else {
                    HStack(spacing: 8) {
                        fieldLabel("Name")
                        Text(contact.fullName)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                }

                if contact.isMissingCompany {
                    HStack(spacing: 8) {
                        fieldLabel("Company")
                        TextField("Company name", text: $company)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }
                } else {
                    HStack(spacing: 8) {
                        fieldLabel("Company")
                        Text(contact.company)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                }
            }

            // Actions
            HStack {
                Spacer()
                Button("Skip") { onSkip() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Skip this contact for now")
                Button("Save") { saveChanges() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!hasChanges)
                    .help("Save changes to this contact")
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
        )
        .onAppear {
            firstName = contact.firstName
            lastName = contact.lastName
            company = contact.company
        }
    }

    private var hasChanges: Bool {
        let newFirst = firstName.trimmingCharacters(in: .whitespaces)
        let newLast = lastName.trimmingCharacters(in: .whitespaces)
        let newCompany = company.trimmingCharacters(in: .whitespaces)

        // Name changed if: missing first and now filled, missing last and now filled,
        // or both missing and at least one filled
        if contact.hasIncompleteName {
            if contact.firstName.isEmpty && !newFirst.isEmpty { return true }
            if contact.lastName.isEmpty && !newLast.isEmpty { return true }
            // Also allow editing the existing part
            if !contact.firstName.isEmpty && newFirst != contact.firstName { return true }
            if !contact.lastName.isEmpty && newLast != contact.lastName { return true }
        }
        if contact.isMissingCompany && !newCompany.isEmpty { return true }
        return false
    }

    private func saveChanges() {
        var updated = contact
        let trimmedFirst = firstName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedLast = lastName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedCompany = company.trimmingCharacters(in: .whitespaces)

        if contact.hasIncompleteName && (!trimmedFirst.isEmpty || !trimmedLast.isEmpty) {
            updated.firstName = trimmedFirst
            updated.lastName = trimmedLast
            updated.userEdited = true
        }
        if !trimmedCompany.isEmpty {
            updated.company = trimmedCompany
            updated.userEdited = true
        }
        onSave(updated)
    }

    private func missingBadge(_ label: String) -> some View {
        Text(label)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.orange.opacity(0.15))
            .foregroundStyle(.orange)
            .clipShape(Capsule())
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 70, alignment: .trailing)
    }
}
