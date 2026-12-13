import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var folderMonitor: FolderMonitor
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue
    @AppStorage(AppState.keepDeletedContactsDeletedKey) private var keepDeletedContactsDeleted = true
    @State private var newAllowedDomain = ""
    @State private var newMappingDomain = ""
    @State private var newMappingCompany = ""
    @State private var newMappingTag = ""
    @State private var newTagName = ""
    @State private var editingTag: String?
    @State private var editingTagName = ""
    @State private var newAliasOldDomain = ""
    @State private var newAliasNewDomain = ""
    @State private var isMonitoringEnabled = false
    @State private var selectedPollingInterval: PollingInterval = .fiveMinutes
    @State private var selectedLookbackWindow: LookbackWindow = .oneWeek
    @State private var domainGroupSuggestions: [DomainGroupSuggestion] = []
    @State private var dismissedGroupBaseNames: Set<String> = []
    @State private var hasScannedForGroups = false

    var body: some View {
        TabView {
            folderMonitorTab
                .tabItem { Label("Folder Monitor", systemImage: "folder.badge.gearshape") }

            importTab
                .tabItem { Label("Import", systemImage: "square.and.arrow.down") }

            appearanceTab
                .tabItem { Label("Appearance", systemImage: "paintbrush") }

            tagsTab
                .tabItem { Label("Tags", systemImage: "tag") }

            allowlistTab
                .tabItem { Label("Allowlist", systemImage: "checkmark.shield") }

            companyMappingTab
                .tabItem { Label("Company Mapping", systemImage: "building.2") }

            domainAliasTab
                .tabItem { Label("Domain Aliases", systemImage: "arrow.triangle.2.circlepath") }

            smartGroupingTab
                .tabItem { Label("Smart Grouping", systemImage: "rectangle.3.group") }
        }
        .frame(width: 700, height: 520)
    }

    // MARK: - Folder Monitor

    private var folderMonitorTab: some View {
        Group {
            Form {
                Section {
                    Text("Monitors a folder for new email files (.emlx, .eml, .emf, .mbox). New files are picked up within seconds of appearing, with a regular check as a backup. Each scan checks for new messages within the configured lookback window. To import older emails, use File \u{2192} Import or drag and drop.")
                        .foregroundStyle(.secondary)
                }

                Section("Folder") {
                    HStack {
                        if let path = folderMonitor.monitoredFolderPath {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(path)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(path)
                        } else {
                            Text("No folder selected")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Choose Folder") {
                            folderMonitor.selectFolder()
                        }
                        .controlSize(.small)
                        if folderMonitor.monitoredFolderPath != nil {
                            Button(action: { folderMonitor.clearFolder() }) {
                                Image(systemName: "xmark.circle")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .help("Remove monitored folder")
                        }
                    }

                    Toggle("Enable automatic monitoring", isOn: $isMonitoringEnabled)
                    .disabled(folderMonitor.monitoredFolderPath == nil)
                    .onChange(of: isMonitoringEnabled) { _, enabled in
                        folderMonitor.store.setEnabled(enabled)
                        if enabled {
                            folderMonitor.configure(appState: appState)
                            folderMonitor.startMonitoring()
                        } else {
                            folderMonitor.stopMonitoring()
                        }
                    }
                }

                Section("Timing") {
                    Picker("Also check every", selection: $selectedPollingInterval) {
                        ForEach(PollingInterval.allCases) { interval in
                            Text(interval.displayName).tag(interval)
                        }
                    }
                    .onChange(of: selectedPollingInterval) { _, newInterval in
                        folderMonitor.store.updatePollingInterval(newInterval.rawValue)
                        if folderMonitor.isMonitoring {
                            folderMonitor.restartMonitoring()
                        }
                    }

                    Picker("Scan emails from the last", selection: $selectedLookbackWindow) {
                        ForEach(LookbackWindow.allCases) { window in
                            Text(window.displayName).tag(window)
                        }
                    }
                    .onChange(of: selectedLookbackWindow) { _, newWindow in
                        folderMonitor.store.setLookbackWindow(newWindow)
                    }
                }

                Section("Status") {
                    HStack {
                        Image(systemName: folderMonitor.isMonitoring ? "circle.fill" : "circle")
                            .foregroundStyle(folderMonitor.isMonitoring ? .green : .secondary)
                            .font(.caption2)
                        Text(folderMonitor.isMonitoring ? "Monitoring active" : "Monitoring inactive")
                            .foregroundStyle(folderMonitor.isMonitoring ? .primary : .secondary)
                    }

                    if let date = folderMonitor.lastScanDate {
                        HStack {
                            Text("Last scan:")
                                .foregroundStyle(.secondary)
                            Text(date, style: .relative)
                                .foregroundStyle(.secondary)
                            Text("ago")
                                .foregroundStyle(.secondary)
                            if folderMonitor.lastScanNewFiles > 0 {
                                Text("(\(folderMonitor.lastScanNewFiles) new files)")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .font(.caption)
                    }

                    HStack {
                        Text("Processed files tracked:")
                            .foregroundStyle(.secondary)
                        Text("\(folderMonitor.store.config.processedFiles.count)")
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)

                    if let error = folderMonitor.lastScanError {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .foregroundStyle(.red)
                        }
                        .font(.caption)
                    }
                }

                Section("Actions") {
                    HStack {
                        Button {
                            Task {
                                folderMonitor.configure(appState: appState)
                                await folderMonitor.scanNow()
                            }
                        } label: {
                            if folderMonitor.isScanning {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.6)
                                    Text("Scanning…")
                                }
                            } else {
                                Text("Scan Now")
                            }
                        }
                        .disabled(folderMonitor.monitoredFolderPath == nil || appState.isProcessing || folderMonitor.isScanning)

                        Button("Clear History") {
                            folderMonitor.store.clearProcessedFiles()
                            folderMonitor.store.setMonitoringStartDate(Date())
                            appState.objectWillChange.send()
                        }
                        .help("Reset processed file tracking and start fresh.")
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding()
        .onAppear {
            isMonitoringEnabled = folderMonitor.store.config.isEnabled
            selectedPollingInterval = PollingInterval.allCases.first { $0.rawValue == folderMonitor.store.config.pollingInterval } ?? .fiveMinutes
            selectedLookbackWindow = folderMonitor.store.config.lookbackWindow
        }
    }

    // MARK: - Appearance

    // MARK: - Import

    private var importTab: some View {
        Form {
            Section("Deleted contacts") {
                Toggle("Keep deleted contacts deleted", isOn: $keepDeletedContactsDeleted)
                Text(keepDeletedContactsDeleted
                     ? "Contacts you delete stay deleted, even when you import emails that contain them again."
                     : "Contacts you delete come back when you import emails that contain them again. The others stay on the deleted list.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text(appState.deletedEmails.isEmpty
                         ? "No deleted contacts are remembered."
                         : "\(appState.deletedEmails.count) deleted contact\(appState.deletedEmails.count == 1 ? " is" : "s are") remembered.")
                    Spacer()
                    Button("Forget Deleted Contacts") {
                        appState.forgetDeletedContacts()
                    }
                    .disabled(appState.deletedEmails.isEmpty)
                    .help("Lets deleted contacts be imported again. Contacts already removed from the list are not brought back until you import their emails again.")
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        Form {
            Section("Theme") {
                Picker("Appearance", selection: Binding(
                    get: { AppearanceMode(rawValue: appearanceMode) ?? .system },
                    set: { appearanceMode = $0.rawValue }
                )) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                .onChange(of: appearanceMode) { _, _ in
                    let mode = AppearanceMode(rawValue: appearanceMode) ?? .system
                    NSApp.appearance = mode.nsAppearance
                }
            }

            Section {
                Text("\"System\" follows your macOS appearance setting.")
                    .foregroundStyle(.secondary)
                Text("Shortcuts: Cmd+Shift+0 (System), Cmd+Shift+1 (Light), Cmd+Shift+2 (Dark)")
                    .foregroundStyle(.secondary.opacity(0.7))
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Allowlist

    private var allowlistTab: some View {
        Form {
            Section("Settings") {
                Toggle("Enable allowlist mode", isOn: $appState.blacklist.isAllowlistMode)
                    .onChange(of: appState.blacklist.isAllowlistMode) { _, _ in appState.saveHiddenItems() }

                Text("When enabled, only contacts from allowed domains are extracted.")
                    .foregroundStyle(.secondary)

                Toggle("Also allow public email domains (Gmail, Hotmail, Outlook, Yahoo, etc.)", isOn: $appState.blacklist.allowPublicDomains)
                    .onChange(of: appState.blacklist.allowPublicDomains) { _, _ in appState.saveHiddenItems() }

                Text("\(Blacklist.publicDomains.count) common public email domains are included.")
                    .foregroundStyle(.secondary)
            }

            Section("Allowed Domains") {
                List {
                    ForEach(appState.blacklist.allowedDomains.sorted(), id: \.self) { domain in
                        HStack {
                            Text(domain)
                            Spacer()
                            Button(action: {
                                appState.blacklist.removeAllowedDomain(domain)
                                appState.saveHiddenItems()
                            }) {
                                Image(systemName: "minus.circle").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minHeight: 120)

                HStack {
                    TextField("Add allowed domain", text: $newAllowedDomain)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addAllowedDomain() }
                    Button("Add", action: addAllowedDomain)
                        .disabled(newAllowedDomain.trimmed.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Company Mapping

    private var companyMappingTab: some View {
        Form {
            Section {
                Text("Override inferred company names for specific domains. Optionally auto-assign a tag to all contacts from that domain.")
                    .foregroundStyle(.secondary)
            }

            Section("Mappings") {
                List {
                    ForEach(appState.companyMappingStore.mappings.sorted(by: { $0.key < $1.key }), id: \.key) { domain, mapping in
                        HStack(spacing: 8) {
                            Text(domain)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 120, alignment: .leading)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(mapping.company)
                                .fontWeight(.medium)
                            if let tag = mapping.tag, !tag.isEmpty {
                                Text(tag)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(tag.tagColor().opacity(0.2))
                                    .foregroundStyle(tag.tagColor())
                                    .cornerRadius(4)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { mapping.tag ?? "" },
                                set: { newTag in
                                    appState.setCompanyMappingTag(newTag.isEmpty ? nil : newTag, forDomain: domain)
                                }
                            )) {
                                Text("No tag").tag("")
                                ForEach(appState.availableTags, id: \.self) { tag in
                                    Text(tag).tag(tag)
                                }
                            }
                            .frame(width: 120)
                            .controlSize(.small)
                            Button(action: {
                                appState.removeCompanyMapping(forDomain: domain)
                            }) {
                                Image(systemName: "minus.circle").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minHeight: 120)

                HStack {
                    TextField("Domain", text: $newMappingDomain)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 100)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                    TextField("Company", text: $newMappingCompany)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 120)
                    Picker("Tag", selection: $newMappingTag) {
                        Text("No tag").tag("")
                        ForEach(appState.availableTags, id: \.self) { tag in
                            Text(tag).tag(tag)
                        }
                    }
                    .frame(width: 120)
                    .controlSize(.small)
                    Button("Add", action: addMapping)
                        .disabled(newMappingDomain.trimmed.isEmpty || newMappingCompany.trimmed.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Tags

    private var tagsTab: some View {
        Form {
            Section {
                Text("Manage tags used to categorize contacts. Deleting a tag removes it from all contacts.")
                    .foregroundStyle(.secondary)
            }

            Section("Tags") {
                List {
                    ForEach(appState.availableTags, id: \.self) { tag in
                        HStack {
                            if editingTag == tag {
                                TextField("Tag name", text: $editingTagName)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { commitTagRename(from: tag) }
                                Button("Save") { commitTagRename(from: tag) }
                                    .controlSize(.small)
                                Button("Cancel") { editingTag = nil }
                                    .controlSize(.small)
                            } else {
                                Circle()
                                    .fill(tag.tagColor())
                                    .frame(width: 8, height: 8)
                                Text(tag)
                                Spacer()
                                Text("\(appState.contactsWithTag(tag).count) contacts")
                                    .foregroundStyle(.secondary)
                                Button(action: {
                                    editingTag = tag
                                    editingTagName = tag
                                }) {
                                    Image(systemName: "pencil")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                Button(action: { appState.removeAvailableTag(tag) }) {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .frame(minHeight: 180)

                HStack {
                    TextField("New tag name", text: $newTagName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addTag() }
                    Button("Add Tag", action: addTag)
                        .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func addTag() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        appState.addAvailableTag(name)
        newTagName = ""
    }

    private func commitTagRename(from oldName: String) {
        let newName = editingTagName.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != oldName else {
            editingTag = nil
            return
        }
        appState.renameAvailableTag(from: oldName, to: newName)
        editingTag = nil
    }

    // MARK: - Domain Aliases

    private var domainAliasTab: some View {
        Form {
            Section {
                Text("Map old domain names to their current versions when a company changes its name or domain.")
                    .foregroundStyle(.secondary)

                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("This converts the domain name in the email address (e.g., user@oldcompany.nl \u{2192} user@newcompany.nl). The first part of the email address (before @) is not changed.")
                        .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            Section("Aliases") {
                List {
                    ForEach(appState.domainAliasStore.aliases.sorted(by: { $0.key < $1.key }), id: \.key) { oldDomain, newDomain in
                        HStack(spacing: 8) {
                            Text(oldDomain)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 140, alignment: .leading)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(newDomain)
                                .fontWeight(.medium)
                            Spacer()
                            Button(action: {
                                appState.removeDomainAlias(oldDomain: oldDomain)
                            }) {
                                Image(systemName: "minus.circle").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minHeight: 120)

                HStack {
                    TextField("Old domain", text: $newAliasOldDomain)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 180)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                    TextField("New domain", text: $newAliasNewDomain)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 180)
                    Button("Add", action: addDomainAlias)
                        .disabled(newAliasOldDomain.trimmed.isEmpty || newAliasNewDomain.trimmed.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Smart Grouping

    private var smartGroupingTab: some View {
        Form {
            Section {
                Text("Detect domains that belong to the same company (e.g. acme.com, acme.nl, acme.co.uk) and group them under one company name.")
                    .foregroundStyle(.secondary)

                Button("Scan for Domain Groups") {
                    let allSuggestions = DomainGroupDetector.detectGroups(from: appState.allDomains)
                    let mappedDomains = Set(appState.companyMappingStore.mappings.keys)
                    domainGroupSuggestions = allSuggestions.filter { suggestion in
                        !dismissedGroupBaseNames.contains(suggestion.baseName) &&
                        !suggestion.domains.allSatisfy { mappedDomains.contains($0.lowercased()) }
                    }
                    hasScannedForGroups = true
                }
                .disabled(appState.allDomains.isEmpty)
            }

            if hasScannedForGroups && domainGroupSuggestions.isEmpty {
                Section {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.green)
                        Text("No related domain groups found. All your domains are unique.")
                    }
                    .font(.subheadline)
                }
            }

            ForEach(domainGroupSuggestions) { suggestion in
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(suggestion.suggestedCompany)
                                .font(.headline)
                            Spacer()
                            Text("\(suggestion.totalContacts) contacts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(suggestion.domains, id: \.self) { domain in
                            HStack(spacing: 6) {
                                Image(systemName: "globe")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(domain)
                                    .font(.subheadline)
                                Spacer()
                                let count = appState.allDomains.first { $0.domain == domain }?.contactCount ?? 0
                                Text("\(count)")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack {
                            Button("Apply") {
                                for domain in suggestion.domains {
                                    appState.setCompanyMapping(suggestion.suggestedCompany, forDomain: domain)
                                }
                                domainGroupSuggestions.removeAll { $0.id == suggestion.id }
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Dismiss") {
                                dismissedGroupBaseNames.insert(suggestion.baseName)
                                domainGroupSuggestions.removeAll { $0.id == suggestion.id }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.top, 4)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Actions

    private func addDomainAlias() {
        let old = newAliasOldDomain.trimmed.lowercased()
        let new = newAliasNewDomain.trimmed.lowercased()
        guard !old.isEmpty, !new.isEmpty, old != new else { return }
        appState.addDomainAlias(from: old, to: new)
        newAliasOldDomain = ""
        newAliasNewDomain = ""
    }

    private func addAllowedDomain() {
        let d = newAllowedDomain.trimmed.lowercased()
        guard !d.isEmpty else { return }
        appState.blacklist.addAllowedDomain(d)
        appState.saveHiddenItems()
        newAllowedDomain = ""
    }

    private func addMapping() {
        let d = newMappingDomain.trimmed.lowercased()
        let c = newMappingCompany.trimmed
        guard !d.isEmpty && !c.isEmpty else { return }
        appState.setCompanyMapping(c, forDomain: d, tag: newMappingTag.isEmpty ? nil : newMappingTag)
        newMappingDomain = ""
        newMappingCompany = ""
        newMappingTag = ""
    }

}
