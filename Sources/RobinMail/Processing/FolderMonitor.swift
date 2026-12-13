import AppKit
import Combine
import Foundation

/// Monitors a user-selected folder for new email files and triggers automatic import.
/// Reacts within seconds to file changes through FSEvents, and also scans on a
/// configurable timer as a safety net (FSEvents can miss changes on network volumes).
/// Uses a timestamp-based approach: only files modified after monitoring was enabled are considered.
@MainActor
final class FolderMonitor: ObservableObject {
    @Published var isMonitoring = false
    @Published var isScanning = false
    @Published var monitoredFolderPath: String?
    @Published var lastScanDate: Date?
    @Published var lastScanNewFiles = 0
    @Published var lastScanError: String?

    let store: FolderMonitorStore
    private weak var appState: AppState?
    private var timerCancellable: AnyCancellable?
    private var changeWatcher: FolderChangeWatcher?
    /// True while a scan is running, so overlapping triggers don't start a second one.
    private var scanInFlight = false
    /// A change arrived during a scan or import; scan again once it finishes.
    private var rescanPending = false
    private var monitoredFolderURL: URL?
    private var isAccessingSecurityScope = false

    init(store: FolderMonitorStore) {
        self.store = store

        // Resolve the folder path from stored bookmark for display
        if let bookmarkData = store.config.bookmarkData {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                monitoredFolderPath = url.path
            }
        }
    }

    /// Set the AppState reference for triggering imports. Must be called after init.
    func configure(appState: AppState) {
        self.appState = appState
    }

    // MARK: - Monitoring Lifecycle

    /// Resolve the security-scoped bookmark and start polling.
    func startMonitoring() {
        guard let bookmarkData = store.config.bookmarkData else {
            lastScanError = "No folder selected"
            return
        }

        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            lastScanError = "Cannot resolve folder bookmark"
            store.setEnabled(false)
            return
        }

        // Re-create bookmark if stale
        if isStale {
            if let newData = try? url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                store.updateBookmark(newData)
            }
        }

        guard url.startAccessingSecurityScopedResource() else {
            lastScanError = "Cannot access folder (permission denied)"
            store.setEnabled(false)
            return
        }

        isAccessingSecurityScope = true
        monitoredFolderURL = url
        monitoredFolderPath = url.path
        lastScanError = nil

        // Record the monitoring start date if not already set.
        // Files modified before this date are ignored entirely — no baseline scan needed.
        if store.config.monitoringStartDate == nil {
            store.setMonitoringStartDate(Date())
        }

        // React to file changes straight away
        changeWatcher = FolderChangeWatcher(url: url) { [weak self] in
            Task { @MainActor [weak self] in
                await self?.performScheduledScan()
            }
        }

        // Safety-net timer at the configured interval
        let interval = store.config.pollingInterval
        timerCancellable = Timer.publish(every: interval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { [weak self] in
                    await self?.performScheduledScan()
                }
            }

        isMonitoring = true
    }

    /// Stop the timer and release the security-scoped resource.
    func stopMonitoring() {
        timerCancellable?.cancel()
        timerCancellable = nil
        changeWatcher?.stop()
        changeWatcher = nil
        rescanPending = false

        if isAccessingSecurityScope {
            monitoredFolderURL?.stopAccessingSecurityScopedResource()
            isAccessingSecurityScope = false
        }

        isMonitoring = false
    }

    /// Restart monitoring with potentially new interval.
    func restartMonitoring() {
        stopMonitoring()
        if store.config.isEnabled {
            startMonitoring()
        }
    }

    // MARK: - Folder Selection

    /// Select a folder to monitor via NSOpenPanel. Returns the selected URL or nil.
    @discardableResult
    func selectFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select a folder to monitor for new email files"
        panel.prompt = "Monitor"

        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        // Create security-scoped bookmark for persistent access
        guard let bookmarkData = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            lastScanError = "Could not create bookmark for selected folder"
            return nil
        }

        store.updateBookmark(bookmarkData)
        store.clearProcessedFiles()
        store.setMonitoringStartDate(nil)
        monitoredFolderPath = url.path
        lastScanError = nil

        return url
    }

    /// Remove the monitored folder and reset all state.
    func clearFolder() {
        stopMonitoring()
        store.updateBookmark(nil)
        store.clearProcessedFiles()
        store.setMonitoringStartDate(nil)
        store.setEnabled(false)
        monitoredFolderURL = nil
        monitoredFolderPath = nil
        lastScanDate = nil
        lastScanNewFiles = 0
        lastScanError = nil
    }

    // MARK: - Scanning

    /// Scan for new files and import them. Can be called manually via "Scan Now" button.
    /// Resolves the bookmark independently so it works even when monitoring isn't active.
    func scanNow() async {
        // Ensure we have folder access, even if monitoring isn't active
        let needsCleanup: Bool
        if monitoredFolderURL == nil {
            guard let bookmarkData = store.config.bookmarkData else {
                lastScanError = "No folder selected"
                return
            }
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                lastScanError = "Cannot resolve folder bookmark"
                return
            }
            guard url.startAccessingSecurityScopedResource() else {
                lastScanError = "Cannot access folder (permission denied)"
                return
            }
            monitoredFolderURL = url
            needsCleanup = true
        } else {
            needsCleanup = false
        }

        defer {
            if needsCleanup {
                monitoredFolderURL?.stopAccessingSecurityScopedResource()
                monitoredFolderURL = nil
            }
        }

        // Set the monitoring start date if not already set (first manual scan)
        if store.config.monitoringStartDate == nil {
            store.setMonitoringStartDate(Date())
            lastScanDate = Date()
            lastScanNewFiles = 0
            lastScanError = nil
            return
        }

        isScanning = true
        await performScheduledScan()
        isScanning = false
    }

    /// Scan unless a scan is already running; in that case scan again right after it.
    private func performScheduledScan() async {
        guard !scanInFlight else {
            rescanPending = true
            return
        }
        scanInFlight = true
        defer { scanInFlight = false }

        repeat {
            rescanPending = false
            await scanForNewFiles()
        } while rescanPending && monitoredFolderURL != nil
    }

    /// Find files modified within the lookback window and import new ones.
    private func scanForNewFiles() async {
        guard let appState = appState else { return }
        guard let folder = monitoredFolderURL else {
            lastScanError = "Monitored folder not accessible"
            return
        }
        guard let monitoringStart = store.config.monitoringStartDate else { return }

        // Another import is running: try again when this scan loop repeats or the next trigger fires
        guard !appState.isProcessing else {
            rescanPending = false
            return
        }

        // Verify folder still exists
        guard FileManager.default.fileExists(atPath: folder.path) else {
            lastScanError = "Monitored folder not found"
            stopMonitoring()
            store.setEnabled(false)
            return
        }

        // Use the configured lookback window, but never go earlier than the monitoring start date.
        let lookbackSeconds = store.config.lookbackWindow.rawValue
        let lookbackDate = Date().addingTimeInterval(-lookbackSeconds)
        let cutoffDate = max(lookbackDate, monitoringStart)

        // File discovery runs off the main thread to prevent UI freeze.
        let processedFiles = store.config.processedFiles
        let newFiles = await Task.detached {
            let recentFiles = FileDiscovery.findEmailFiles(in: folder, modifiedAfter: cutoffDate)
            return recentFiles.filter { url in
                let identifier = FolderMonitorStore.fileIdentifier(for: url)
                return !processedFiles.contains(identifier)
            }
        }.value

        lastScanDate = Date()

        if newFiles.isEmpty {
            lastScanNewFiles = 0
            lastScanError = nil
            return
        }

        lastScanNewFiles = newFiles.count

        // Trigger import through existing pipeline. An import the user started
        // while files were being listed takes priority; these files are picked up next time.
        // No await between this check and the start, so a manual import can't slip in between.
        guard !appState.isProcessing else { return }
        guard await appState.startProcessing(urls: newFiles) else { return }

        // Mark all files (including any that errored) as processed to prevent retry loops
        let identifiers = newFiles.map { FolderMonitorStore.fileIdentifier(for: $0) }
        store.markFilesProcessed(identifiers)

        lastScanError = nil
    }
}
