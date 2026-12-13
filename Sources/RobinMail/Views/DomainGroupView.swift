import SwiftUI

/// Sidebar view showing contacts grouped by domain with counts.
/// Shows top 10 domains by default, with search and "Show all" alphabetical expand.
struct DomainGroupView: View {
    @EnvironmentObject var appState: AppState
    @Binding var selectedDomain: String?

    @State private var domainSearchText: String = ""
    @State private var showAllDomains: Bool = false
    private let topDomainCount = 10

    // MARK: - Computed

    private var isSearching: Bool {
        !domainSearchText.isEmpty
    }

    private var filteredDomains: [DomainRecord] {
        guard isSearching else { return appState.allDomains }
        let query = domainSearchText.lowercased()
        return appState.allDomains.filter { $0.domain.lowercased().contains(query) }
    }

    private var hasMoreDomains: Bool {
        appState.allDomains.count > topDomainCount
    }

    private var alphabeticalGroups: [(letter: String, domains: [DomainRecord])] {
        let source = isSearching ? filteredDomains : appState.allDomains
        let grouped = Dictionary(grouping: source) { record -> String in
            guard let first = record.domain.first else { return "#" }
            return first.isLetter ? String(first).uppercased() : "#"
        }
        return grouped.sorted { $0.key < $1.key }
            .map { (letter: $0.key, domains: $0.value.sorted { $0.domain < $1.domain }) }
    }

    // MARK: - Body

    var body: some View {
        if appState.allContacts.isEmpty {
            ContentUnavailableView(
                "No Contacts",
                systemImage: "tray",
                description: Text("Import emails to see\ndomains and contacts")
            )
        } else {
            List(selection: $selectedDomain) {
                Section("All") {
                    ForEach([AppState.allDomainsSentinel], id: \.self) { key in
                        Label("All Contacts", systemImage: "person.3")
                            .font(.subheadline)
                            .badge(appState.allContacts.count)
                            .tag(key as String?)
                    }
                }

                Section("Domains (\(appState.allDomains.count))") {
                    if isSearching {
                        searchResultsList
                    } else if showAllDomains {
                        alphabeticalDomainList
                    } else {
                        topDomainsList
                    }
                }

                Section("Tags") {
                    if appState.allTags.isEmpty {
                        Text("No tags assigned")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.allTags, id: \.self) { tag in
                            Label {
                                Text(tag)
                                    .font(.subheadline)
                            } icon: {
                                Image(systemName: "tag")
                                    .font(.caption)
                                    .foregroundStyle(tag.tagColor())
                            }
                            .badge(appState.contactsWithTag(tag).count)
                            .tag("tag:\(tag)" as String?)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $domainSearchText, placement: .sidebar, prompt: "Filter domains\u{2026}")
        }
    }

    // MARK: - Mode A: Top Domains (Default)

    @ViewBuilder
    private var topDomainsList: some View {
        let topDomains = Array(appState.allDomains.prefix(topDomainCount))
        ForEach(topDomains, id: \.domain) { record in
            domainRow(record)
        }

        if hasMoreDomains {
            Button(action: { showAllDomains = true }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                    Text("Show all (\(appState.allDomains.count))")
                        .font(.caption)
                }
                .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Mode B: Search Results

    @ViewBuilder
    private var searchResultsList: some View {
        if filteredDomains.isEmpty {
            ContentUnavailableView.search(text: domainSearchText)
        } else {
            ForEach(filteredDomains, id: \.domain) { record in
                domainRow(record)
            }
        }
    }

    // MARK: - Mode C: All Domains (Alphabetical)

    @ViewBuilder
    private var alphabeticalDomainList: some View {
        Button(action: {
            showAllDomains = false
            domainSearchText = ""
        }) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.up")
                    .font(.caption2)
                Text("Show top \(topDomainCount)")
                    .font(.caption)
            }
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)

        ForEach(alphabeticalGroups, id: \.letter) { group in
            DisclosureGroup {
                ForEach(group.domains, id: \.domain) { record in
                    domainRow(record)
                }
            } label: {
                Text(group.letter)
                    .font(.subheadline.weight(.medium))
                    .badge(group.domains.count)
            }
        }
    }

    // MARK: - Shared Domain Row

    private func domainRow(_ record: DomainRecord) -> some View {
        Label {
            Text(record.domain)
                .font(.subheadline)
                .lineLimit(1)
        } icon: {
            Image(systemName: isPersonalDomain(record.domain) ? "person" : "building.2")
                .font(.caption)
                .foregroundStyle(isPersonalDomain(record.domain) ? .orange : Color.accentColor)
        }
        .badge(record.contactCount)
        .tag(record.domain as String?)
    }

    // MARK: - Helpers

    private func isPersonalDomain(_ domain: String) -> Bool {
        RegexPatterns.freeEmailProviders.contains(domain.lowercased())
    }
}
