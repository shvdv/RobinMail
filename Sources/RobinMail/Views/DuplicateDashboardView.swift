import SwiftUI

/// Dashboard for reviewing and resolving potential duplicates
/// (same person with different email addresses).
struct DuplicateDashboardView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var confidenceFilter: DuplicateMatchConfidence? = nil
    @State private var visibleCount = 50

    /// Whether the user has ever scanned from this view (or auto-detection ran).
    /// Derived from appState — no fragile local tracking needed.
    private var hasScanned: Bool {
        appState.hasScannedDuplicates || appState.isDetectingDuplicates
    }

    private var filteredGroups: [DuplicateGroup] {
        guard let filter = confidenceFilter else { return appState.duplicateGroups }
        return appState.duplicateGroups.filter { $0.confidence == filter }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar

            Divider()

            // Content — check isDetectingDuplicates FIRST so the spinner always
            // appears when detection is running, even if the user opened the dashboard
            // before auto-detection after import completed.
            if appState.isDetectingDuplicates {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Scanning \(appState.allContacts.count) contacts for potential duplicates\u{2026}")
                        .foregroundStyle(.secondary)
                    if !appState.currentFileName.isEmpty {
                        Text(appState.currentFileName)
                            .font(.caption)
                            .foregroundStyle(.secondary.opacity(0.8))
                            .monospacedDigit()
                    } else {
                        Text("This may take a moment for large imports.")
                            .font(.caption)
                            .foregroundStyle(.secondary.opacity(0.7))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appState.hasScannedDuplicates {
                scanPrompt
            } else if appState.duplicateGroups.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    filterBar
                    Divider()
                    groupList
                }
            }

            Divider()

            // Footer
            HStack {
                if hasScanned && !appState.duplicateGroups.isEmpty {
                    Button("Reset Dismissed") {
                        appState.resetDismissedDuplicates()
                        appState.detectDuplicates(force: true)
                    }
                    .controlSize(.small)
                    .help("Clear all previously dismissed pairs and re-scan")
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 720, height: 560)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Potential Duplicates")
                    .font(.headline)
                Text("Find contacts that may be the same person with different email addresses")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if hasScanned {
                Text("\(appState.duplicateGroups.count) group\(appState.duplicateGroups.count == 1 ? "" : "s") found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding()
    }

    // MARK: - Scan Prompt

    private var scanPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.2.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary.opacity(0.5))
            Text("Scan your contacts to find potential duplicates across different email addresses")
                .font(.body)
                .foregroundStyle(.secondary)
            Button(action: runScan) {
                Label("Scan for Potential Duplicates", systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(appState.allContacts.count < 2)
            if appState.allContacts.count < 2 {
                Text("Import at least 2 contacts to scan for potential duplicates")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40))
                .foregroundStyle(.green.opacity(0.7))
            Text("No potential duplicates found.")
                .font(.body)
                .foregroundStyle(.secondary)
            Button("Scan Again") { runScan() }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        HStack(spacing: 8) {
            Text("Filter:")
                .font(.caption)
                .foregroundStyle(.secondary)

            filterButton(label: "All", filter: nil)
            filterButton(label: "High", filter: .high)
            filterButton(label: "Medium", filter: .medium)
            filterButton(label: "Low", filter: .low)

            Spacer()

            Button(action: runScan) {
                Label("Re-scan", systemImage: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func filterButton(label: String, filter: DuplicateMatchConfidence?) -> some View {
        Button(action: { confidenceFilter = filter; visibleCount = 50 }) {
            Text(label)
                .font(.caption)
                .fontWeight(confidenceFilter == filter ? .semibold : .regular)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    confidenceFilter == filter
                        ? Color.accentColor.opacity(0.15)
                        : Color.secondary.opacity(0.08)
                )
                .foregroundStyle(confidenceFilter == filter ? Color.accentColor : .secondary)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Group List

    /// Visible slice of filtered groups (paginated to prevent scroll freeze with 1000+ groups).
    private var visibleGroups: [DuplicateGroup] {
        Array(filteredGroups.prefix(visibleCount))
    }

    private var hasMoreGroups: Bool {
        filteredGroups.count > visibleCount
    }

    private var groupList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if filteredGroups.isEmpty {
                    Text("No groups match this filter")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                } else {
                    ForEach(visibleGroups) { group in
                        DuplicateGroupRow(
                            group: group,
                            onMerge: { primaryID in
                                appState.mergeDuplicateGroup(group, primaryID: primaryID)
                            },
                            onDismiss: { appState.dismissDuplicateGroup(group) }
                        )
                    }

                    if hasMoreGroups {
                        Button(action: { visibleCount += 50 }) {
                            Text("Show More (\(filteredGroups.count - visibleCount) remaining)")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 8)
                    }
                }
            }
            .padding()
        }
    }

    // MARK: - Actions

    private func runScan() {
        appState.detectDuplicates(force: true)
    }
}

// MARK: - Potential Duplicate Group Row

struct DuplicateGroupRow: View {
    let group: DuplicateGroup
    let onMerge: (UUID) -> Void
    let onDismiss: () -> Void

    /// Tracks which contact the user has chosen to keep. Defaults to the auto-suggested best match.
    @State private var selectedPrimaryID: UUID?

    /// Auto-suggested primary: the contact with the most data.
    private var suggestedPrimary: Contact {
        group.contacts.sorted { a, b in
            let aScore = a.confidenceName.numericValue + a.confidenceCompany.numericValue
            let bScore = b.confidenceName.numericValue + b.confidenceCompany.numericValue
            if aScore != bScore { return aScore > bScore }
            if a.sourceFiles.count != b.sourceFiles.count { return a.sourceFiles.count > b.sourceFiles.count }
            return a.evidence.count > b.evidence.count
        }.first!
    }

    /// The effective primary: user's choice if set, otherwise auto-suggested.
    private var effectivePrimaryID: UUID {
        selectedPrimaryID ?? suggestedPrimary.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: confidence badge + reasons
            HStack(spacing: 8) {
                confidenceBadge
                Text(group.reasonsSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(group.contacts.count) contacts")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            // Contact comparison table
            contactTable

            // Hint + Action buttons
            HStack(spacing: 12) {
                Button(action: { onMerge(effectivePrimaryID) }) {
                    Label("Merge", systemImage: "arrow.triangle.merge")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(action: onDismiss) {
                    Label("Not a Match", systemImage: "xmark")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text("Click a row to change which contact to keep")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
        )
    }

    // MARK: - Confidence Badge

    private var confidenceBadge: some View {
        Text(group.confidence.rawValue)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(badgeBackground)
            .foregroundStyle(badgeForeground)
            .clipShape(Capsule())
    }

    private var badgeBackground: Color {
        switch group.confidence {
        case .high: .green.opacity(0.15)
        case .medium: .orange.opacity(0.15)
        case .low: .red.opacity(0.15)
        }
    }

    private var badgeForeground: Color {
        switch group.confidence {
        case .high: .green
        case .medium: .orange
        case .low: .red
        }
    }

    // MARK: - Contact Table

    private var contactTable: some View {
        VStack(spacing: 0) {
            // Header row
            HStack(spacing: 0) {
                Text("")
                    .frame(width: 30)
                tableHeader("Email", width: 180)
                tableHeader("Name", width: 140)
                tableHeader("Company", width: 120)
                tableHeader("Domain", width: 100)
                Spacer()
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(Color.secondary.opacity(0.06))

            // Contact rows (clickable to select primary)
            ForEach(group.contacts, id: \.id) { contact in
                let isPrimary = contact.id == effectivePrimaryID
                Button(action: { selectedPrimaryID = contact.id }) {
                    HStack(spacing: 0) {
                        // Keep / Merge indicator (symbols)
                        if isPrimary {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.green)
                                .frame(width: 30, alignment: .center)
                                .help("This contact will be kept")
                        } else {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.red.opacity(0.6))
                                .frame(width: 30, alignment: .center)
                                .help("This contact will be merged into the kept contact")
                        }
                        Text(contact.email)
                            .frame(width: 180, alignment: .leading)
                            .fontWeight(isPrimary ? .medium : .regular)
                        Text(contact.fullName.isEmpty ? "—" : contact.fullName)
                            .frame(width: 140, alignment: .leading)
                            .foregroundStyle(contact.fullName.isEmpty ? .secondary : .primary)
                        Text(contact.company.isEmpty ? "—" : contact.company)
                            .frame(width: 120, alignment: .leading)
                            .foregroundStyle(contact.company.isEmpty ? .secondary : .primary)
                        Text(contact.domain)
                            .frame(width: 100, alignment: .leading)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .font(.system(size: 11))
                    .padding(.vertical, 4)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(isPrimary ? Color.green.opacity(0.04) : Color.clear)

                if contact.id != group.contacts.last?.id {
                    Divider()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.secondary.opacity(0.1), lineWidth: 1)
        )
    }

    private func tableHeader(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: width, alignment: .leading)
    }
}
