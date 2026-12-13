import SwiftUI

enum SidebarTab: String, CaseIterable {
    case summary = "Summary"
    case contacts = "Contacts"
}

@MainActor
final class AppState: ObservableObject {
    /// Sentinel value for "All Contacts" sidebar selection (not a real domain).
    static let allDomainsSentinel = "__all__"

    // MARK: - Published State

    @Published var selectedFolder: URL?
    @Published var isProcessing = false
    @Published var isFinalising = false
    @Published var processedFiles = 0
    @Published var totalFiles = 0
    @Published var currentFileName = ""
    @Published var allContacts: [Contact] = [] {
        didSet { contactsVersion &+= 1 }
    }
    @Published var allDomains: [DomainRecord] = []
    @Published var runLogs: [RunLogEntry] = []
    @Published var blacklist: Blacklist
    @Published var searchText = ""
    @Published var contactFilter: ContactFilter = .all
    @Published var selectedDomain: String? = AppState.allDomainsSentinel
    @Published var selectedContactID: UUID?
    @Published var selectedTab: SidebarTab = .summary
    @Published var lastError: String?
    @Published var processingErrors: [String] = []
    @Published var recentFolders: [URL] = []
    @Published var selectedForExport: Set<UUID> = []
    @Published var skippedDuplicates = 0

    // MARK: - Inline Table Editing

    /// The contact currently being inline-edited in the table.
    /// Shared via AppState so the detail panel can clear it when interacted with.
    @Published var editingTableContactID: UUID?

    /// Incremented every time a contact is updated via `updateContact()`.
    /// Observed by ContactDetailView to refresh @State fields after external edits.
    @Published var contactEditVersion = 0

    // MARK: - Duplicate Detection

    @Published var duplicateGroups: [DuplicateGroup] = []
    @Published var isDetectingDuplicates = false
    @Published var hasScannedDuplicates = false
    private let dismissedDuplicatesStore: DismissedDuplicatesStore
    private(set) var dismissedPairs: Set<String> = []

    // MARK: - Private

    private let batchProcessor: BatchProcessor
    private let blacklistStore: BlacklistStore
    let companyMappingStore: CompanyMappingStore
    let tagStore: TagStore
    let domainAliasStore: DomainAliasStore
    let folderMonitorStore: FolderMonitorStore
    let folderMonitor: FolderMonitor
    /// Tracks emails that were manually deleted so they don't reappear on re-import.
    /// Persisted so deletions survive app restarts.
    @Published private(set) var deletedEmails: Set<String> = []

    /// UserDefaults key for the "Keep deleted contacts deleted" setting.
    static let keepDeletedContactsDeletedKey = "keepDeletedContactsDeleted"

    /// When true (the default), contacts the user deleted are left out of every later import.
    /// When false, deleted contacts come back if they appear in the imported emails;
    /// only the contacts that came back are taken off the deleted list, so the rest
    /// stay remembered if the setting is turned on again.
    var keepDeletedContactsDeleted: Bool {
        UserDefaults.standard.object(forKey: Self.keepDeletedContactsDeletedKey) as? Bool ?? true
    }

    /// Applies the deleted-contacts setting to freshly imported contacts.
    /// On: deleted contacts are left out. Off: they are kept, and no longer counted as deleted.
    nonisolated static func applyDeletedSetting(
        to contacts: [Contact],
        deleted: Set<String>,
        keepDeleted: Bool
    ) -> (contacts: [Contact], deleted: Set<String>) {
        guard !deleted.isEmpty else { return (contacts, deleted) }
        if keepDeleted {
            return (contacts.filter { !deleted.contains($0.email.lowercased()) }, deleted)
        }
        var remaining = deleted
        for contact in contacts {
            remaining.remove(contact.email.lowercased())
        }
        return (contacts, remaining)
    }

    /// Runs `applyDeletedSetting` with the current setting and updates the deleted list.
    private func filterDeleted(_ contacts: [Contact]) -> [Contact] {
        let outcome = Self.applyDeletedSetting(
            to: contacts, deleted: deletedEmails, keepDeleted: keepDeletedContactsDeleted
        )
        if outcome.deleted != deletedEmails { deletedEmails = outcome.deleted }
        return outcome.contacts
    }

    /// Forget which contacts were deleted, so they can be imported again.
    func forgetDeletedContacts() {
        deletedEmails.removeAll()
        scheduleDebouncedSave()
    }
    /// Stash of contacts removed by hiding, keyed by lowercased email.
    /// Persisted, so unhiding restores contacts even after a restart or when
    /// the original email files have moved.
    private var hiddenContactStash: [String: Contact] = [:]

    // MARK: - Persistence

    private let contactStore: ContactStore
    private let runLogStore: RunLogStore
    /// Debounce task for saving contacts.
    private var saveWorkItem: Task<Void, Never>?
    /// Whether persistence has been configured (prevents double-load).
    private var persistenceConfigured = false

    // MARK: - Derived Data Caches

    /// Bumped on every change to `allContacts`. Derived lists below are recalculated
    /// only when this or their other inputs change, not on every redraw.
    private var contactsVersion = 0

    private struct FilterKey: Equatable {
        let version: Int
        let domain: String?
        let filter: ContactFilter
        let search: String
    }
    private var filteredCache: (key: FilterKey, contacts: [Contact])?
    private var allTagsCache: (version: Int, tags: [String])?
    private var conflictCountCache: (version: Int, count: Int)?
    private var incompleteCountCache: (version: Int, count: Int)?

    // MARK: - Computed

    var progress: Double {
        guard totalFiles > 0 else { return 0 }
        return Double(processedFiles) / Double(totalFiles)
    }

    var availableTags: [String] {
        tagStore.load()
    }

    var filteredContacts: [Contact] {
        let key = FilterKey(version: contactsVersion, domain: selectedDomain, filter: contactFilter, search: searchText)
        if let cache = filteredCache, cache.key == key {
            return cache.contacts
        }
        let result = computeFilteredContacts()
        filteredCache = (key, result)
        return result
    }

    private func computeFilteredContacts() -> [Contact] {
        var result = allContacts

        if let domain = selectedDomain, domain != Self.allDomainsSentinel, !domain.isEmpty {
            if domain.hasPrefix("tag:") {
                let tag = String(domain.dropFirst(4))
                result = result.filter { $0.tags.contains(tag) }
            } else if domain.hasPrefix("letter:") {
                let letter = String(domain.dropFirst(7)).lowercased()
                result = result.filter { $0.domain.lowercased().hasPrefix(letter) }
            } else {
                result = result.filter { $0.domain == domain }
            }
        }

        if contactFilter != .all {
            result = result.filter { contactFilter.matches($0) }
        }

        if !searchText.isEmpty {
            let query = searchText.lowercased()
            result = result.filter { contact in
                contact.email.lowercased().contains(query)
                    || contact.firstName.lowercased().contains(query)
                    || contact.lastName.lowercased().contains(query)
                    || contact.company.lowercased().contains(query)
                    || contact.domain.lowercased().contains(query)
                    || contact.tags.contains(where: { $0.lowercased().contains(query) })
            }
        }

        return result
    }

    var selectedContact: Contact? {
        guard let id = selectedContactID else { return nil }
        return allContacts.first { $0.id == id }
    }

    var hasResults: Bool { !allContacts.isEmpty }

    /// Number of contacts with conflicting name or company data across source files.
    var conflictCount: Int {
        if let cache = conflictCountCache, cache.version == contactsVersion { return cache.count }
        let count = computeConflictCount()
        conflictCountCache = (contactsVersion, count)
        return count
    }

    private func computeConflictCount() -> Int {
        allContacts.reduce(0) { count, contact in
            guard contact.evidence.count > 1 else { return count }
            let nameValues = Set(contact.evidence.filter { $0.fieldName == "name" }.map(\.value))
            let companyValues = Set(contact.evidence.filter { $0.fieldName == "company" }.map(\.value))
            return (nameValues.count > 1 || companyValues.count > 1) ? count + 1 : count
        }
    }

    /// Number of contacts with incomplete name or missing company data.
    var incompleteCount: Int {
        if let cache = incompleteCountCache, cache.version == contactsVersion { return cache.count }
        let count = allContacts.count { $0.hasIncompleteName || $0.isMissingCompany }
        incompleteCountCache = (contactsVersion, count)
        return count
    }

    /// Contacts to export: selected ones if any are selected, otherwise all filtered contacts.
    var contactsToExport: [Contact] {
        if selectedForExport.isEmpty {
            return filteredContacts
        }
        return filteredContacts.filter { selectedForExport.contains($0.id) }
    }

    func selectAllFiltered() {
        for contact in filteredContacts {
            selectedForExport.insert(contact.id)
        }
    }

    func deselectAll() {
        selectedForExport.removeAll()
    }

    /// Tracks the last checkbox that was toggled, for shift-click range selection.
    var lastToggledContactID: UUID?

    func toggleExportSelection(_ id: UUID, shiftHeld: Bool = false, commandHeld: Bool = false) {
        if shiftHeld, let lastID = lastToggledContactID {
            // Shift-click: select range between last toggled and current
            let list = filteredContacts
            if let lastIndex = list.firstIndex(where: { $0.id == lastID }),
               let currentIndex = list.firstIndex(where: { $0.id == id }) {
                let range = min(lastIndex, currentIndex)...max(lastIndex, currentIndex)
                for i in range {
                    selectedForExport.insert(list[i].id)
                }
            }
        } else if commandHeld {
            // Command-click: toggle individual without clearing others
            if selectedForExport.contains(id) {
                selectedForExport.remove(id)
            } else {
                selectedForExport.insert(id)
            }
        } else if selectedForExport.contains(id) {
            // Unchecking: just remove this one
            selectedForExport.remove(id)
        } else {
            // Checking: clear previous selection, select only this one
            selectedForExport.removeAll()
            selectedForExport.insert(id)
        }
        lastToggledContactID = id
    }

    var allTags: [String] {
        if let cache = allTagsCache, cache.version == contactsVersion { return cache.tags }
        let tags = Array(Set(allContacts.flatMap(\.tags))).sorted()
        allTagsCache = (contactsVersion, tags)
        return tags
    }

    func contactsWithTag(_ tag: String) -> [Contact] {
        allContacts.filter { $0.tags.contains(tag) }
    }

    // MARK: - Init

    init() {
        // Migrate data from old EmailContactExtractor directory to RobinMail
        // before any stores read their files.
        StorageMigrator.migrateIfNeeded()

        let store = BlacklistStore()
        self.blacklist = store.load()
        self.blacklistStore = store
        self.companyMappingStore = CompanyMappingStore()
        self.tagStore = TagStore()
        self.domainAliasStore = DomainAliasStore()
        let monitorStore = FolderMonitorStore()
        self.folderMonitorStore = monitorStore
        self.folderMonitor = FolderMonitor(store: monitorStore)
        self.dismissedDuplicatesStore = DismissedDuplicatesStore()
        self.contactStore = ContactStore()
        self.runLogStore = RunLogStore()
        self.batchProcessor = BatchProcessor(
            parser: EMLParser(),
            extractor: RuleBasedExtractor()
        )
        self.recentFolders = Self.loadRecentFolders()
        self.dismissedPairs = dismissedDuplicatesStore.load()
        // Clean up stale UserDefaults key from previous versions
        UserDefaults.standard.removeObject(forKey: "deletedEmails")
    }

    // MARK: - Persistence API

    /// Load persisted data and start folder monitoring. Call once from the view layer.
    func configurePersistence() {
        guard !persistenceConfigured else { return }
        persistenceConfigured = true

        loadPersistedData()
        // Start folder monitoring if enabled
        folderMonitor.configure(appState: self)
        if folderMonitorStore.config.isEnabled {
            folderMonitor.startMonitoring()
        }
    }

    /// Load contacts, deleted emails, and run logs from disk.
    private func loadPersistedData() {
        var savedContacts = contactStore.loadContacts()
        if !savedContacts.isEmpty {
            // Older versions duplicated evidence on every re-import; clean it up once on load
            for i in savedContacts.indices {
                var seen = Set<FieldEvidence>()
                savedContacts[i].evidence = savedContacts[i].evidence.filter { seen.insert($0).inserted }
            }
            allContacts = savedContacts
            rebuildDomainRecords()
        }

        let savedDeletedEmails = contactStore.loadDeletedEmails()
        if !savedDeletedEmails.isEmpty {
            deletedEmails = savedDeletedEmails
        }

        hiddenContactStash = contactStore.loadHiddenContacts()

        let savedRunLogs = runLogStore.load()
        if !savedRunLogs.isEmpty {
            runLogs = savedRunLogs
        }
    }

    /// Schedule a debounced save (1.5 seconds after last change).
    private func scheduleDebouncedSave() {
        saveWorkItem?.cancel()
        saveWorkItem = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.saveAllDataNow()
        }
    }

    /// Save everything to disk immediately. Called on app quit and debounce fire.
    func saveAllDataNow() {
        guard persistenceConfigured else { return }

        saveWorkItem?.cancel()
        contactStore.saveContacts(allContacts)
        contactStore.saveDeletedEmails(deletedEmails)
        contactStore.saveHiddenContacts(hiddenContactStash)
        runLogStore.save(runLogs)
        folderMonitorStore.save()
    }

    // MARK: - Processing

    /// Starts an import from a folder. Returns false, without doing anything,
    /// when another import is still running.
    @discardableResult
    func startProcessing(folder: URL) async -> Bool {
        guard beginImport() else { return false }
        selectedFolder = folder
        addRecentFolder(folder)
        await runImport(.folder(folder), emptyMessage: "No contacts found in the selected folder.")
        return true
    }

    /// Process a mix of dropped files and folders. Returns false, without doing
    /// anything, when another import is still running.
    @discardableResult
    func startProcessing(urls: [URL]) async -> Bool {
        guard beginImport() else { return false }

        // Separate into individual files and folders
        var individualFiles: [URL] = []
        var folders: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    folders.append(url)
                } else {
                    individualFiles.append(url)
                }
            }
        }

        // Expand folders into their files and combine with individual files
        var allFiles = individualFiles
        for folder in folders {
            allFiles.append(contentsOf: FileDiscovery.findEmailFiles(in: folder))
            addRecentFolder(folder)
        }

        // Deduplicate by resolving to standardized paths, keeping a stable order
        var seenPaths = Set<URL>()
        let unique = allFiles.map(\.standardizedFileURL).filter { seenPaths.insert($0).inserted }

        guard !unique.isEmpty else {
            lastError = "No email files found in the dropped items."
            isProcessing = false
            return true
        }

        selectedFolder = folders.first ?? individualFiles.first?.deletingLastPathComponent()
        await runImport(
            .files(unique),
            emptyMessage: "No contacts found in the dropped files.",
            onlyWhenListEmpty: true
        )
        return true
    }

    private enum ImportSource {
        case folder(URL)
        case files([URL])
    }

    /// Marks an import as started. Refuses, with a message, while another import
    /// is running: two imports at once would mix their progress and results.
    private func beginImport() -> Bool {
        guard !isProcessing else {
            lastError = "An import is already running. Please wait for it to finish, then try again."
            return false
        }
        isProcessing = true
        isFinalising = false
        processedFiles = 0
        totalFiles = 0
        currentFileName = ""
        lastError = nil
        processingErrors = []
        skippedDuplicates = 0
        return true
    }

    /// Runs the batch processor, then prepares and merges the results into the contact list.
    private func runImport(
        _ source: ImportSource,
        emptyMessage: String,
        onlyWhenListEmpty: Bool = false
    ) async {
        let onProgress: @Sendable (Int, Int, String) -> Void = { [weak self] processed, total, fileName in
            Task { @MainActor in
                // Late updates from parallel workers must not overwrite the finalising text
                guard let self, !self.isFinalising else { return }
                self.processedFiles = processed
                self.totalFiles = total
                self.currentFileName = fileName
            }
        }

        do {
            let result: BatchProcessor.ProcessingResult
            switch source {
            case .folder(let folder):
                result = try await batchProcessor.process(folder: folder, blacklist: blacklist, onProgress: onProgress)
            case .files(let files):
                result = try await batchProcessor.process(files: files, blacklist: blacklist, onProgress: onProgress)
            }

            isFinalising = true

            // — Phase 1: Filter deleted contacts —
            var contacts = result.contacts
            let total = contacts.count
            currentFileName = "Preparing contacts\u{2026} 0/\(total)"
            await Task.yield()

            contacts = filterDeleted(contacts)

            // — Phase 2: Apply domain aliases —
            applyDomainAliases(to: &contacts)
            // Aliases can turn an address into one that was deleted
            contacts = filterDeleted(contacts)

            // — Phase 3: Capitalise names & apply company mappings (with countdown) —
            let companyMappings = companyMappingStore.mappings
            for i in contacts.indices {
                contacts[i].firstName = contacts[i].firstName.capitalizedName
                contacts[i].lastName = contacts[i].lastName.capitalizedName
                if let mapping = companyMappings[contacts[i].domain.lowercased()] {
                    contacts[i].company = mapping.company
                    contacts[i].confidenceCompany = .high
                    if let tag = mapping.tag, !tag.isEmpty, !contacts[i].tags.contains(tag) {
                        contacts[i].tags.append(tag)
                    }
                }

                if (i + 1) % 200 == 0 || i == contacts.count - 1 {
                    currentFileName = "Preparing contacts\u{2026} \(i + 1)/\(contacts.count)"
                    await Task.yield()
                }
            }

            // — Phase 4: Merge into main contact list —
            if allContacts.isEmpty {
                currentFileName = "Loading \(contacts.count) contacts\u{2026}"
                await Task.yield()
                allContacts = contacts
            } else {
                await mergeNewContacts(contacts)
            }

            // — Phase 5: Automatic deduplication by email —
            // Merges any same-email contacts created by domain alias conversion
            await deduplicateByEmail()

            if keepDeletedContactsDeleted && !deletedEmails.isEmpty {
                allContacts.removeAll { deletedEmails.contains($0.email.lowercased()) }
            }

            // — Phase 6: Build domain records —
            currentFileName = "Building domain records\u{2026} \(allContacts.count) contacts"
            await Task.yield()
            rebuildDomainRecords()
            runLogs.append(result.runLog)
            processingErrors = result.errors

            if result.contacts.isEmpty && result.errors.isEmpty && (!onlyWhenListEmpty || allContacts.isEmpty) {
                lastError = emptyMessage
            }
        } catch {
            lastError = error.localizedDescription
        }

        isFinalising = false
        isProcessing = false
        saveAllDataNow()

        // Auto-run potential duplicate detection in the background so the UI is not blocked
        if hasResults { detectDuplicates() }
    }

    // MARK: - Export

    func exportToCSV(destination: URL, preset: CSVExporter.Preset) throws {
        try CSVExporter.export(contacts: contactsToExport, preset: preset, to: destination)
    }

    func exportToVCard(destination: URL) throws {
        try VCardExporter.export(contacts: contactsToExport, to: destination)
    }

    func copyContactsAsTable() {
        let table = CSVExporter.copyAsTable(contacts: contactsToExport)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(table, forType: .string)
    }

    // MARK: - Contact Editing

    func updateContact(_ contact: Contact) {
        guard let index = allContacts.firstIndex(where: { $0.id == contact.id }) else { return }
        allContacts[index] = contact
        contactEditVersion += 1
        scheduleDebouncedSave()
    }

    // MARK: - Tag Management

    func toggleTag(contactID: UUID, tag: String) {
        guard let index = allContacts.firstIndex(where: { $0.id == contactID }) else { return }
        if allContacts[index].tags.contains(tag) {
            allContacts[index].tags.removeAll { $0 == tag }
        } else {
            allContacts[index].tags.append(tag)
        }
        scheduleDebouncedSave()
    }

    func bulkSetTag(ids: Set<UUID>, tag: String) {
        for i in allContacts.indices where ids.contains(allContacts[i].id) {
            if !allContacts[i].tags.contains(tag) {
                allContacts[i].tags.append(tag)
            }
        }
        scheduleDebouncedSave()
    }

    func bulkRemoveTag(ids: Set<UUID>, tag: String) {
        for i in allContacts.indices where ids.contains(allContacts[i].id) {
            allContacts[i].tags.removeAll { $0 == tag }
        }
        scheduleDebouncedSave()
    }

    func addAvailableTag(_ name: String) {
        _ = tagStore.addTag(name)
        objectWillChange.send()
    }

    func removeAvailableTag(_ name: String) {
        _ = tagStore.removeTag(name)
        // Also remove this tag from all contacts
        for i in allContacts.indices {
            allContacts[i].tags.removeAll { $0 == name }
        }
        scheduleDebouncedSave()
    }

    func renameAvailableTag(from oldName: String, to newName: String) {
        var tags = tagStore.load()
        guard let idx = tags.firstIndex(of: oldName) else { return }
        tags[idx] = newName
        tagStore.save(tags)
        // Rename in all contacts
        for i in allContacts.indices {
            if let tagIdx = allContacts[i].tags.firstIndex(of: oldName) {
                allContacts[i].tags[tagIdx] = newName
            }
        }
        scheduleDebouncedSave()
    }

    func deleteContact(_ contact: Contact) {
        deletedEmails.insert(contact.email.lowercased())
        selectedForExport.remove(contact.id)
        allContacts.removeAll { $0.id == contact.id }
        if selectedContactID == contact.id {
            selectedContactID = nil
        }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    func deleteContacts(ids: Set<UUID>) {
        for contact in allContacts where ids.contains(contact.id) {
            deletedEmails.insert(contact.email.lowercased())
        }
        selectedForExport.subtract(ids)
        allContacts.removeAll { ids.contains($0.id) }
        if let selected = selectedContactID, ids.contains(selected) {
            selectedContactID = nil
        }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    // MARK: - Company Mapping

    func setCompanyMapping(_ company: String, forDomain domain: String, tag: String? = nil) {
        companyMappingStore.setCompany(company, forDomain: domain, tag: tag)
        // Defer the contact update to ensure SwiftUI picks up the change,
        // especially when called from the Settings window (separate scene).
        Task { @MainActor [weak self] in
            self?.applyCompanyMapping(company, forDomain: domain, tag: tag)
        }
    }

    func setCompanyMappingTag(_ tag: String?, forDomain domain: String) {
        companyMappingStore.setTag(tag, forDomain: domain)
        // Apply or remove the tag on existing contacts
        Task { @MainActor [weak self] in
            guard let self else { return }
            let lowerDomain = domain.lowercased()
            var updated = self.allContacts
            for i in updated.indices where updated[i].domain.lowercased() == lowerDomain {
                if let tag, !tag.isEmpty {
                    if !updated[i].tags.contains(tag) {
                        updated[i].tags.append(tag)
                    }
                }
            }
            self.objectWillChange.send()
            self.allContacts = updated
            self.scheduleDebouncedSave()
        }
    }

    func removeCompanyMapping(forDomain domain: String) {
        companyMappingStore.removeMapping(forDomain: domain)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let lowerDomain = domain.lowercased()
            // Re-infer company from domain for affected contacts
            var updated = self.allContacts
            for i in updated.indices where updated[i].domain.lowercased() == lowerDomain {
                let inferred = DomainCompanyInferrer.inferCompany(from: updated[i].domain)
                updated[i].company = inferred
                updated[i].confidenceCompany = inferred.isEmpty ? .none : .low
            }
            self.objectWillChange.send()
            self.allContacts = updated
            self.rebuildDomainRecords()
            self.scheduleDebouncedSave()
        }
    }

    private func applyCompanyMapping(_ company: String, forDomain domain: String, tag: String? = nil) {
        let lowerDomain = domain.lowercased()
        var updated = allContacts
        for i in updated.indices where updated[i].domain.lowercased() == lowerDomain {
            updated[i].company = company
            updated[i].confidenceCompany = .high
            if let tag, !tag.isEmpty, !updated[i].tags.contains(tag) {
                updated[i].tags.append(tag)
            }
        }
        objectWillChange.send()
        allContacts = updated
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    /// Re-apply all stored company mappings to existing contacts.
    /// Skips user-edited contacts to respect manual overrides.
    /// Call after duplicate merges, before showing Data Conflicts,
    /// or any time Settings mappings should be reflected in the contact list.
    func reapplyAllCompanyMappings() {
        guard !companyMappingStore.mappings.isEmpty else { return }
        var changed = false
        for i in allContacts.indices {
            guard !allContacts[i].userEdited else { continue }
            if let mapping = companyMappingStore.mapping(forDomain: allContacts[i].domain) {
                if allContacts[i].company != mapping.company {
                    allContacts[i].company = mapping.company
                    allContacts[i].confidenceCompany = .high
                    changed = true
                }
                // Clean up company evidence: when a mapping exists, it is authoritative.
                // Remove any evidence that disagrees so it doesn't trigger false conflicts.
                let mappedCompany = mapping.company
                let before = allContacts[i].evidence.count
                allContacts[i].evidence.removeAll { ev in
                    ev.fieldName == "company" && ev.value != mappedCompany
                }
                if allContacts[i].evidence.count != before { changed = true }

                if let tag = mapping.tag, !tag.isEmpty, !allContacts[i].tags.contains(tag) {
                    allContacts[i].tags.append(tag)
                    changed = true
                }
            }
        }
        if changed {
            objectWillChange.send()
            rebuildDomainRecords()
            scheduleDebouncedSave()
        }
    }

    // MARK: - Hidden Items (Blacklist)

    func saveHiddenItems() { blacklistStore.save(blacklist) }

    func bulkHideEmails(ids: Set<UUID>) {
        let contacts = allContacts.filter { ids.contains($0.id) }
        for contact in contacts {
            blacklist.addEmail(contact.email)
            hiddenContactStash[contact.email.lowercased()] = contact
        }
        saveHiddenItems()
        selectedForExport.subtract(ids)
        allContacts.removeAll { ids.contains($0.id) }
        if let selected = selectedContactID, ids.contains(selected) {
            selectedContactID = nil
        }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    func hideEmail(_ email: String) {
        if let contact = allContacts.first(where: { $0.email.lowercased() == email.lowercased() }) {
            hiddenContactStash[email.lowercased()] = contact
        }
        blacklist.addEmail(email)
        saveHiddenItems()
        if let sid = selectedContactID,
           allContacts.first(where: { $0.id == sid })?.email.lowercased() == email.lowercased() {
            selectedContactID = nil
        }
        allContacts.removeAll { $0.email.lowercased() == email.lowercased() }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    func hideDomain(_ domain: String) {
        let matching = allContacts.filter { $0.domain.lowercased() == domain.lowercased() }
        for contact in matching {
            hiddenContactStash[contact.email.lowercased()] = contact
        }
        blacklist.addDomain(domain)
        saveHiddenItems()
        if let sid = selectedContactID,
           allContacts.first(where: { $0.id == sid })?.domain.lowercased() == domain.lowercased() {
            selectedContactID = nil
        }
        allContacts.removeAll { $0.domain.lowercased() == domain.lowercased() }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    /// Remove contacts matching a newly added wildcard pattern from the current list.
    func applyPatternFilter(_ pattern: String) {
        let regexPattern = Self.regex(forPattern: pattern)
        let matching = allContacts.filter { $0.email.lowercased().matchesRegex(regexPattern) }
        guard !matching.isEmpty else { return }
        for contact in matching {
            hiddenContactStash[contact.email.lowercased()] = contact
        }
        let ids = Set(matching.map(\.id))
        selectedForExport.subtract(ids)
        if let selected = selectedContactID, ids.contains(selected) {
            selectedContactID = nil
        }
        allContacts.removeAll { ids.contains($0.id) }
        rebuildDomainRecords()
        scheduleDebouncedSave()
    }

    private static func regex(forPattern pattern: String) -> String {
        "^" + NSRegularExpression.escapedPattern(for: pattern.lowercased())
            .replacingOccurrences(of: "\\*", with: ".*") + "$"
    }

    func unhideEmail(_ email: String) {
        blacklist.removeEmail(email)
        saveHiddenItems()
        let key = email.lowercased()
        restoreHiddenContacts { $0 == key }
    }

    func unhideDomain(_ domain: String) {
        blacklist.removeDomain(domain)
        saveHiddenItems()
        let lowerDomain = domain.lowercased()
        restoreHiddenContacts { $0.split(separator: "@").last.map(String.init) == lowerDomain }
    }

    func unhidePattern(at index: Int) {
        guard blacklist.excludedPatterns.indices.contains(index) else { return }
        let regexPattern = Self.regex(forPattern: blacklist.excludedPatterns[index])
        blacklist.removePattern(at: index)
        saveHiddenItems()
        restoreHiddenContacts { $0.matchesRegex(regexPattern) }
    }

    /// Brings back hidden contacts whose email matches, unless something else
    /// (another hidden email, domain or pattern) still hides them.
    /// Contacts hidden before the stash was saved to disk are not in it: those are
    /// found again by re-reading the last imported folder, if it is still there.
    private func restoreHiddenContacts(matching matches: @escaping (String) -> Bool) {
        let candidates = hiddenContactStash.filter { matches($0.key) }
        guard !candidates.isEmpty else {
            reprocessAfterUnhide(matching: matches)
            return
        }

        var indexByEmail: [String: Int] = [:]
        for (idx, contact) in allContacts.enumerated() {
            indexByEmail[contact.email.lowercased()] = idx
        }

        var restored = allContacts
        var changed = false
        for (key, contact) in candidates {
            guard !blacklist.isExcluded(email: contact.email, domain: contact.domain) else { continue }
            hiddenContactStash.removeValue(forKey: key)
            if let idx = indexByEmail[key] {
                // Imported again while hidden: combine instead of adding a second copy
                restored[idx].merge(with: contact)
            } else {
                indexByEmail[key] = restored.count
                restored.append(contact)
            }
            changed = true
        }

        if changed {
            restored.sort { $0.lastSeenDate > $1.lastSeenDate }
            allContacts = restored
            rebuildDomainRecords()
        }
        scheduleDebouncedSave()
    }

    /// Fallback for contacts hidden before the stash was persisted: quietly re-read the
    /// last imported folder and add back only the contacts that were just unhidden.
    private func reprocessAfterUnhide(matching matches: @escaping (String) -> Bool) {
        guard let folder = selectedFolder, !isProcessing else { return }
        guard FileManager.default.isReadableFile(atPath: folder.path) else { return }
        let blacklist = self.blacklist
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await batchProcessor.process(
                    folder: folder,
                    blacklist: blacklist
                ) { _, _, _ in }

                var contacts = result.contacts.filter { matches($0.email.lowercased()) }
                self.applyDomainAliases(to: &contacts)
                contacts = self.filterDeleted(contacts)
                guard !contacts.isEmpty else { return }

                for i in contacts.indices {
                    contacts[i].firstName = contacts[i].firstName.capitalizedName
                    contacts[i].lastName = contacts[i].lastName.capitalizedName
                    if let mapping = self.companyMappingStore.mapping(forDomain: contacts[i].domain) {
                        contacts[i].company = mapping.company
                        contacts[i].confidenceCompany = .high
                        if let tag = mapping.tag, !tag.isEmpty, !contacts[i].tags.contains(tag) {
                            contacts[i].tags.append(tag)
                        }
                    }
                }

                await self.mergeNewContacts(contacts)
                self.rebuildDomainRecords()
                self.scheduleDebouncedSave()
            } catch {
                // Silent — don't overwrite UI state for a background refresh
            }
        }
    }

    func importHiddenItems(from url: URL) throws {
        let data = try Data(contentsOf: url)
        let imported = try Blacklist.importFromJSON(data)
        blacklist.excludedDomains.formUnion(imported.excludedDomains)
        blacklist.excludedEmails.formUnion(imported.excludedEmails)
        blacklist.excludedPatterns.append(contentsOf: imported.excludedPatterns)
        saveHiddenItems()
    }

    func exportHiddenItems(to url: URL) throws {
        let data = try blacklist.exportAsJSON()
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Merge Helpers

    private func mergeNewContacts(_ newContacts: [Contact]) async {
        // Build an index for O(1) lookup instead of O(n) firstIndex(where:)
        var indexByEmail: [String: Int] = [:]
        for (idx, contact) in allContacts.enumerated() {
            indexByEmail[contact.email.lowercased()] = idx
        }

        var skipped = 0
        let total = newContacts.count
        for (i, contact) in newContacts.enumerated() {
            if i % 200 == 0 {
                currentFileName = "Merging contacts\u{2026} \(i)/\(total)"
                await Task.yield()
            }

            let key = contact.email.lowercased()
            if let idx = indexByEmail[key] {
                allContacts[idx].merge(with: contact)
                skipped += 1
            } else {
                let newIdx = allContacts.count
                allContacts.append(contact)
                indexByEmail[key] = newIdx
            }
        }
        skippedDuplicates = skipped
        currentFileName = "Sorting \(allContacts.count) contacts\u{2026}"
        await Task.yield()
        allContacts.sort { $0.lastSeenDate > $1.lastSeenDate }
    }

    private func rebuildDomainRecords() {
        let grouped = Dictionary(grouping: allContacts, by: \.domain)
        allDomains = grouped.map { domain, contacts in
            DomainRecord(
                id: UUID(),
                domain: domain,
                preferredCompany: contacts.first(where: { !$0.company.isEmpty })?.company ?? "",
                contactCount: contacts.count,
                lastSeenDate: contacts.map(\.lastSeenDate).max() ?? Date()
            )
        }.sorted { $0.contactCount > $1.contactCount }
    }

    // MARK: - Recent Folders

    private func addRecentFolder(_ folder: URL) {
        // Store a security-scoped bookmark so re-opening works in the sandbox
        guard let bookmark = try? folder.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else { return }

        var bookmarks = Self.loadRecentBookmarks()
        bookmarks.removeAll { $0.path == folder.path }
        bookmarks.insert(RecentFolder(path: folder.path, bookmark: bookmark), at: 0)
        if bookmarks.count > 5 { bookmarks = Array(bookmarks.prefix(5)) }
        Self.saveRecentBookmarks(bookmarks)

        recentFolders.removeAll { $0.path == folder.path }
        recentFolders.insert(folder, at: 0)
        if recentFolders.count > 5 { recentFolders = Array(recentFolders.prefix(5)) }
    }

    /// Resolve a recent folder's security-scoped bookmark and return an accessible URL.
    func resolveRecentFolder(_ folder: URL) -> URL? {
        let bookmarks = Self.loadRecentBookmarks()
        guard let entry = bookmarks.first(where: { $0.path == folder.path }) else { return nil }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: entry.bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        guard url.startAccessingSecurityScopedResource() else { return nil }
        return url
    }

    private struct RecentFolder: Codable {
        let path: String
        let bookmark: Data
    }

    private static func loadRecentFolders() -> [URL] {
        return loadRecentBookmarks().compactMap { entry in
            URL(fileURLWithPath: entry.path)
        }
    }

    private static func loadRecentBookmarks() -> [RecentFolder] {
        guard let data = UserDefaults.standard.data(forKey: "recentFolderBookmarks"),
              let bookmarks = try? JSONDecoder().decode([RecentFolder].self, from: data) else { return [] }
        return bookmarks
    }

    private static func saveRecentBookmarks(_ bookmarks: [RecentFolder]) {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: "recentFolderBookmarks")
        }
    }

    // MARK: - Domain Aliases

    /// Apply domain aliases to an array of contacts (used during import).
    private func applyDomainAliases(to contacts: inout [Contact]) {
        guard !domainAliasStore.aliases.isEmpty else { return }
        for i in contacts.indices {
            let resolved = domainAliasStore.resolvedEmail(for: contacts[i].email)
            if resolved != contacts[i].email {
                contacts[i].email = resolved
                contacts[i].domain = domainAliasStore.resolvedDomain(for: contacts[i].domain)
            }
        }
    }

    /// Add a domain alias and convert existing contacts with the old domain.
    func addDomainAlias(from oldDomain: String, to newDomain: String) {
        domainAliasStore.addAlias(from: oldDomain, to: newDomain)
        // Convert existing contacts with the old domain
        let old = oldDomain.lowercased()
        let new = newDomain.lowercased()
        Task { @MainActor [weak self] in
            guard let self else { return }
            var updated = false
            for i in self.allContacts.indices {
                if self.allContacts[i].domain.lowercased() == old {
                    let email = self.allContacts[i].email
                    if let atIndex = email.firstIndex(of: "@") {
                        let localPart = String(email[email.startIndex..<atIndex])
                        self.allContacts[i].email = "\(localPart)@\(new)"
                        self.allContacts[i].domain = new
                        updated = true
                    }
                }
            }
            if updated {
                await self.deduplicateByEmail()
                self.objectWillChange.send()
                self.rebuildDomainRecords()
                self.scheduleDebouncedSave()
            }
        }
    }

    /// Remove a domain alias. Does not revert already-converted contacts.
    func removeDomainAlias(oldDomain: String) {
        domainAliasStore.removeAlias(oldDomain: oldDomain)
        objectWillChange.send()
    }

    // MARK: - Automatic Email Deduplication

    /// Merge contacts that share the same email address.
    /// This handles collisions created by domain alias conversion, where two
    /// previously-different emails (e.g. john@old.com, john@new.com) resolve
    /// to the same address after alias application.
    private func deduplicateByEmail() async {
        let grouped = Dictionary(grouping: allContacts, by: { $0.email.lowercased() })
        var deduplicated: [Contact] = []
        deduplicated.reserveCapacity(grouped.count)

        let total = grouped.count
        var processed = 0

        for (_, group) in grouped {
            if processed % 200 == 0 {
                currentFileName = "Auto-deduplicating\u{2026} \(processed)/\(total)"
                await Task.yield()
            }

            var primary = group[0]
            for secondary in group.dropFirst() {
                primary.merge(with: secondary)
            }
            deduplicated.append(primary)
            processed += 1
        }

        if deduplicated.count != allContacts.count {
            currentFileName = "Sorting \(deduplicated.count) contacts\u{2026}"
            await Task.yield()
            allContacts = deduplicated.sorted { $0.lastSeenDate > $1.lastSeenDate }
        }
    }

    // MARK: - Evidence Cleanup

    /// Clean up evidence on ALL contacts, removing records that conflict with
    /// the contact's current name/company values. The extraction pipeline may
    /// produce multiple evidence records per field (from different source files,
    /// headers vs. signatures, etc.) — once the system has resolved the best
    /// value, stale evidence causes false "data conflict" flags.
    ///
    /// Call after bulk operations (potential duplicate merging, imports) or before
    /// presenting the Data Conflicts view.
    func cleanUpAllEvidence() {
        var changed = false
        for i in allContacts.indices {
            let fullName = allContacts[i].fullName
            let company = allContacts[i].company
            let before = allContacts[i].evidence.count
            allContacts[i].evidence.removeAll { ev in
                switch ev.fieldName {
                case "name":
                    return ev.value != fullName
                case "company":
                    return ev.value != company
                default:
                    return false
                }
            }
            if allContacts[i].evidence.count != before { changed = true }
        }
        if changed {
            objectWillChange.send()
            scheduleDebouncedSave()
        }
    }

    // MARK: - Duplicate Detection

    /// Run potential duplicate detection on current contacts. Called after import or on-demand.
    /// Guarded against concurrent calls — a second call while already running is ignored
    /// unless `force` is `true` (used by explicit re-scan / reset dismissed buttons).
    func detectDuplicates(force: Bool = false) {
        guard force || !isDetectingDuplicates else { return }

        isDetectingDuplicates = true
        currentFileName = "Scanning for potential duplicates\u{2026}"
        dismissedPairs = dismissedDuplicatesStore.load()

        // Capture values for background work
        let snapshot = allContacts
        let dismissed = dismissedPairs

        Task.detached(priority: .userInitiated) { [weak self] in
            let groups = DuplicateDetector.detect(
                contacts: snapshot,
                dismissedPairs: dismissed,
                progress: { [weak self] message in
                    Task { @MainActor in
                        self?.currentFileName = message
                    }
                }
            )
            await MainActor.run { [weak self] in
                self?.duplicateGroups = groups
                self?.isDetectingDuplicates = false
                self?.hasScannedDuplicates = true
                self?.currentFileName = ""
            }
        }
    }

    /// Merge a potential duplicate group: merge all contacts into the primary contact,
    /// remove the others from allContacts, and remove the group from duplicateGroups.
    /// - Parameters:
    ///   - group: The potential duplicate group to merge.
    ///   - primaryID: The ID of the contact the user chose to keep. If nil, auto-selects the best match.
    func mergeDuplicateGroup(_ group: DuplicateGroup, primaryID: UUID? = nil) {
        // The group holds copies taken when the scan ran. Use the current versions
        // so edits, tags and notes made since the scan are not overwritten.
        let currentByID = Dictionary(allContacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let groupContacts = group.contacts.compactMap { currentByID[$0.id] }
        guard groupContacts.count >= 2 else {
            duplicateGroups.removeAll { $0.id == group.id }
            return
        }

        // Use the user's chosen primary, or fall back to auto-selection
        let chosenPrimary: Contact
        let others: [Contact]
        if let chosenID = primaryID, let chosen = groupContacts.first(where: { $0.id == chosenID }) {
            chosenPrimary = chosen
            others = groupContacts.filter { $0.id != chosenID }
        } else {
            // Auto-select: contact with the most data (highest combined confidence,
            // then most source files, then most evidence records)
            let sorted = groupContacts.sorted { a, b in
                let aScore = a.confidenceName.numericValue + a.confidenceCompany.numericValue
                let bScore = b.confidenceName.numericValue + b.confidenceCompany.numericValue
                if aScore != bScore { return aScore > bScore }
                if a.sourceFiles.count != b.sourceFiles.count { return a.sourceFiles.count > b.sourceFiles.count }
                return a.evidence.count > b.evidence.count
            }
            chosenPrimary = sorted[0]
            others = Array(sorted.dropFirst())
        }

        var primary = chosenPrimary

        // Merge each secondary into primary
        for other in others {
            primary.merge(with: other)
        }

        // Append secondary emails to notes so they aren't lost
        let secondaryEmails = others.map(\.email)
        if !secondaryEmails.isEmpty {
            let emailNote = "Also: " + secondaryEmails.joined(separator: ", ")
            if primary.notes.isEmpty {
                primary.notes = emailNote
            } else {
                primary.notes += "\n" + emailNote
            }
        }

        // Clean up evidence to prevent false conflicts from merged data.
        // After merging, the primary contact has definitive name/company values.
        // Remove evidence records that disagree — they came from the secondary
        // contacts and would otherwise trigger false "data conflict" flags.
        primary.evidence = primary.evidence.filter { ev in
            switch ev.fieldName {
            case "name":
                return ev.value == primary.fullName
            case "company":
                return ev.value == primary.company
            default:
                return true
            }
        }

        // Update allContacts: replace primary, remove others
        let otherIDs = Set(others.map(\.id))
        if let idx = allContacts.firstIndex(where: { $0.id == primary.id }) {
            allContacts[idx] = primary
        }
        allContacts.removeAll { otherIDs.contains($0.id) }
        selectedForExport.subtract(otherIDs)
        if let sel = selectedContactID, otherIDs.contains(sel) {
            selectedContactID = primary.id
        }

        rebuildDomainRecords()

        // Remove this group from duplicateGroups
        duplicateGroups.removeAll { $0.id == group.id }

        // Clean up any remaining groups that referenced the merged-away contacts
        duplicateGroups = duplicateGroups.filter { g in
            !g.contacts.contains(where: { otherIDs.contains($0.id) })
        }

        // Re-apply company mappings so the merge result uses Settings values
        reapplyAllCompanyMappings()
        scheduleDebouncedSave()
    }

    /// Dismiss a potential duplicate group as "not a match". Persist the email pairs.
    func dismissDuplicateGroup(_ group: DuplicateGroup) {
        let pairs = group.emailPairs
        dismissedPairs.formUnion(pairs)
        dismissedDuplicatesStore.save(dismissedPairs)
        duplicateGroups.removeAll { $0.id == group.id }
    }

    /// Clear all dismissed pairs (allows re-scanning previously dismissed pairs).
    func resetDismissedDuplicates() {
        dismissedPairs.removeAll()
        dismissedDuplicatesStore.save(dismissedPairs)
    }

    // MARK: - Reset

    func reset() {
        allContacts = []
        allDomains = []
        runLogs = []
        selectedFolder = nil
        selectedDomain = Self.allDomainsSentinel
        selectedContactID = nil
        processedFiles = 0
        totalFiles = 0
        currentFileName = ""
        lastError = nil
        processingErrors = []
        contactFilter = .all
        searchText = ""
        selectedForExport = []
        skippedDuplicates = 0
        deletedEmails = []
        duplicateGroups = []
        isDetectingDuplicates = false
        hasScannedDuplicates = false
        // Persist the cleared state
        saveAllDataNow()
    }
}
