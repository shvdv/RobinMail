import SwiftUI
import UniformTypeIdentifiers

struct DragDropArea: View {
    @Binding var isDragOver: Bool
    let onDrop: ([URL]) -> Void

    var body: some View {
        FilePromiseDropView(isDragOver: $isDragOver, onDrop: onDrop)
            .frame(height: 200)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        style: StrokeStyle(lineWidth: 2, dash: [8])
                    )
                    .foregroundStyle(isDragOver ? Color.accentColor : Color.secondary.opacity(0.5))
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(isDragOver ? Color.accentColor.opacity(0.05) : Color.clear)
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 40))
                        .foregroundStyle(isDragOver ? Color.accentColor : Color.secondary)
                    Text("Drop email files or folders here")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("Supports .eml, .emf, .emlx, .mbox files and folders")
                        .font(.caption)
                        .foregroundStyle(.secondary.opacity(0.7))

                    Text("Dragging from Outlook or Apple Mail is slow for large selections. Export emails via File, Save As first, then drop the files here for best performance.")
                    .font(.caption)
                    .foregroundStyle(.orange.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                }
                .allowsHitTesting(false)
            }
    }
}

// MARK: - NSViewRepresentable for file promise support

/// An NSView-based drop target that handles regular file URLs (from Finder),
/// modern file promises (from Outlook), and Apple Mail drags (via AppleScript).
struct FilePromiseDropView: NSViewRepresentable {
    @Binding var isDragOver: Bool
    let onDrop: ([URL]) -> Void

    func makeNSView(context: Context) -> DropTargetView {
        let view = DropTargetView()
        view.onDragEnter = { DispatchQueue.main.async { isDragOver = true } }
        view.onDragExit = { DispatchQueue.main.async { isDragOver = false } }
        view.onPerformDrop = { urls in
            DispatchQueue.main.async {
                isDragOver = false
                onDrop(urls)
            }
        }
        return view
    }

    func updateNSView(_ nsView: DropTargetView, context: Context) {
        nsView.onDragEnter = { DispatchQueue.main.async { isDragOver = true } }
        nsView.onDragExit = { DispatchQueue.main.async { isDragOver = false } }
        nsView.onPerformDrop = { urls in
            DispatchQueue.main.async {
                isDragOver = false
                onDrop(urls)
            }
        }
    }
}

final class DropTargetView: NSView {
    var onDragEnter: (() -> Void)?
    var onDragExit: (() -> Void)?
    var onPerformDrop: (([URL]) -> Void)?

    /// Serial queue for receiving file promises from mail clients.
    /// Must be serial to avoid concurrent exclusive-access violations
    /// when collecting resolved URLs (e.g. Outlook sends many promises at once).
    private lazy var promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 1
        return q
    }()

    /// Keep active promise receivers alive until they resolve.
    private var activePromiseReceivers: [NSFilePromiseReceiver] = []

    private static let appleMailType = NSPasteboard.PasteboardType("com.apple.mail.PasteboardTypeMessageTransfer")

    /// Outlook-specific pasteboard types (classic and modern).
    private static let outlookTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType("com.microsoft.outlook16.email.message"),
        NSPasteboard.PasteboardType("com.microsoft.outlook.email.message"),
        NSPasteboard.PasteboardType("com.microsoft.outlook16.mailMessage"),
        NSPasteboard.PasteboardType("com.microsoft.outlook.mailMessage"),
        NSPasteboard.PasteboardType("com.microsoft.outlook16.MIMEType"),
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        var types = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        types.append(.fileURL)
        types.append(Self.appleMailType)
        // Register Outlook-specific types so the view accepts Outlook drags
        types.append(contentsOf: Self.outlookTypes)
        registerForDraggedTypes(types)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isAppleMailDrag(sender) || isOutlookDrag(sender) || hasFilePromises(sender) || hasFileURLs(sender) {
            onDragEnter?()
            return .copy
        }
        return []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        (isAppleMailDrag(sender) || isOutlookDrag(sender) || hasFilePromises(sender) || hasFileURLs(sender)) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragExit?()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        // Log all pasteboard types for debugging
        if let types = sender.draggingPasteboard.types {
            print("[DragDrop] Pasteboard types: \(types.map(\.rawValue))")
        }

        // Apple Mail — dedicated handler
        if isAppleMailDrag(sender) {
            print("[DragDrop] Detected Apple Mail drag")
            return handleAppleMailDrag(sender)
        }

        // Outlook — try direct pasteboard reading first (avoids file promise crashes
        // in classic Outlook), then fall back to file promises / file URLs.
        if isOutlookDrag(sender) {
            print("[DragDrop] Detected Outlook drag")
            return handleOutlookDrag(sender)
        }

        // Generic file promise providers
        if hasFilePromises(sender) {
            print("[DragDrop] Detected file promise drag")
            let receivers = extractFilePromiseReceivers(from: sender)
            if !receivers.isEmpty {
                return receiveModernFilePromises(receivers: receivers, appleMailFallback: false)
            }
        }

        // Finder file URLs
        if hasFileURLs(sender) {
            print("[DragDrop] Detected file URL drag")
            return receiveFileURLs(from: sender)
        }

        print("[DragDrop] No supported drag type detected")
        return false
    }

    // MARK: - Detection

    private func isAppleMailDrag(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.types?.contains(Self.appleMailType) == true
    }

    private func isOutlookDrag(_ sender: NSDraggingInfo) -> Bool {
        guard let types = sender.draggingPasteboard.types else { return false }
        // Check for any Outlook-specific pasteboard type
        for ot in Self.outlookTypes where types.contains(ot) { return true }
        // Also detect by dragging source application name
        if let source = sender.draggingSource as? NSObject,
           String(describing: type(of: source)).contains("Outlook") {
            return true
        }
        return false
    }

    private func hasFilePromises(_ sender: NSDraggingInfo) -> Bool {
        guard let types = sender.draggingPasteboard.types else { return false }
        let promiseTypes = Set(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        return !types.filter({ promiseTypes.contains($0) }).isEmpty
    }

    private func hasFileURLs(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.types?.contains(.fileURL) == true
    }

    // MARK: - Outlook Drag Handler

    /// Handle drags from Microsoft Outlook. Classic Outlook's file promise
    /// implementation can crash, so we try to read email data directly
    /// from the pasteboard first.
    private func handleOutlookDrag(_ sender: NSDraggingInfo) -> Bool {
        // Strategy 1: Read raw email data from Outlook's pasteboard items.
        // Classic Outlook puts MIME data on the pasteboard that we can extract directly.
        let pasteboardURLs = receiveFromOutlookPasteboard(sender)
        if !pasteboardURLs.isEmpty {
            print("[DragDrop] Outlook: got \(pasteboardURLs.count) message(s) from pasteboard data")
            onPerformDrop?(pasteboardURLs)
            return true
        }

        // Strategy 2: Try file URLs (Outlook sometimes provides direct file URLs)
        if hasFileURLs(sender) {
            print("[DragDrop] Outlook: trying file URLs")
            if receiveFileURLs(from: sender) { return true }
        }

        // Strategy 3: Try file promises as a last resort
        if hasFilePromises(sender) {
            print("[DragDrop] Outlook: trying file promises (fallback)")
            let receivers = extractFilePromiseReceivers(from: sender)
            if !receivers.isEmpty {
                return receiveModernFilePromises(receivers: receivers, appleMailFallback: false)
            }
        }

        print("[DragDrop] Outlook: no supported method worked")
        return false
    }

    /// Try to extract email message data directly from Outlook's drag pasteboard.
    /// Classic Outlook puts MIME/RFC 822 data on the pasteboard in several types.
    private func receiveFromOutlookPasteboard(_ sender: NSDraggingInfo) -> [URL] {
        let pb = sender.draggingPasteboard
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RobinMail-drop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        var collectedURLs: [URL] = []

        // Try Outlook-specific types first, then generic text types
        var candidateTypes = Self.outlookTypes
        candidateTypes.append(contentsOf: [
            NSPasteboard.PasteboardType("public.utf8-plain-text"),
            NSPasteboard.PasteboardType("public.plain-text"),
        ])

        // Check top-level pasteboard data
        for pbType in candidateTypes {
            guard let data = pb.data(forType: pbType) else { continue }
            guard data.count > 50 else { continue } // Skip tiny payloads
            print("[DragDrop] Outlook pasteboard type '\(pbType.rawValue)' has \(data.count) bytes")

            if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
                if Self.textLooksLikeEmail(text) {
                    let fileURL = tempDir.appendingPathComponent("outlook_pb_\(UUID().uuidString.prefix(8)).eml")
                    do {
                        try data.write(to: fileURL)
                        collectedURLs.append(fileURL)
                        print("[DragDrop] Extracted email from Outlook pasteboard type '\(pbType.rawValue)'")
                    } catch {
                        print("[DragDrop] Failed to write Outlook pasteboard data: \(error.localizedDescription)")
                    }
                    break // Use the first matching type
                }
            }
        }

        // Also check individual pasteboard items (for multi-message drags)
        if let items = pb.pasteboardItems, items.count > (collectedURLs.isEmpty ? 0 : 1) {
            print("[DragDrop] Outlook: checking \(items.count) pasteboard item(s)")
            for (index, item) in items.enumerated() {
                // Skip if we already extracted from this index
                if index == 0 && !collectedURLs.isEmpty { continue }

                for type in item.types {
                    guard let data = item.data(forType: type) else { continue }
                    guard data.count > 50 else { continue }

                    if let text = String(data: data, encoding: .utf8) {
                        if Self.textLooksLikeEmail(text) {
                            let fileURL = tempDir.appendingPathComponent("outlook_item_\(index)_\(UUID().uuidString.prefix(8)).eml")
                            do {
                                try data.write(to: fileURL)
                                collectedURLs.append(fileURL)
                                print("[DragDrop] Extracted email from Outlook item \(index), type '\(type.rawValue)'")
                            } catch {
                                print("[DragDrop] Failed to write Outlook item data: \(error.localizedDescription)")
                            }
                            break // One email per pasteboard item
                        }
                    }
                }
            }
        }

        return collectedURLs
    }

    // MARK: - Apple Mail Drag Handler

    private func handleAppleMailDrag(_ sender: NSDraggingInfo) -> Bool {
        // Strategy 1: Try reading raw message data from the pasteboard (no AppleScript)
        let pasteboardURLs = receiveFromAppleMailPasteboard(sender)
        if !pasteboardURLs.isEmpty {
            print("[DragDrop] Apple Mail: got \(pasteboardURLs.count) message(s) from pasteboard data")
            onPerformDrop?(pasteboardURLs)
            return true
        }

        // Strategy 2: Try file promises — Apple Mail on macOS 13+ may support them
        if hasFilePromises(sender) {
            print("[DragDrop] Apple Mail: trying file promises")
            let promiseReceivers = extractFilePromiseReceivers(from: sender)
            if !promiseReceivers.isEmpty {
                return receiveModernFilePromises(receivers: promiseReceivers, appleMailFallback: true)
            }
        }

        // Strategy 3: Fall back to AppleScript
        print("[DragDrop] Apple Mail: trying AppleScript")
        return receiveFromAppleMail()
    }

    // MARK: - Apple Mail Pasteboard Data (no AppleScript needed)

    /// Try to extract email message data directly from the drag pasteboard.
    /// Apple Mail puts message data on the pasteboard in several formats;
    /// this method checks for RFC 822 data or plain-text representations.
    private func receiveFromAppleMailPasteboard(_ sender: NSDraggingInfo) -> [URL] {
        let pb = sender.draggingPasteboard
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RobinMail-drop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        var collectedURLs: [URL] = []

        // Check all available types for email-like data
        let candidateTypes: [NSPasteboard.PasteboardType] = [
            NSPasteboard.PasteboardType("public.utf8-plain-text"),
            NSPasteboard.PasteboardType("com.apple.mail.PasteboardTypeMessageTransfer"),
            NSPasteboard.PasteboardType("com.apple.mail.PasteboardTypeAutomator"),
            NSPasteboard.PasteboardType("public.plain-text"),
        ]

        for pbType in candidateTypes {
            guard let data = pb.data(forType: pbType) else { continue }
            print("[DragDrop] Pasteboard type '\(pbType.rawValue)' has \(data.count) bytes")

            if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
                if Self.textLooksLikeEmail(text) {
                    let fileURL = tempDir.appendingPathComponent("mail_pb_\(UUID().uuidString.prefix(8)).eml")
                    do {
                        try data.write(to: fileURL)
                        collectedURLs.append(fileURL)
                        print("[DragDrop] Extracted email from pasteboard type '\(pbType.rawValue)'")
                    } catch {
                        print("[DragDrop] Failed to write pasteboard data: \(error.localizedDescription)")
                    }
                    break // Only use the first type that contains email data
                }
            }
        }

        // Also try to read multiple items via NSPasteboardItem
        if collectedURLs.isEmpty, let items = pb.pasteboardItems {
            print("[DragDrop] Checking \(items.count) pasteboard item(s)")
            for (index, item) in items.enumerated() {
                for type in item.types {
                    guard let data = item.data(forType: type) else { continue }
                    if let text = String(data: data, encoding: .utf8),
                       text.count > 50 {
                        if Self.textLooksLikeEmail(text) {
                            let fileURL = tempDir.appendingPathComponent("mail_item_\(index)_\(UUID().uuidString.prefix(8)).eml")
                            do {
                                try data.write(to: fileURL)
                                collectedURLs.append(fileURL)
                                print("[DragDrop] Extracted email from item \(index), type '\(type.rawValue)'")
                            } catch {
                                print("[DragDrop] Failed to write item data: \(error.localizedDescription)")
                            }
                            break // One email per pasteboard item
                        }
                    }
                }
            }
        }

        return collectedURLs
    }

    /// Extract NSFilePromiseReceiver objects from the drag info.
    private func extractFilePromiseReceivers(from sender: NSDraggingInfo) -> [NSFilePromiseReceiver] {
        var receivers: [NSFilePromiseReceiver] = []
        sender.enumerateDraggingItems(
            options: [],
            for: self,
            classes: [NSFilePromiseReceiver.self],
            searchOptions: [:]
        ) { draggingItem, _, _ in
            if let receiver = draggingItem.item as? NSFilePromiseReceiver {
                receivers.append(receiver)
            }
        }
        return receivers
    }

    // MARK: - Apple Mail (via AppleScript)

    /// Apple Mail's file promises are broken on some macOS versions (IPC timing issue),
    /// so we use AppleScript to ask Mail for the raw RFC 822 source of the selected messages.
    /// Shows an alert if the AppleScript fails (e.g. due to sandbox restrictions).
    private func receiveFromAppleMail() -> Bool {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RobinMail-drop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        // Run AppleScript on a background thread to avoid blocking the UI
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scriptSource = """
            tell application "Mail"
                set selectedMessages to selection
                set msgSources to {}
                repeat with msg in selectedMessages
                    set end of msgSources to source of msg
                end repeat
                return msgSources
            end tell
            """

            guard let script = NSAppleScript(source: scriptSource) else {
                print("[DragDrop] AppleScript: failed to create script")
                Self.showMailImportError("Could not create AppleScript to communicate with Apple Mail.")
                return
            }

            var errorInfo: NSDictionary?
            let result = script.executeAndReturnError(&errorInfo)

            if let errorInfo {
                let errorMessage = errorInfo[NSAppleScript.errorMessage] as? String ?? "Unknown error"
                let errorNumber = errorInfo[NSAppleScript.errorNumber] as? Int ?? -1
                print("[DragDrop] AppleScript error (\(errorNumber)): \(errorMessage)")
                print("[DragDrop] Full error info: \(errorInfo)")

                // Show user-friendly alert
                Self.showMailImportError(
                    "AppleScript could not access Apple Mail (error \(errorNumber)).\n\n"
                    + "Please check System Settings → Privacy & Security → Automation and ensure RobinMail has permission to control Mail.\n\n"
                    + "Alternatively, export emails from Mail as .eml files and import them via the file picker."
                )
                return
            }

            var collectedURLs: [URL] = []
            let count = result.numberOfItems
            print("[DragDrop] AppleScript returned \(count) message(s)")

            if count == 0 {
                Self.showMailImportError(
                    "Apple Mail returned 0 messages.\n\n"
                    + "Make sure you have emails selected in Mail before dragging."
                )
                return
            }

            for i in 1...count {
                guard let source = result.atIndex(i)?.stringValue, !source.isEmpty else { continue }

                let fileName = "mail_message_\(i)_\(UUID().uuidString.prefix(8)).eml"
                let fileURL = tempDir.appendingPathComponent(fileName)
                do {
                    try source.write(to: fileURL, atomically: true, encoding: .utf8)
                    collectedURLs.append(fileURL)
                } catch {
                    print("[DragDrop] failed to write .eml: \(error.localizedDescription)")
                }
            }

            print("[DragDrop] AppleScript: collected \(collectedURLs.count) file(s)")

            DispatchQueue.main.async {
                if !collectedURLs.isEmpty {
                    self?.onPerformDrop?(collectedURLs)
                }
            }
        }

        return true
    }

    /// Show an alert on the main thread when Apple Mail import fails.
    private static func showMailImportError(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Apple Mail Import"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    // MARK: - Modern File Promises (Outlook new look & Apple Mail fallback)

    /// Thread-safe collector for URLs resolved from file promises.
    private final class URLCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var _urls: [URL] = []
        private var _errors: [Error] = []

        var urls: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }
        var errors: [Error] { lock.lock(); defer { lock.unlock() }; return _errors }

        func append(_ url: URL) {
            lock.lock()
            _urls.append(url)
            lock.unlock()
        }

        func appendError(_ error: Error) {
            lock.lock()
            _errors.append(error)
            lock.unlock()
        }
    }

    private func receiveModernFilePromises(receivers: [NSFilePromiseReceiver], appleMailFallback: Bool) -> Bool {
        guard !receivers.isEmpty else { return false }

        activePromiseReceivers = receivers

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RobinMail-drop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let group = DispatchGroup()
        let collector = URLCollector()

        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: tempDir, options: [:], operationQueue: promiseQueue) { url, error in
                defer { group.leave() }
                if let error {
                    print("[DragDrop] File promise error: \(error.localizedDescription)")
                    collector.appendError(error)
                    return
                }
                Self.collectEMLFile(url, into: collector)
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.activePromiseReceivers = []
            let urls = collector.urls
            let errors = collector.errors
            print("[DragDrop] File promises resolved: \(urls.count) file(s), \(errors.count) error(s)")

            if !urls.isEmpty {
                self?.onPerformDrop?(urls)
            } else if appleMailFallback {
                // File promises from Apple Mail yielded nothing — try AppleScript
                print("[DragDrop] Apple Mail file promises empty, falling back to AppleScript")
                _ = self?.receiveFromAppleMail()
            }
        }

        return true
    }

    /// Collect a resolved promise file if it's a supported email format.
    private static func collectEMLFile(_ url: URL, into collector: URLCollector) {
        let ext = url.pathExtension.lowercased()
        if FileDiscovery.supportedExtensions.contains(ext) {
            collector.append(url)
        } else if looksLikeEML(url) {
            // File has an unrecognised extension (e.g. .msg) but contains
            // valid email headers — rename to .eml so the parser picks it up.
            let emlURL = url.deletingPathExtension().appendingPathExtension("eml")
            do {
                try FileManager.default.moveItem(at: url, to: emlURL)
                collector.append(emlURL)
            } catch {
                // Move failed — try the original URL in case it's still readable
                print("[DragDrop] Rename to .eml failed: \(error.localizedDescription), using original")
                collector.append(url)
            }
        } else {
            print("[DragDrop] Skipped unsupported file: \(url.lastPathComponent) (.\(ext))")
        }
    }

    // MARK: - Shared Helpers

    /// Check if text content starts with typical email headers (RFC 822).
    private static func textLooksLikeEmail(_ text: String) -> Bool {
        let lower = text.lowercased().prefix(512)
        return lower.hasPrefix("from ") ||
               lower.hasPrefix("received:") ||
               lower.hasPrefix("mime-version:") ||
               lower.hasPrefix("return-path:") ||
               lower.hasPrefix("date:") ||
               lower.hasPrefix("x-") ||
               lower.contains("\nfrom:") ||
               lower.contains("\nreceived:") ||
               lower.contains("\nmime-version:")
    }

    /// Check if a file's content starts with typical email headers.
    private static func looksLikeEML(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 512),
              let header = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii)
        else { return false }
        return textLooksLikeEmail(header)
    }

    // MARK: - File URLs (Finder)

    private func receiveFileURLs(from sender: NSDraggingInfo) -> Bool {
        guard let items = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else { return false }

        var collectedURLs: [URL] = []
        for url in items {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue || FileDiscovery.supportedExtensions.contains(url.pathExtension.lowercased()) {
                    collectedURLs.append(url)
                }
            }
        }

        if !collectedURLs.isEmpty {
            onPerformDrop?(collectedURLs)
            return true
        }
        return false
    }
}
