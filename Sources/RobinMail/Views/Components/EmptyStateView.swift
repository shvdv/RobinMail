import SwiftUI

/// Sheet for importing .eml files via drag-and-drop or folder picker.
struct ImportSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var isDragOver = false
    let onChoose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RobinMail")
                        .font(.headline)
                    Text("No Worms. Just Contacts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            VStack(spacing: 20) {
                Spacer()

                DragDropArea(isDragOver: $isDragOver) { urls in
                    dismiss()
                    Task { await appState.startProcessing(urls: urls) }
                }
                .frame(maxWidth: 400)

                Button(action: onChoose) {
                    Label("Choose Folder or Files", systemImage: "folder.badge.plus")
                        .frame(minWidth: 200)
                }
                .controlSize(.large)

                if !appState.recentFolders.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recent")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fontWeight(.medium)
                        ForEach(appState.recentFolders, id: \.path) { folder in
                            Button(action: {
                                guard let resolvedURL = appState.resolveRecentFolder(folder) else {
                                    appState.lastError = "Cannot access folder (permission expired). Please use Choose Folder instead."
                                    return
                                }
                                dismiss()
                                Task {
                                    await appState.startProcessing(folder: resolvedURL)
                                    resolvedURL.stopAccessingSecurityScopedResource()
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "folder")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(folder.lastPathComponent)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text("(\(folder.path))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary.opacity(0.7))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 4) {
                    Image(systemName: "lock.shield")
                    Text("All processing happens on-device. No data is sent anywhere.")
                }
                .foregroundStyle(.secondary.opacity(0.7))

                Spacer()
            }
            .padding()
        }
        .frame(width: 550, height: 650)
    }
}
