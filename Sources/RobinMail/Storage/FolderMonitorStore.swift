import Foundation

/// Configuration for the folder monitoring feature.
struct FolderMonitorConfig: Codable, Sendable {
    /// Security-scoped bookmark data for the monitored folder.
    var bookmarkData: Data?
    /// Polling interval in seconds. Default: 300 (5 minutes).
    var pollingInterval: TimeInterval = 300
    /// Whether automatic monitoring is enabled.
    var isEnabled: Bool = false
    /// Set of processed file identifiers ("standardized_path:file_size_bytes").
    /// Only tracks files discovered after `monitoringStartDate`.
    var processedFiles: Set<String> = []
    /// Timestamp when monitoring was first enabled. Files modified before this date are ignored.
    var monitoringStartDate: Date?
    /// How far back each scan looks for new files. Default: 1 day.
    var lookbackWindow: LookbackWindow = .oneDay
}

/// Persists folder monitor configuration and processed file tracking.
final class FolderMonitorStore {
    private let fileURL: URL
    private(set) var config: FolderMonitorConfig

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.fileURL = appDir.appendingPathComponent("folder_monitor.json")
        self.config = Self.load(from: fileURL)
    }

    private static func load(from url: URL) -> FolderMonitorConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return FolderMonitorConfig() }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(FolderMonitorConfig.self, from: data)
        } catch {
            return FolderMonitorConfig()
        }
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(config)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save folder monitor config: \(error)")
        }
    }

    func updateBookmark(_ data: Data?) {
        config.bookmarkData = data
        save()
    }

    func updatePollingInterval(_ interval: TimeInterval) {
        config.pollingInterval = interval
        save()
    }

    func setEnabled(_ enabled: Bool) {
        config.isEnabled = enabled
        save()
    }

    func markFileProcessed(_ identifier: String) {
        config.processedFiles.insert(identifier)
    }

    func markFilesProcessed(_ identifiers: [String]) {
        config.processedFiles.formUnion(identifiers)
        save()
    }

    func isFileProcessed(_ identifier: String) -> Bool {
        config.processedFiles.contains(identifier)
    }

    func clearProcessedFiles() {
        config.processedFiles.removeAll()
        save()
    }

    func setMonitoringStartDate(_ date: Date?) {
        config.monitoringStartDate = date
        save()
    }

    func setLookbackWindow(_ window: LookbackWindow) {
        config.lookbackWindow = window
        save()
    }

    /// Build a file identifier from a URL: "standardized_path:file_size_bytes".
    static func fileIdentifier(for url: URL) -> String {
        let standardized = url.standardizedFileURL.path
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return "\(standardized):\(size)"
    }
}
