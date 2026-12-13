import SwiftUI

struct ConfidenceBadge: View {
    let score: ConfidenceScore

    var body: some View {
        Text(score.level.label)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .clipShape(Capsule())
    }

    private var backgroundColor: Color {
        switch score.level {
        case .high: .green.opacity(0.15)
        case .medium: .orange.opacity(0.15)
        case .low: .red.opacity(0.15)
        }
    }

    private var foregroundColor: Color {
        switch score.level {
        case .high: .green
        case .medium: .orange
        case .low: .red
        }
    }
}
