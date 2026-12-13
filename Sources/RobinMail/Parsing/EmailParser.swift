import Foundation

protocol EmailParser: Sendable {
    func canParse(fileExtension: String) -> Bool
    func parse(fileAt url: URL) throws -> ParsedEmail
}

enum ParsingError: Error, LocalizedError {
    case unreadableFile(String)
    case invalidFormat(String)

    var errorDescription: String? {
        switch self {
        case .unreadableFile(let path):
            return "Could not read file: \(path)"
        case .invalidFormat(let reason):
            return "Invalid email format: \(reason)"
        }
    }
}
