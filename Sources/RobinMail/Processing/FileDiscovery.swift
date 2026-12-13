import Foundation

/// Finds email files (.eml) in a folder recursively.
enum FileDiscovery {
    static let supportedExtensions: Set<String> = ["eml", "emf", "mbox", "emlx"]

    static func findEmailFiles(in folder: URL) -> [URL] {
        findEmailFiles(in: folder, modifiedAfter: nil)
    }

    /// Find email files, optionally filtering to only those modified after a given date.
    ///
    /// Note: subdirectories are always walked. A folder's modification date only changes
    /// when its *direct* children are added or removed, so skipping "old" folders misses
    /// new messages in nested folders (e.g. Apple Mail's `…/Messages/123.emlx`) and
    /// growing mbox files.
    static func findEmailFiles(in folder: URL, modifiedAfter: Date?) -> [URL] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            // Only regular files: Apple Mail exports are folders named "Inbox.mbox"
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            guard isEmailFile(fileURL) else { continue }
            if let cutoff = modifiedAfter {
                guard let modDate = try? fileURL.resourceValues(
                    forKeys: [.contentModificationDateKey]
                ).contentModificationDate,
                    modDate > cutoff
                else { continue }
            }
            results.append(fileURL)
        }
        return results.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// True for supported extensions, and for the extension-less "mbox" file that
    /// Apple Mail's "Export Mailbox…" writes inside an "Inbox.mbox" folder.
    static func isEmailFile(_ url: URL) -> Bool {
        if supportedExtensions.contains(url.pathExtension.lowercased()) { return true }
        return url.lastPathComponent == "mbox"
            && url.deletingLastPathComponent().pathExtension.lowercased() == "mbox"
    }

    /// True if this file should be parsed as an mbox (multi-message) file.
    static func isMboxFile(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "mbox" || url.lastPathComponent == "mbox"
    }
}
