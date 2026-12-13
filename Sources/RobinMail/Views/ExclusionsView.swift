import SwiftUI

/// Shows all hidden domains and email addresses, allowing the user to restore (unhide) them
/// or manually add new ones.
struct ExclusionsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss
    @State private var selectedSection: HiddenSection = .domains
    @State private var newDomain = ""
    @State private var newEmail = ""
    @State private var newPattern = ""

    enum HiddenSection: String, CaseIterable {
        case domains = "Domains"
        case emails = "Emails"
        case patterns = "Patterns"
    }

    private var totalHidden: Int {
        appState.blacklist.excludedDomains.count
            + appState.blacklist.excludedEmails.count
            + appState.blacklist.excludedPatterns.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hidden Items")
                        .font(.headline)
                    Text("Manage domains, emails, and patterns excluded from imports")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(totalHidden) hidden")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding()

            Divider()

            // Section picker
            Picker("", selection: $selectedSection) {
                ForEach(HiddenSection.allCases, id: \.self) { section in
                    Text(sectionLabel(section)).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 10)

            // Content
            switch selectedSection {
            case .domains:
                domainsSection
            case .emails:
                emailsSection
            case .patterns:
                patternsSection
            }

            Divider()

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 560, height: 480)
    }

    // MARK: - Domains Section

    private var domainsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Add domain to hide (e.g. example.com)", text: $newDomain)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addDomain)
                Button("Add", action: addDomain)
                    .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            if appState.blacklist.excludedDomains.isEmpty {
                emptyState(icon: "globe", text: "No hidden domains")
            } else {
                List {
                    ForEach(appState.blacklist.excludedDomains.sorted(), id: \.self) { domain in
                        HStack {
                            Image(systemName: "globe")
                                .foregroundStyle(.secondary)
                            Text(domain)
                            Spacer()
                            Button(action: {
                                appState.unhideDomain(domain)
                            }) {
                                Label("Restore", systemImage: "arrow.uturn.backward")
                            }
                            .controlSize(.small)
                            .help("Unhide this domain")
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - Emails Section

    private var emailsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Add email to hide (e.g. noreply@example.com)", text: $newEmail)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addEmail)
                Button("Add", action: addEmail)
                    .disabled(newEmail.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            if appState.blacklist.excludedEmails.isEmpty {
                emptyState(icon: "envelope", text: "No hidden email addresses")
            } else {
                List {
                    ForEach(appState.blacklist.excludedEmails.sorted(), id: \.self) { email in
                        HStack {
                            Image(systemName: "envelope")
                                .foregroundStyle(.secondary)
                            Text(email)
                            Spacer()
                            Button(action: {
                                appState.unhideEmail(email)
                            }) {
                                Label("Restore", systemImage: "arrow.uturn.backward")
                            }
                            .controlSize(.small)
                            .help("Unhide this email address")
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - Patterns Section

    private var patternsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Add pattern (e.g. *@newsletter.example.com)", text: $newPattern)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addPattern)
                Button("Add", action: addPattern)
                    .disabled(newPattern.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            if appState.blacklist.excludedPatterns.isEmpty {
                emptyState(icon: "textformat", text: "No hidden patterns")
            } else {
                List {
                    ForEach(Array(appState.blacklist.excludedPatterns.enumerated()), id: \.offset) { index, pattern in
                        HStack {
                            Image(systemName: "textformat")
                                .foregroundStyle(.secondary)
                            Text(pattern)
                                .font(.system(.body, design: .monospaced))
                            Spacer()
                            Button(action: {
                                appState.unhidePattern(at: index)
                            }) {
                                Label("Remove", systemImage: "arrow.uturn.backward")
                            }
                            .controlSize(.small)
                            .help("Remove this pattern")
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - Add Actions

    private func addDomain() {
        let domain = newDomain.trimmingCharacters(in: .whitespaces).lowercased()
        guard !domain.isEmpty else { return }
        appState.hideDomain(domain)
        newDomain = ""
    }

    private func addEmail() {
        let email = newEmail.trimmingCharacters(in: .whitespaces).lowercased()
        guard !email.isEmpty else { return }
        appState.hideEmail(email)
        newEmail = ""
    }

    private func addPattern() {
        let pattern = newPattern.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return }
        appState.blacklist.addPattern(pattern)
        appState.saveHiddenItems()
        appState.applyPatternFilter(pattern)
        newPattern = ""
    }

    // MARK: - Helpers

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundStyle(.secondary.opacity(0.5))
            Text(text)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sectionLabel(_ section: HiddenSection) -> String {
        switch section {
        case .domains:
            let count = appState.blacklist.excludedDomains.count
            return count > 0 ? "Domains (\(count))" : "Domains"
        case .emails:
            let count = appState.blacklist.excludedEmails.count
            return count > 0 ? "Emails (\(count))" : "Emails"
        case .patterns:
            let count = appState.blacklist.excludedPatterns.count
            return count > 0 ? "Patterns (\(count))" : "Patterns"
        }
    }
}
