import Foundation

/// Protocol for contact extraction. Implement this to swap between
/// rule-based extraction and future LLM-based extraction.
protocol ContactExtractorProtocol: Sendable {
    func extract(from email: ParsedEmail) -> [ExtractedContact]
}
