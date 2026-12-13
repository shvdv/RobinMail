import SwiftUI

/// Evidence-based review panel showing contact details, editable fields, tags, and quick actions.
struct ContactDetailView: View {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    let contact: Contact
    var availableTags: [String] = []
    var onUpdate: ((Contact) -> Void)?
    var onToggleTag: ((UUID, String) -> Void)?
    var onAddTag: ((String) -> Void)?
    var onHideEmail: ((String) -> Void)?
    var onHideDomain: ((String) -> Void)?

    @EnvironmentObject var appState: AppState
    @State private var firstName: String = ""
    @State private var lastName: String = ""
    @State private var company: String = ""
    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var showTagPopover = false
    @State private var newTagName = ""

    private enum DetailField: Hashable {
        case firstName, lastName, company, title, notes
    }
    @FocusState private var focusedField: DetailField?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                Divider()
                editableFields
                if contact.hasLinkedIn {
                    Divider()
                    linkedInSection
                }
                Divider()
                tagSection
                Divider()
                readOnlyContent
            }
            .padding(20)
        }
        .onAppear { loadFields() }
        .onDisappear { commitChanges() }
        .onChange(of: appState.contactEditVersion) { _, _ in
            // Refresh @State fields when a contact is updated externally
            // (e.g. inline table edit). Only update fields that the user
            // is not currently editing in the detail panel.
            if focusedField == nil {
                loadFields()
            } else {
                if focusedField != .firstName { firstName = contact.firstName.capitalizedName }
                if focusedField != .lastName { lastName = contact.lastName.capitalizedName }
                if focusedField != .company { company = contact.company }
                if focusedField != .title { title = contact.title }
                if focusedField != .notes { notes = contact.notes }
            }
        }
        .onChange(of: focusedField) { _, field in
            if field != nil {
                appState.editingTableContactID = nil
            }
        }
    }

    private func loadFields() {
        firstName = contact.firstName.capitalizedName
        lastName = contact.lastName.capitalizedName
        company = contact.company
        title = contact.title
        notes = contact.notes
    }

    private func commitChanges() {
        let trimmedFirst = firstName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedLast = lastName.trimmingCharacters(in: .whitespaces).capitalizedName
        let trimmedCompany = company.trimmingCharacters(in: .whitespaces)
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespaces)

        // Only save if something actually changed
        guard trimmedFirst != contact.firstName
           || trimmedLast != contact.lastName
           || trimmedCompany != contact.company
           || trimmedTitle != contact.title
           || trimmedNotes != contact.notes
        else { return }

        var updated = contact
        let nameChanged = trimmedFirst != contact.firstName || trimmedLast != contact.lastName
        let companyChanged = trimmedCompany != contact.company
        updated.firstName = trimmedFirst
        updated.lastName = trimmedLast
        updated.company = trimmedCompany
        updated.title = trimmedTitle
        updated.notes = trimmedNotes
        if nameChanged || companyChanged {
            updated.userEdited = true
        }
        onUpdate?(updated)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(contact.fullName.isEmpty ? contact.email : contact.fullName)
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(contact.email)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 4) {
                    Text("Name:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ConfidenceBadge(score: contact.confidenceName)
                }
                HStack(spacing: 4) {
                    Text("Company:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ConfidenceBadge(score: contact.confidenceCompany)
                }
            }
        }
    }

    // MARK: - Editable Fields

    private var editableFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Contact Info")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)

            LabeledField(label: "First Name") {
                TextField("First name", text: $firstName)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .firstName)
                    .onSubmit { commitChanges() }
            }

            LabeledField(label: "Last Name") {
                TextField("Last name", text: $lastName)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .lastName)
                    .onSubmit { commitChanges() }
            }

            LabeledField(label: "Company") {
                TextField("Company", text: $company)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .company)
                    .onSubmit { commitChanges() }
            }

            LabeledField(label: "Title") {
                TextField("Job title", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .title)
                    .onSubmit { commitChanges() }
            }

            LabeledField(label: "Notes") {
                TextField("Notes", text: $notes, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .notes)
                    .lineLimit(2...4)
                    .onSubmit { commitChanges() }
            }
        }
    }

    // MARK: - Tags

    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)

            FlowLayout(spacing: 4) {
                ForEach(contact.tags, id: \.self) { tag in
                    HStack(spacing: 2) {
                        Text(tag)
                            .font(.caption2)
                        Button(action: { onToggleTag?(contact.id, tag) }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(tag.tagColor().opacity(0.15))
                    .foregroundStyle(tag.tagColor())
                    .clipShape(Capsule())
                }

                Button(action: { showTagPopover = true }) {
                    Image(systemName: "plus")
                        .font(.caption2)
                        .padding(4)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showTagPopover) {
                    tagPopoverContent
                }
            }
        }
    }

    private var tagPopoverContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Assign Tags")
                .font(.caption)
                .fontWeight(.medium)
                .padding(.bottom, 2)

            if !availableTags.isEmpty {
                ForEach(availableTags, id: \.self) { tag in
                    Button(action: {
                        onToggleTag?(contact.id, tag)
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: contact.tags.contains(tag) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(contact.tags.contains(tag) ? tag.tagColor() : .secondary)
                                .font(.caption)
                            Text(tag)
                                .font(.caption)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Divider()
            }

            HStack(spacing: 4) {
                TextField("New tag", text: $newTagName)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit { createAndAssignTag() }
                Button("Add") { createAndAssignTag() }
                    .font(.caption)
                    .controlSize(.small)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(10)
        .frame(minWidth: 200)
    }

    private func createAndAssignTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !availableTags.contains(name) {
            onAddTag?(name)
        }
        onToggleTag?(contact.id, name)
        newTagName = ""
    }

    // MARK: - LinkedIn

    private var linkedInSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LinkedIn")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fontWeight(.medium)

            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                if let url = URL(string: contact.linkedInURL) {
                    Link(contact.linkedInURL, destination: url)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(contact.linkedInURL)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(contact.linkedInURL, forType: .string)
                }) {
                    Image(systemName: "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Copy LinkedIn URL")
            }
        }
    }

    // MARK: - Read-Only Content

    private var readOnlyContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Email frequency
            HStack(spacing: 6) {
                Image(systemName: "envelope.badge")
                    .foregroundStyle(Color.accentColor)
                Text("Appeared in \(contact.emailFrequency) email\(contact.emailFrequency == 1 ? "" : "s")")
                    .fontWeight(.medium)
            }
            .font(.caption)

            // Source files
            VStack(alignment: .leading, spacing: 4) {
                Text("Source Files (\(contact.sourceFiles.count))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fontWeight(.medium)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("First seen")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(Self.dateFormatter.string(from: contact.firstSeenDate))
                            .font(.caption)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Last seen")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(Self.dateFormatter.string(from: contact.lastSeenDate))
                            .font(.caption)
                    }
                }

                Spacer().frame(height: 4)

                ForEach(contact.sourceFiles.sorted(), id: \.self) { file in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Image(systemName: "doc")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(URL(fileURLWithPath: file).lastPathComponent)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let subject = contact.sourceSubjects[file] {
                            Text(subject)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .padding(.leading, 18)
                        }
                    }
                }
            }

            Divider()

            // Evidence
            VStack(alignment: .leading, spacing: 8) {
                Text("Extraction Evidence")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fontWeight(.medium)

                if contact.evidence.isEmpty {
                    Text("No detailed evidence recorded")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.7))
                        .italic()
                } else {
                    ForEach(Array(contact.evidence.enumerated()), id: \.offset) { _, evidence in
                        EvidenceRow(evidence: evidence)
                    }
                }
            }

            Divider()

            // Quick actions
            VStack(alignment: .leading, spacing: 8) {
                Text("Actions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fontWeight(.medium)

                HStack(spacing: 8) {
                    Button(action: { onHideEmail?(contact.email) }) {
                        Label("Hide Email", systemImage: "eye.slash")
                    }
                    .controlSize(.small)

                    if !contact.domain.isEmpty {
                        Button(action: { onHideDomain?(contact.domain) }) {
                            Label("Hide Domain", systemImage: "globe")
                        }
                        .controlSize(.small)
                    }

                    Button(action: copyToClipboard) {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Helpers

    private func copyToClipboard() {
        let text = [
            contact.fullName,
            contact.email,
            contact.company,
            contact.title,
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

}

/// Labeled field row for the detail panel.
private struct LabeledField<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)
            content
        }
    }
}

struct EvidenceRow: View {
    let evidence: FieldEvidence

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: iconForSource(evidence.source))
                    .font(.caption2)
                    .foregroundStyle(colorForSource(evidence.source))
                    .frame(width: 14)
                Text(evidence.fieldName.capitalized)
                    .font(.caption)
                    .fontWeight(.medium)
                Text("= \"\(evidence.value)\"")
                    .font(.caption)
                    .foregroundStyle(.primary)
                Spacer()
                Text(labelForSource(evidence.source))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            Text(evidence.rawText.prefix(120).description)
                .font(.caption2)
                .foregroundStyle(.secondary.opacity(0.7))
                .lineLimit(2)
                .padding(.leading, 20)
        }
        .padding(.vertical, 2)
    }

    private func iconForSource(_ source: EvidenceSource) -> String {
        switch source {
        case .fromHeader: "envelope"
        case .toHeader: "envelope.arrow.triangle.branch"
        case .ccHeader: "person.2"
        case .signatureBlock: "signature"
        case .domainInference: "globe"
        case .displayNameParsing: "person.text.rectangle"
        case .emailLocalPart: "at"
        case .inlineHeader: "envelope.open"
        }
    }

    private func colorForSource(_ source: EvidenceSource) -> Color {
        switch source {
        case .fromHeader, .toHeader, .ccHeader: .blue
        case .signatureBlock: .green
        case .domainInference: .orange
        case .displayNameParsing: .purple
        case .emailLocalPart: .gray
        case .inlineHeader: .teal
        }
    }

    private func labelForSource(_ source: EvidenceSource) -> String {
        switch source {
        case .fromHeader: "From header"
        case .toHeader: "To header"
        case .ccHeader: "CC header"
        case .signatureBlock: "Signature"
        case .domainInference: "Domain"
        case .displayNameParsing: "Display name"
        case .emailLocalPart: "Email"
        case .inlineHeader: "Thread header"
        }
    }
}

/// Simple flow layout for tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: y + rowHeight), positions)
    }
}
