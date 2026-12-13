import SwiftUI

/// Guided workflow bar shown after import completes.
/// Walks the user through: Potential Duplicates → Conflicts → Incomplete → Export.
struct PostImportReviewBar: View {
    @EnvironmentObject var appState: AppState

    let onReviewDuplicates: () -> Void
    let onReviewConflicts: () -> Void
    let onReviewIncomplete: () -> Void
    let onExport: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Text("RobinMail - No Worms. Just Contacts.")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("Dismiss this guide")
            }

            // Steps
            HStack(spacing: 12) {
                // Step 1: Potential Duplicates
                stepView(
                    number: 1,
                    title: "Potential Duplicates",
                    count: appState.duplicateGroups.count,
                    isResolved: duplicatesResolved,
                    isLocked: false,
                    action: onReviewDuplicates
                )

                dividerLine

                // Step 2: Data Conflicts (locked until potential duplicates are resolved)
                stepView(
                    number: 2,
                    title: "Data Conflicts",
                    count: appState.conflictCount,
                    isResolved: conflictsResolved,
                    isLocked: !duplicatesResolved,
                    action: onReviewConflicts
                )

                dividerLine

                // Step 3: Incomplete Contacts (locked until conflicts are resolved)
                stepView(
                    number: 3,
                    title: "Incomplete",
                    count: appState.incompleteCount,
                    isResolved: incompleteResolved,
                    isLocked: !conflictsResolved,
                    action: onReviewIncomplete
                )

                dividerLine

                // Step 4: Export
                HStack(spacing: 8) {
                    stepNumber(4, resolved: false)
                    Text("Export")
                        .font(.system(size: 12))
                    Button(action: onExport) {
                        Text("Export")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            // Tip
            if appState.isDetectingDuplicates {
                Text("Scanning for potential duplicates\u{2026}")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .italic()
            } else if !duplicatesResolved {
                Text("Tip: Resolve potential duplicates first \u{2014} it often fixes data conflicts too.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .italic()
            } else if !conflictsResolved {
                Text("Tip: Resolve data conflicts before filling in missing data.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .italic()
            }
        }
        .padding(12)
        .foregroundStyle(.white)
        .background(Color(nsColor: .darkGray))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    // MARK: - Computed

    /// Step 1 is resolved when detection is not running and no potential duplicate groups remain.
    /// This covers: (a) detection ran and found none, (b) user merged all potential duplicates,
    /// (c) contacts loaded from persistence without a fresh import.
    private var duplicatesResolved: Bool {
        !appState.isDetectingDuplicates && appState.duplicateGroups.isEmpty
    }

    /// Step 2 is resolved when potential duplicates are done and no data conflicts remain.
    private var conflictsResolved: Bool {
        duplicatesResolved && appState.conflictCount == 0
    }

    /// Step 3 is resolved when conflicts are done and no incomplete contacts remain.
    private var incompleteResolved: Bool {
        conflictsResolved && appState.incompleteCount == 0
    }

    // MARK: - Step View

    private func stepView(
        number: Int,
        title: String,
        count: Int,
        isResolved: Bool,
        isLocked: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(width: 20, height: 20)
            } else {
                stepNumber(number, resolved: isResolved)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(isLocked ? .white.opacity(0.4) : .white)
                if isLocked {
                    Text("Complete previous step")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.35))
                } else if isResolved {
                    Text("All clear")
                        .font(.system(size: 9))
                        .foregroundStyle(.green)
                } else if count > 0 {
                    Text("\(count) found")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                } else {
                    Text("None found")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            Button(action: action) {
                Text("Review")
                    .font(.system(size: 10, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isResolved || isLocked)
        }
    }

    // MARK: - Step Number Badge

    private func stepNumber(_ number: Int, resolved: Bool) -> some View {
        Group {
            if resolved {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.green)
            } else {
                Text("\(number)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.accentColor))
            }
        }
    }

    // MARK: - Divider

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.2))
            .frame(width: 1, height: 30)
    }
}
