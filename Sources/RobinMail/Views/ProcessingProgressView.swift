import SwiftUI

struct ProcessingProgressView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 8) {
            if appState.isFinalising {
                ProgressView()
                    .progressViewStyle(.linear)

                HStack {
                    Image(systemName: "gearshape.2")
                        .foregroundStyle(.secondary)

                    Text(appState.currentFileName.isEmpty
                         ? "Finalising\u{2026}"
                         : appState.currentFileName)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)

                    Spacer()
                }
                .font(.caption)
            } else {
                ProgressView(value: appState.progress)
                    .progressViewStyle(.linear)

                HStack {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(.secondary)

                    Text(appState.currentFileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(appState.processedFiles) / \(appState.totalFiles) files")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.caption)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
