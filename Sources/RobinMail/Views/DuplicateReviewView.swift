import SwiftUI

/// Shows contacts where the same email has conflicting name/company data
/// from different source files, letting the user pick which version to keep.
struct DuplicateReviewView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss

    /// Tracks the initial conflict count when the view first appeared,
    /// so we can show "X resolved" progress even as conflicts disappear.
    @State private var initialConflictCount: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar

            Divider()

            // Content
            if conflicts.isEmpty {
                emptyState
            } else {
                conflictList
            }

            Divider()

            // Footer
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 720, height: 560)
        .onAppear {
            // Re-apply company mappings from Settings so that any configured
            // mappings are reflected before showing conflicts.
            appState.reapplyAllCompanyMappings()

            if initialConflictCount == 0 {
                initialConflictCount = conflicts.count
            }
        }
    }

    // MARK: - Header

    private var resolvedCount: Int {
        max(0, initialConflictCount - conflicts.count)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Data Conflicts")
                    .font(.headline)
                Text("Contacts with inconsistent name or company data across source files")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if resolvedCount > 0 {
                HStack(spacing: 8) {
                    Text("\(conflicts.count) remaining")
                        .foregroundStyle(conflicts.isEmpty ? .green : .orange)
                        .fontWeight(.medium)
                    Text("\(resolvedCount) resolved")
                        .foregroundStyle(.green)
                }
                .monospacedDigit()
            } else {
                Text("\(conflicts.count) conflict\(conflicts.count == 1 ? "" : "s") found")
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
            if resolvedCount > 0 {
                Text("All conflicts resolved!")
                    .foregroundStyle(.secondary)
                Text("You resolved \(resolvedCount) conflict\(resolvedCount == 1 ? "" : "s").")
                    .foregroundStyle(.secondary)
            } else {
                Text("No data conflicts found")
                    .foregroundStyle(.secondary)
                Text("All contacts have consistent data across their source files.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Conflict List

    private var conflictList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(conflicts) { conflict in
                    ConflictRow(conflict: conflict) { resolution in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            applyResolution(conflict: conflict, resolution: resolution)
                        }
                    }
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
                }
            }
            .padding()
        }
        .animation(.easeInOut(duration: 0.3), value: conflicts.count)
    }

    // MARK: - Conflict Detection

    private var conflicts: [ContactConflict] {
        appState.allContacts.compactMap { contact in
            guard contact.evidence.count > 1 else { return nil }

            let nameEvidence = contact.evidence.filter { $0.fieldName == "name" }
            let companyEvidence = contact.evidence.filter { $0.fieldName == "company" }

            let nameValues = Set(nameEvidence.map(\.value))
            let companyValues = Set(companyEvidence.map(\.value))

            guard nameValues.count > 1 || companyValues.count > 1 else { return nil }

            return ContactConflict(
                id: contact.id,
                email: contact.email,
                currentName: contact.fullName,
                currentCompany: contact.company,
                alternateNames: Array(nameValues),
                alternateCompanies: Array(companyValues)
            )
        }
    }

    private func applyResolution(conflict: ContactConflict, resolution: ConflictResolution) {
        guard let index = appState.allContacts.firstIndex(where: { $0.id == conflict.id }) else { return }

        switch resolution {
        case .keepExisting:
            break
        case .useName(let name):
            let parsed = NameParser.parseDisplayName(name)
            appState.allContacts[index].firstName = parsed.firstName
            appState.allContacts[index].lastName = parsed.lastName
            appState.allContacts[index].userEdited = true
            // Clean up name evidence — only keep records matching the chosen value
            let newFullName = [parsed.firstName, parsed.lastName]
                .filter { !$0.isEmpty }.joined(separator: " ")
            appState.allContacts[index].evidence.removeAll { ev in
                ev.fieldName == "name" && ev.value != newFullName
            }
        case .useCompany(let company):
            appState.allContacts[index].company = company
            appState.allContacts[index].userEdited = true
            // Clean up company evidence — only keep records matching the chosen value
            appState.allContacts[index].evidence.removeAll { ev in
                ev.fieldName == "company" && ev.value != company
            }
            // Propagate: save as company mapping and apply to all contacts on this domain
            let useCompanyDomain = appState.allContacts[index].domain
            if !useCompanyDomain.isEmpty {
                appState.setCompanyMapping(company, forDomain: useCompanyDomain)
            }
        case .keepName:
            // User confirmed the current name — clean up conflicting name evidence
            let currentName = appState.allContacts[index].fullName
            appState.allContacts[index].evidence.removeAll { ev in
                ev.fieldName == "name" && ev.value != currentName
            }
            appState.allContacts[index].userEdited = true
        case .keepCompany:
            // User confirmed the current company — clean up conflicting company evidence.
            // This is a local confirmation only; it does NOT update the company mapping
            // in Settings, since "Keep" just means "this value is fine for this contact."
            let currentCompany = appState.allContacts[index].company
            appState.allContacts[index].evidence.removeAll { ev in
                ev.fieldName == "company" && ev.value != currentCompany
            }
            appState.allContacts[index].userEdited = true
        }
    }
}

struct ContactConflict: Identifiable {
    let id: UUID
    let email: String
    let currentName: String
    let currentCompany: String
    let alternateNames: [String]
    let alternateCompanies: [String]
}

enum ConflictResolution {
    case keepExisting
    case useName(String)
    case useCompany(String)
    case keepName
    case keepCompany
}

struct ConflictRow: View {
    let conflict: ContactConflict
    let onResolve: (ConflictResolution) -> Void

    @State private var editingField: String?     // "name" or "company"
    @State private var editValue: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: email + conflict type indicator
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(conflict.email)
                    .fontWeight(.medium)
                Spacer()
                HStack(spacing: 4) {
                    if conflict.alternateNames.count > 1 {
                        conflictTypeBadge("Name")
                    }
                    if conflict.alternateCompanies.count > 1 {
                        conflictTypeBadge("Company")
                    }
                }
            }

            // Conflict details table
            VStack(spacing: 0) {
                if conflict.alternateNames.count > 1 {
                    conflictSection(
                        field: "Name",
                        fieldKey: "name",
                        currentValue: conflict.currentName,
                        alternatives: conflict.alternateNames,
                        onUse: { onResolve(.useName($0)) },
                        onKeep: { onResolve(.keepName) }
                    )
                }

                if conflict.alternateNames.count > 1 && conflict.alternateCompanies.count > 1 {
                    Divider()
                }

                if conflict.alternateCompanies.count > 1 {
                    conflictSection(
                        field: "Company",
                        fieldKey: "company",
                        currentValue: conflict.currentCompany,
                        alternatives: conflict.alternateCompanies,
                        onUse: { onResolve(.useCompany($0)) },
                        onKeep: { onResolve(.keepCompany) }
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.secondary.opacity(0.1), lineWidth: 1)
            )
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
        )
    }

    // MARK: - Conflict Type Badge

    private func conflictTypeBadge(_ label: String) -> some View {
        Text(label)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.orange.opacity(0.15))
            .foregroundStyle(.orange)
            .clipShape(Capsule())
    }

    // MARK: - Conflict Section

    private func conflictSection(
        field: String,
        fieldKey: String,
        currentValue: String,
        alternatives: [String],
        onUse: @escaping (String) -> Void,
        onKeep: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            // Section header
            HStack {
                Text(field)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.06))

            // Variant rows
            ForEach(alternatives, id: \.self) { value in
                let isCurrent = value == currentValue
                let isEditing = isCurrent && editingField == fieldKey
                HStack(spacing: 0) {
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .frame(width: 32, alignment: .center)
                            .help("Current value")
                    } else {
                        Text("")
                            .frame(width: 32)
                    }

                    if isEditing {
                        TextField("", text: $editValue)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { commitEdit(onUse: onUse) }
                            .onExitCommand { editingField = nil }
                        Spacer()
                        Button(action: onKeep) {
                            Text("Keep")
                                .fontWeight(.medium)
                                .frame(width: 50)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(.green)
                        .help("Keep this value and resolve conflict")
                    } else {
                        if isCurrent {
                            Text(value.isEmpty ? "\u{2014}" : value)
                                .fontWeight(.medium)
                                .foregroundStyle(value.isEmpty ? .secondary : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    editValue = value
                                    editingField = fieldKey
                                }
                                .help("Double-click to edit")
                        } else {
                            Text(value.isEmpty ? "\u{2014}" : value)
                                .foregroundStyle(value.isEmpty ? .secondary : .primary)
                        }
                        Spacer()
                        if isCurrent {
                            Button(action: onKeep) {
                                Text("Keep")
                                    .fontWeight(.medium)
                                    .frame(width: 50)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .tint(.green)
                            .help("Keep this value and resolve conflict")
                        } else {
                            Button(action: { onUse(value) }) {
                                Text("Switch")
                                    .frame(width: 50)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isCurrent ? Color.green.opacity(0.04) : Color.clear)

                if value != alternatives.last {
                    Divider().padding(.leading, 40)
                }
            }
        }
    }

    private func commitEdit(onUse: (String) -> Void) {
        let trimmed = editValue.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            editingField = nil
            return
        }
        onUse(trimmed)
        editingField = nil
    }
}
