import Foundation

/// Predefined lookback windows for folder monitoring scans.
/// Determines how far back in time each scan checks for new email files.
enum LookbackWindow: TimeInterval, CaseIterable, Identifiable, Codable {
    case oneDay = 86400       // 24 hours
    case oneWeek = 604800     // 7 days
    case oneMonth = 2592000   // 30 days

    var id: TimeInterval { rawValue }

    var displayName: String {
        switch self {
        case .oneDay: "1 day"
        case .oneWeek: "1 week"
        case .oneMonth: "1 month"
        }
    }
}
