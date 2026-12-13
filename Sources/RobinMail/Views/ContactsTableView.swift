import SwiftUI

struct ContactsTableView: View {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    @EnvironmentObject var appState: AppState
    @Binding var selectedContactID: UUID?
    @State private var sortOrder = [KeyPathComparator(\Contact.lastSeenDate, order: .reverse)]
    @State private var showDeleteSelectedConfirmation = false
    @State private var showHideSelectedConfirmation = false
    @State private var showBulkTagPopover = false
    @State private var editFirstName: String = ""
    @State private var editLastName: String = ""
    @State private var editCompany: String = ""
    /// Tracks the contact being inline-edited so we can save when editing is dismissed externally.
    @State private var lastEditingContact: Contact?
    @State private var isSorting = false

    private var allFilteredSelected: Bool {
        !appState.filteredContacts.isEmpty &&
        appState.filteredContacts.allSatisfy { appState.selectedForExport.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search bar + filters
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search contacts...", text: $appState.searchText)
                    .textFieldStyle(.roundedBorder)
                if !appState.searchText.isEmpty {
                    Button(action: { appState.searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Divider()
                    .frame(height: 16)

                Picker("", selection: $appState.contactFilter) {
                    Text("All").tag(ContactFilter.all)
                    Text("Most Active").tag(ContactFilter.mostActive)
                    Text("Incomplete Name").tag(ContactFilter.missingName)
                    Text("Missing Company").tag(ContactFilter.missingCompany)
                    Text("Personal").tag(ContactFilter.personal)
                    Text("Corporate").tag(ContactFilter.corporate)
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            .padding(8)
            .background(.bar)

            Divider()

            // Results summary + selection controls
            HStack {
                Text("\(appState.filteredContacts.count) contacts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if appState.contactFilter != .all || !appState.searchText.isEmpty {
                    Text("(of \(appState.allContacts.count))")
                        .font(.caption)
                        .foregroundColor(.secondary.opacity(0.7))
                }

                if appState.skippedDuplicates > 0 {
                    Text("\(appState.skippedDuplicates) skipped (potential duplicate)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if !appState.selectedForExport.isEmpty {
                    Text("\(appState.selectedForExport.count) selected")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .fontWeight(.medium)
                }

                Spacer()

                if !appState.selectedForExport.isEmpty {
                    Button(action: { showBulkTagPopover = true }) {
                        HStack(spacing: 2) {
                            Image(systemName: "tag")
                            Text("Tag")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .popover(isPresented: $showBulkTagPopover) {
                        BulkTagPopover(
                            selectedIDs: appState.selectedForExport,
                            availableTags: appState.availableTags,
                            onSetTag: { tag in appState.bulkSetTag(ids: appState.selectedForExport, tag: tag) },
                            onRemoveTag: { tag in appState.bulkRemoveTag(ids: appState.selectedForExport, tag: tag) },
                            onAddTag: { appState.addAvailableTag($0) }
                        )
                    }

                    Button(action: { showHideSelectedConfirmation = true }) {
                        HStack(spacing: 2) {
                            Image(systemName: "eye.slash")
                            Text("Hide Selected")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.orange)

                    Button(action: { showDeleteSelectedConfirmation = true }) {
                        HStack(spacing: 2) {
                            Image(systemName: "trash")
                            Text("Delete Selected")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                }

            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            Divider()

            // Table with select-all checkbox overlaid on first column header
            ZStack(alignment: .topLeading) {
            Table(appState.filteredContacts, selection: $selectedContactID, sortOrder: $sortOrder) {
                TableColumn("") { contact in
                    Toggle("", isOn: Binding(
                        get: { appState.selectedForExport.contains(contact.id) },
                        set: { _ in
                            let modifiers = NSEvent.modifierFlags
                            appState.toggleExportSelection(
                                contact.id,
                                shiftHeld: modifiers.contains(.shift),
                                commandHeld: modifiers.contains(.command)
                            )
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                }
                .width(30)

                TableColumn("Email", value: \.email) { contact in
                    HStack(spacing: 4) {
                        if contact.isPersonalEmail {
                            Label("Personal email", systemImage: "person")
                                .labelStyle(.iconOnly)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .help("Personal email")
                        }
                        Text(contact.email)
                            .lineLimit(1)
                    }
                }
                .width(min: 180, ideal: 220)

                TableColumn("First Name", value: \.firstName) { contact in
                    EditableTableCell(
                        text: contact.firstName,
                        contactID: contact.id,
                        editingContactID: $appState.editingTableContactID,
                        editText: $editFirstName,
                        placeholder: "First Name",
                        onSave: { saveInlineEdit(for: contact) },
                        onCancel: cancelInlineEdit
                    )
                }
                .width(min: 80, ideal: 100)

                TableColumn("Last Name", value: \.lastName) { contact in
                    EditableTableCell(
                        text: contact.lastName,
                        contactID: contact.id,
                        editingContactID: $appState.editingTableContactID,
                        editText: $editLastName,
                        placeholder: "Last Name",
                        onSave: { saveInlineEdit(for: contact) },
                        onCancel: cancelInlineEdit
                    )
                }
                .width(min: 80, ideal: 100)

                TableColumn("Company", value: \.company) { contact in
                    EditableTableCell(
                        text: contact.company,
                        contactID: contact.id,
                        editingContactID: $appState.editingTableContactID,
                        editText: $editCompany,
                        placeholder: "Company",
                        onSave: { saveInlineEdit(for: contact) },
                        onCancel: cancelInlineEdit
                    )
                }
                .width(min: 100, ideal: 140)

                TableColumn("Last Seen", value: \.lastSeenDate) { contact in
                    Text(Self.dateFormatter.string(from: contact.lastSeenDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 70, ideal: 80)

                TableColumn("Emails", value: \.emailFrequency) { contact in
                    Text("\(contact.emailFrequency)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 45, ideal: 50)

                TableColumn("Tags", value: \.tagsJoined) { contact in
                    TagPillsView(tags: contact.tags)
                }
                .width(min: 80)

                TableColumn("in", value: \.linkedInURL) { contact in
                    if contact.hasLinkedIn {
                        Text("in")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 16, height: 16)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.0, green: 0.47, blue: 0.71)))
                            .help(contact.linkedInURL)
                    }
                }
                .width(min: 28, ideal: 32)
            }
            .contextMenu(forSelectionType: UUID.self) { selection in
                if let id = selection.first,
                   let contact = appState.filteredContacts.first(where: { $0.id == id }) {
                    Button("Edit") { startEditing(contact) }
                }
            } primaryAction: { selection in
                if let id = selection.first,
                   let contact = appState.filteredContacts.first(where: { $0.id == id }) {
                    startEditing(contact)
                }
            }
            .id(sortOrder)
            .onAppear {
                appState.allContacts.sort(using: sortOrder)
            }
            .onChange(of: sortOrder) { _, newOrder in
                appState.allContacts.sort(using: newOrder)
            }
            .onChange(of: selectedContactID) { _, newSelection in
                if let id = appState.editingTableContactID, newSelection != id,
                   let contact = appState.allContacts.first(where: { $0.id == id }) {
                    saveInlineEdit(for: contact)
                }
            }

                // Select-all checkbox overlaid on the first column header
                Toggle("", isOn: Binding(
                    get: { allFilteredSelected },
                    set: { _ in
                        if allFilteredSelected {
                            appState.deselectAll()
                        } else {
                            appState.selectAllFiltered()
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(allFilteredSelected ? "Deselect all" : "Select all")
                .frame(width: 30, height: 28, alignment: .center)
                .padding(.leading, 9)
            } // end ZStack

            // Error summary
            if !appState.processingErrors.isEmpty {
                Divider()
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text("\(appState.processingErrors.count) file(s) had parsing errors")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        }
        .alert("Delete Selected Contacts", isPresented: $showDeleteSelectedConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Delete \(appState.selectedForExport.count)", role: .destructive) {
                let ids = appState.selectedForExport
                appState.deleteContacts(ids: ids)
                appState.deselectAll()
            }
        } message: {
            Text("Are you sure you want to delete \(appState.selectedForExport.count) selected contact(s)? This cannot be undone.")
        }
        .onChange(of: appState.filteredContacts) { _, _ in
            // Cancel editing if the contact disappears from the filtered list (e.g. search changes)
            if let id = appState.editingTableContactID,
               !appState.filteredContacts.contains(where: { $0.id == id }) {
                appState.editingTableContactID = nil
            }
        }
        .onChange(of: appState.editingTableContactID) { _, newValue in
            if newValue == nil, let contact = lastEditingContact {
                // Editing was dismissed (possibly externally by detail panel) — save pending changes
                commitInlineEdit(for: contact)
                lastEditingContact = nil
            } else if let id = newValue {
                lastEditingContact = appState.allContacts.first(where: { $0.id == id })
            }
        }
        .alert("Hide Selected Emails", isPresented: $showHideSelectedConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Hide \(appState.selectedForExport.count)", role: .destructive) {
                let ids = appState.selectedForExport
                appState.bulkHideEmails(ids: ids)
                appState.deselectAll()
            }
        } message: {
            Text("Hide \(appState.selectedForExport.count) selected email(s)? They will be added to the hidden emails list and excluded from future imports.")
        }
    }
    // MARK: - Inline Editing

    private func startEditing(_ contact: Contact) {
        // Save any pending edit on a different contact first
        if let currentID = appState.editingTableContactID, currentID != contact.id,
           let current = appState.allContacts.first(where: { $0.id == currentID }) {
            saveInlineEdit(for: current)
        }
        appState.editingTableContactID = contact.id
        editFirstName = contact.firstName
        editLastName = contact.lastName
        editCompany = contact.company
    }

    /// Saves inline edit values to the contact if anything changed. Does not modify editingTableContactID.
    private func commitInlineEdit(for contact: Contact) {
        let trimmedFirst = editFirstName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedLast = editLastName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedCompany = editCompany.trimmingCharacters(in: .whitespaces)

        // Only save if something actually changed
        if trimmedFirst != contact.firstName || trimmedLast != contact.lastName || trimmedCompany != contact.company {
            var updated = contact
            updated.firstName = trimmedFirst
            updated.lastName = trimmedLast
            updated.company = trimmedCompany
            updated.userEdited = true
            appState.updateContact(updated)
        }
    }

    private func saveInlineEdit(for contact: Contact) {
        commitInlineEdit(for: contact)
        appState.editingTableContactID = nil
    }

    private func cancelInlineEdit() {
        appState.editingTableContactID = nil
    }
}

// MARK: - Tag Pills (display-only in table rows)

struct TagPillsView: View {
    let tags: [String]

    var body: some View {
        if tags.isEmpty {
            Text("")
        } else {
            HStack(spacing: 2) {
                ForEach(tags.prefix(3), id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 9))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(tag.tagColor().opacity(0.15))
                        .foregroundStyle(tag.tagColor())
                        .clipShape(Capsule())
                        .lineLimit(1)
                }
                if tags.count > 3 {
                    Text("+\(tags.count - 3)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Bulk Tag Popover

struct BulkTagPopover: View {
    let selectedIDs: Set<UUID>
    let availableTags: [String]
    let onSetTag: (String) -> Void
    let onRemoveTag: (String) -> Void
    var onAddTag: ((String) -> Void)?

    @State private var newTagName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tag \(selectedIDs.count) contacts")
                .font(.caption)
                .fontWeight(.medium)
                .padding(.bottom, 2)

            if !availableTags.isEmpty {
                ForEach(availableTags, id: \.self) { tag in
                    HStack(spacing: 8) {
                        Text(tag)
                            .font(.caption)
                        Spacer()
                        Button("Add") { onSetTag(tag) }
                            .font(.caption)
                            .controlSize(.small)
                        Button("Remove") { onRemoveTag(tag) }
                            .font(.caption)
                            .controlSize(.small)
                    }
                }

                Divider()
            }

            HStack(spacing: 4) {
                TextField("New tag", text: $newTagName)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit { createAndApplyTag() }
                Button("Add") { createAndApplyTag() }
                    .font(.caption)
                    .controlSize(.small)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(10)
        .frame(minWidth: 220)
    }

    private func createAndApplyTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !availableTags.contains(name) {
            onAddTag?(name)
        }
        onSetTag(name)
        newTagName = ""
    }
}

// MARK: - Editable Table Cell

/// Uses @Binding for editingContactID so each cell directly observes
/// state changes, bypassing SwiftUI Table's column closure re-evaluation
/// which can skip certain columns.
struct EditableTableCell: View {
    let text: String
    let contactID: UUID
    @Binding var editingContactID: UUID?
    @Binding var editText: String
    var placeholder: String = ""
    var onSave: () -> Void
    var onCancel: () -> Void

    private var isEditing: Bool {
        editingContactID == contactID
    }

    var body: some View {
        if isEditing {
            TextField(placeholder, text: $editText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .onSubmit { onSave() }
                .onExitCommand { onCancel() }
        } else {
            Text(text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                .contentShape(Rectangle())
        }
    }
}
