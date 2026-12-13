import Foundation

/// Reads an mbox file one message at a time, so large mailboxes never have to be
/// loaded into memory in full. Message boundaries follow the same rules as
/// `MboxParser.isMessageSeparator`, and each message is decoded on its own
/// (UTF-8, falling back to ISO Latin-1).
final class MboxStreamReader {
    private let handle: FileHandle
    private let chunkSize: Int

    /// Size of the file in bytes, for progress reporting.
    let totalBytes: Int64
    /// Bytes read from disk so far.
    private(set) var bytesRead: Int64 = 0

    private var buffer = Data()
    private var cursor = 0
    private var message = Data()
    private var previousLineBlank = true
    private var reachedEnd = false

    private static let fromPrefix = Data("From ".utf8)

    init(url: URL, chunkSize: Int = 1 << 20) throws {
        self.handle = try FileHandle(forReadingFrom: url)
        self.chunkSize = chunkSize
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        self.totalBytes = size ?? 0
    }

    deinit {
        try? handle.close()
    }

    /// Returns the next message without its "From " separator line, or nil at the end of the file.
    func nextMessage() throws -> String? {
        while true {
            // Complete lines already in the buffer. `cursor` moves forward instead of
            // removing bytes from the front, which would copy the buffer for every line.
            while let newline = buffer[cursor...].firstIndex(of: 0x0A) {
                let line = buffer[cursor..<newline]
                cursor = newline + 1
                if handleLine(line, hasNewline: true), let text = takeMessage() {
                    return text
                }
            }

            if reachedEnd {
                if cursor < buffer.endIndex {
                    let line = buffer[cursor...]
                    cursor = buffer.endIndex
                    if handleLine(line, hasNewline: false), let text = takeMessage() {
                        return text
                    }
                }
                // The last message has no separator after it
                return takeMessage()
            }

            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty {
                reachedEnd = true
            } else {
                bytesRead += Int64(chunk.count)
                // Keep only the unfinished line, then add the new chunk
                buffer = Data(buffer[cursor...]) + chunk
                cursor = buffer.startIndex
            }
        }
    }

    /// Reads up to `maxCount` messages.
    func nextBatch(maxCount: Int) throws -> [String] {
        var batch: [String] = []
        batch.reserveCapacity(maxCount)
        while batch.count < maxCount, let text = try nextMessage() {
            batch.append(text)
        }
        return batch
    }

    // MARK: - Private

    /// Adds a line to the current message. Returns true when the line is a message
    /// separator, meaning the message collected before it is complete.
    private func handleLine(_ line: Data, hasNewline: Bool) -> Bool {
        defer {
            previousLineBlank = line.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
        }
        if line.starts(with: Self.fromPrefix),
           let text = String(data: line, encoding: .utf8) ?? String(data: line, encoding: .isoLatin1),
           MboxParser.isMessageSeparator(text, previousLineBlank: previousLineBlank) {
            return true
        }
        message.append(line)
        if hasNewline { message.append(0x0A) }
        return false
    }

    /// Decodes and clears the collected message. Returns nil for blank messages.
    private func takeMessage() -> String? {
        var bytes = message
        message = Data()
        if bytes.last == 0x0A { bytes.removeLast() }
        guard let text = String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .isoLatin1),
              !text.trimmed.isEmpty
        else { return nil }
        return text
    }
}
