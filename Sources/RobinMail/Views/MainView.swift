import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var folderMonitor: FolderMonitor
    @State private var showDuplicateReview = false
    @State private var showDuplicateDashboard = false
    @State private var showIncompleteContacts = false
    @State private var showHidden = false
    @State private var showImport = false
    @State private var showReviewBar = true
    @State private var showDeleteConfirmation = false
    @State private var showError = false
    @State private var errorMessage = ""

    private var hiddenCount: Int {
        appState.blacklist.excludedDomains.count + appState.blacklist.excludedEmails.count
    }

    var body: some View {
        resultsView
            .toolbar {
                // MARK: Import / Export
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: { showImport = true }) {
                        Label("Import Emails", systemImage: "square.and.arrow.down")
                    }
                    .help("Import .eml files via folder picker or drag & drop (Cmd+O)")
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(appState.isProcessing)

                    exportMenu
                        .disabled(!appState.hasResults)
                }

                // MARK: Data Quality / Utilities
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(action: { showDuplicateReview = true }) {
                        Label("Conflicts", systemImage: "exclamationmark.triangle")
                    }
                    .help("Review contacts with conflicting name or company data")
                    .disabled(!appState.hasResults)

                    Button(action: { showDuplicateDashboard = true }) {
                        Label(
                            appState.duplicateGroups.isEmpty
                                ? "Potential Duplicates"
                                : "Potential Duplicates (\(appState.duplicateGroups.count))",
                            systemImage: "person.2.fill"
                        )
                    }
                    .help("Find and merge potential duplicate contacts across different email addresses")
                    .disabled(!appState.hasResults)

                    Button(action: { showHidden = true }) {
                        Label(hiddenCount > 0 ? "Hidden (\(hiddenCount))" : "Hidden",
                              systemImage: "eye.slash")
                    }
                    .help("View and manage hidden emails and domains")

                    Button(action: { showDeleteConfirmation = true }) {
                        Label(appState.selectedForExport.isEmpty
                              ? "Delete"
                              : "Delete (\(appState.selectedForExport.count))",
                              systemImage: "trash")
                    }
                    .help("Delete selected contacts")
                    .disabled(appState.selectedForExport.isEmpty)

                    Button(action: openManual) {
                        Label("Manual", systemImage: "info.circle")
                    }
                    .help("Open RobinMail manual (Cmd+?)")

                    if folderMonitor.isMonitoring {
                        Label("Monitoring", systemImage: "folder.badge.gearshape")
                            .foregroundStyle(.green)
                            .accessibilityLabel("Folder monitoring active")
                            .help(monitoringTooltip)
                    }

                    SettingsLink {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .help("Open settings (Cmd+,)")
                }
            }
            .frame(minWidth: 1100, minHeight: 600)
            .sheet(isPresented: $showImport) {
                ImportSheet(onChoose: openImportPicker)
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showDuplicateReview) {
                DuplicateReviewView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showDuplicateDashboard) {
                DuplicateDashboardView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showIncompleteContacts) {
                IncompleteContactsView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showHidden) {
                ExclusionsView()
                    .environmentObject(appState)
            }
            .onChange(of: appState.isProcessing) { _, processing in
                if processing { showReviewBar = true }
            }
            .onChange(of: appState.lastError) { _, newError in
                if let error = newError {
                    errorMessage = error
                    showError = true
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { appState.lastError = nil }
            } message: {
                Text(errorMessage)
            }
            .alert("Delete Selected Contacts", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Delete \(appState.selectedForExport.count)", role: .destructive) {
                    let ids = appState.selectedForExport
                    appState.deleteContacts(ids: ids)
                    appState.deselectAll()
                }
            } message: {
                Text("Are you sure you want to delete \(appState.selectedForExport.count) selected contact(s)? This cannot be undone.")
            }
    }

    // MARK: - Results View (3-column layout)

    private var resultsView: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                // Tab picker
                HStack(spacing: 6) {
                    ForEach(SidebarTab.allCases, id: \.self) { tab in
                        Button(action: { appState.selectedTab = tab }) {
                            Text(tab.rawValue)
                                .font(.subheadline)
                                .fontWeight(appState.selectedTab == tab ? .semibold : .regular)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(
                                    appState.selectedTab == tab
                                        ? Color.accentColor.opacity(0.15)
                                        : Color.secondary.opacity(0.08)
                                )
                                .foregroundStyle(appState.selectedTab == tab ? Color.accentColor : .secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()

                switch appState.selectedTab {
                case .contacts:
                    DomainGroupView(selectedDomain: $appState.selectedDomain)
                case .summary:
                    RunSummaryView()
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } content: {
            VStack(spacing: 0) {
                if appState.isProcessing {
                    ProcessingProgressView()
                    Divider()
                }

                if showReviewBar && appState.hasResults && !appState.isProcessing {
                    PostImportReviewBar(
                        onReviewDuplicates: { showDuplicateDashboard = true },
                        onReviewConflicts: { showDuplicateReview = true },
                        onReviewIncomplete: { showIncompleteContacts = true },
                        onExport: { exportCSV(preset: .standard) },
                        onDismiss: { showReviewBar = false }
                    )
                }

                ContactsTableView(selectedContactID: $appState.selectedContactID)
            }
            .navigationSplitViewColumnWidth(min: 550, ideal: 700)
        } detail: {
            if let contact = appState.selectedContact {
                ContactDetailView(
                    contact: contact,
                    availableTags: appState.availableTags,
                    onUpdate: { appState.updateContact($0) },
                    onToggleTag: { id, tag in appState.toggleTag(contactID: id, tag: tag) },
                    onAddTag: { appState.addAvailableTag($0) },
                    onHideEmail: { appState.hideEmail($0) },
                    onHideDomain: { appState.hideDomain($0) }
                )
                .id(contact.id)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary.opacity(0.5))
                    Text("Select a contact to see details")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Export Menu

    private var exportMenu: some View {
        Menu {
            Button(action: { exportCSV(preset: .standard) }) {
                Label("Export as CSV", systemImage: "tablecells")
            }
            .keyboardShortcut("e", modifiers: .command)

            Button(action: { exportCSV(preset: .excel) }) {
                Label("Export as CSV for Excel", systemImage: "tablecells.badge.ellipsis")
            }
            .help("Keeps phone numbers with their leading + when the file is opened in Excel")

            Button(action: exportVCard) {
                Label("Export as vCard (.vcf)", systemImage: "person.crop.rectangle")
            }

            Divider()

            Button(action: copyTableAction) {
                Label("Copy to Clipboard", systemImage: "doc.on.doc")
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
    }

    // MARK: - Import Picker

    private func openImportPicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "eml"),
            UTType(filenameExtension: "emf"),
            UTType(filenameExtension: "mbox"),
            .folder,
        ].compactMap { $0 }
        panel.message = "Select email files (.eml, .mbox) or a folder containing them"
        panel.prompt = "Import"

        if panel.runModal() == .OK {
            let urls = panel.urls
            guard !urls.isEmpty else { return }
            showImport = false
            Task { await appState.startProcessing(urls: urls) }
        }
    }

    // MARK: - Export Actions

    private func exportCSV(preset: CSVExporter.Preset) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "contacts_\(preset.rawValue.lowercased()).csv"
        panel.prompt = "Export"
        if panel.runModal() == .OK, let url = panel.url {
            do { try appState.exportToCSV(destination: url, preset: preset) }
            catch { appState.lastError = "Export failed: \(error.localizedDescription)" }
        }
    }

    private func exportVCard() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "vcf")].compactMap { $0 }
        panel.nameFieldStringValue = "contacts.vcf"
        panel.prompt = "Export"
        if panel.runModal() == .OK, let url = panel.url {
            do { try appState.exportToVCard(destination: url) }
            catch { appState.lastError = "Export failed: \(error.localizedDescription)" }
        }
    }

    private func copyTableAction() {
        appState.copyContactsAsTable()
    }

    // MARK: - Manual

    private var monitoringTooltip: String {
        var parts = ["Folder monitoring active"]
        if let path = folderMonitor.monitoredFolderPath {
            parts.append(path)
        }
        if let date = folderMonitor.lastScanDate {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            let relative = formatter.localizedString(for: date, relativeTo: Date())
            parts.append("Last scan: \(relative)")
        }
        return parts.joined(separator: "\n")
    }

    private func openManual() {
        if let folderURL = Bundle.main.url(forResource: "Resources", withExtension: nil) {
            let manualURL = folderURL.appendingPathComponent("manual.html")
            if FileManager.default.fileExists(atPath: manualURL.path) {
                NSWorkspace.shared.open(manualURL)
                return
            }
        }
        if let manualURL = Bundle.main.url(forResource: "manual", withExtension: "html") {
            NSWorkspace.shared.open(manualURL)
            return
        }
        let executableURL = Bundle.main.executableURL?
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/RobinMail/Resources/manual.html")
        if let fallbackURL = executableURL,
           FileManager.default.fileExists(atPath: fallbackURL.path)
        {
            NSWorkspace.shared.open(fallbackURL)
        }
    }
}
