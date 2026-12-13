import SwiftUI

/// Dashboard showing summary statistics and a welcome screen before first import.
struct RunSummaryView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if appState.hasResults || !appState.runLogs.isEmpty {
                importSummaryContent
            } else {
                welcomeContent
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Welcome (empty state)

    private var welcomeContent: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "bird")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor.opacity(0.7))

            VStack(spacing: 6) {
                Text("RobinMail")
                    .font(.title)
                    .fontWeight(.bold)
                Text("No Worms. Just Contacts.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Divider()
                .frame(width: 120)

            VStack(alignment: .leading, spacing: 12) {
                FeatureRow(icon: "square.and.arrow.down", text: "Import .eml, .emlx, or .mbox files")
                FeatureRow(icon: "person.2.fill", text: "Automatically extract contacts")
                FeatureRow(icon: "checkmark.circle.fill", text: "Review, deduplicate, and export")
            }

            Spacer()

            Text("Click **Import** in the toolbar to get started.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Import Summary (after import)

    private var importSummaryContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import Summary")
                .font(.title2)
                .fontWeight(.semibold)

            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible()),
                GridItem(.flexible()),
                GridItem(.flexible()),
            ], spacing: 12) {
                StatCard(label: "Files", value: "\(appState.runLogs.reduce(0) { $0 + $1.filesProcessed })", icon: "doc", color: .blue)
                StatCard(label: "Contacts", value: "\(appState.allContacts.count)", icon: "person.2", color: .green)
                StatCard(label: "Domains", value: "\(appState.allDomains.count)", icon: "globe", color: .purple)
                StatCard(label: "Filtered", value: "\(appState.runLogs.reduce(0) { $0 + $1.skippedBlacklisted + $1.excludedDomainsHits })", icon: "eye.slash", color: .red)
            }

            Divider()

            // Quality indicators
            VStack(alignment: .leading, spacing: 8) {
                Text("Data Quality")
                    .font(.headline)

                QualityRow(label: "With full name", count: appState.allContacts.filter { !$0.hasIncompleteName }.count, total: appState.allContacts.count, color: .green)
                QualityRow(label: "With company", count: appState.allContacts.filter { !$0.isMissingCompany }.count, total: appState.allContacts.count, color: .blue)
                QualityRow(label: "Corporate emails", count: appState.allContacts.filter { !$0.isPersonalEmail }.count, total: appState.allContacts.count, color: .purple)
                QualityRow(label: "High name confidence", count: appState.allContacts.filter { $0.confidenceName.level == .high }.count, total: appState.allContacts.count, color: .orange)
            }

            Divider()

            // Top domains
            VStack(alignment: .leading, spacing: 8) {
                Text("Top Domains")
                    .font(.headline)

                ForEach(appState.allDomains.prefix(10), id: \.domain) { record in
                    Button {
                        appState.selectedDomain = record.domain
                        appState.selectedTab = .contacts
                    } label: {
                        HStack {
                            Text(record.domain)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            Text("\(record.contactCount)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        if hovering {
                            NSCursor.pointingHand.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                }
            }

            if !appState.processingErrors.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Errors (\(appState.processingErrors.count))")
                        .font(.headline)
                        .foregroundStyle(.red)
                    ForEach(appState.processingErrors.prefix(10), id: \.self) { error in
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.8))
                            .lineLimit(2)
                    }
                }
            }

            Spacer()
        }
    }
}

// MARK: - Supporting Views

private struct FeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
            Text(text)
                .font(.callout)
        }
    }
}

struct StatCard: View {
    let label: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
            Text(value)
                .font(.title3)
                .fontWeight(.bold)
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct QualityRow: View {
    let label: String
    let count: Int
    let total: Int
    let color: Color

    private var ratio: Double {
        guard total > 0 else { return 0 }
        return Double(count) / Double(total)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.caption)
                Spacer()
                Text("\(count)/\(total) (\(Int(ratio * 100))%)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: ratio)
                .tint(color)
        }
    }
}
