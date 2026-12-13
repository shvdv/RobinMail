import SwiftUI

extension String {
    /// Deterministic color for a tag string, based on a stable hash of its Unicode scalars.
    func tagColor() -> Color {
        let colors: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .indigo, .mint]
        let hash = unicodeScalars.reduce(0) { $0 &+ Int($1.value) &* 31 }
        return colors[abs(hash) % colors.count]
    }
}
