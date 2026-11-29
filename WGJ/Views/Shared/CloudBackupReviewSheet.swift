import SwiftData
import SwiftUI

struct CloudBackupReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let backupStore: any UserDataCloudBackupStoring
    let onChoose: (CloudBackupReview.Selection) -> Void

    @State private var loaded: (review: CloudBackupReview, sessionRevision: Int)?
    @State private var loadError: String?
    @State private var retryCount = 0
    @State private var confirmation: CloudBackupReview.Selection?

    private var sessionRevision: Int { AppRuntimeState.shared.cloudBackupSessionRevision }
    private var showConfirmation: Binding<Bool> {
        Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    WGJRootHeader(
                        "Review Backup",
                        subtitle: "Your WGJ data is saved on this iPhone. Check what’s on this iPhone and in iCloud before choosing how to continue."
                    )
                    if let loaded, loaded.sessionRevision == sessionRevision {
                        comparison(loaded.review)
                        backupOptions(loaded.review, revision: loaded.sessionRevision)
                    } else if let loadError {
                        VStack(alignment: .leading, spacing: 12) {
                            WGJSectionHeader("Couldn’t check iCloud", subtitle: loadError)
                            Button("Try Again") { retryCount += 1 }
                                .buttonStyle(WGJGhostButtonStyle())
                        }
                        .padding(16)
                        .wgjCardContainer()
                    } else {
                        ProgressView("Checking both copies…")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
            .wgjScreenBackground()
            .wgjNavigationChrome()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Review Later") { dismiss() }
                        .accessibilityIdentifier("cloud-backup-review-later")
                }
            }
            .task(id: [sessionRevision, retryCount]) { await loadReview() }
            .onChange(of: sessionRevision) { _, _ in confirmation = nil }
            .alert(
                confirmation?.choice == .restoreCloud ? "Replace the data on this iPhone?" : "Back up this iPhone?",
                isPresented: showConfirmation, presenting: confirmation
            ) { selection in
                Button("Cancel", role: .cancel) {}
                if selection.choice == .restoreCloud {
                    Button("Restore from iCloud", role: .destructive) { confirm(selection) }
                } else {
                    Button("Back Up This iPhone", role: selection.review.remote == nil ? nil : .destructive) { confirm(selection) }
                }
            } message: { selection in
                if selection.choice == .restoreCloud {
                    Text("Anything saved only on this iPhone, including new workouts, templates, and any unfinished workout, will be removed.")
                } else if selection.review.remote != nil {
                    Text("Everything on this iPhone stays here. If iCloud needs to be updated, the current iCloud copy becomes the previous backup.")
                } else {
                    Text("Your saved WGJ data on this iPhone will be copied to iCloud.")
                }
            }
        }
        .accessibilityIdentifier("cloud-backup-review-sheet")
    }

    private func comparison(_ review: CloudBackupReview) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let remote = review.remote {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Last iCloud backup")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WGJTheme.textPrimary)
                    Text(remote.updatedAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                        .accessibilityIdentifier("cloud-backup-review-date")
                }
            } else {
                Label("No iCloud backup found", systemImage: "icloud.slash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WGJTheme.textSecondary)
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text("This iPhone").gridColumnAlignment(.trailing)
                    Text("iCloud").gridColumnAlignment(.trailing)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(WGJTheme.textSecondary)

                comparisonRow("Workouts", local: review.local.completedWorkoutCount, remote: review.remote?.contentSummary?.completedWorkoutCount)
                comparisonRow("Templates", local: review.local.workoutTemplateCount, remote: review.remote?.contentSummary?.workoutTemplateCount)
                comparisonRow("Custom exercises", local: review.local.customExerciseCount, remote: review.remote?.contentSummary?.customExerciseCount)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let remote = review.remote {
                Text(remote.contentSummary == nil
                     ? "Item counts are unavailable for this iCloud backup."
                     : "Item counts can match even when the workouts differ.")
                    .font(.caption)
                    .foregroundStyle(WGJTheme.textSecondary)
            }
        }
        .padding(16)
        .wgjCardContainer()
    }

    private func comparisonRow(_ title: LocalizedStringKey, local: Int, remote: Int?) -> some View {
        GridRow {
            Text(title).gridColumnAlignment(.leading)
            Text(local, format: .number).accessibilityLabel("This iPhone, \(local)")
            if let remote {
                Text(remote, format: .number).accessibilityLabel("iCloud, \(remote)")
            } else {
                Text("–").accessibilityLabel("iCloud count unavailable")
            }
        }
        .font(.subheadline)
        .foregroundStyle(WGJTheme.textPrimary)
    }

    private func backupOptions(_ review: CloudBackupReview, revision: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if review.backupRestriction == nil {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        confirmation = .init(choice: .backUpDevice, review: review, sessionRevision: revision)
                    } label: {
                        Label("Back Up This iPhone", systemImage: "icloud.and.arrow.up")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityIdentifier("cloud-backup-review-device")
                    Text("Keep your data on this iPhone and make it the current iCloud backup.")
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }
            } else if review.backupRestriction == .differentAccount {
                Text("This iPhone’s data is linked to another iCloud account. Sign in to that account to back it up.")
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)
            }

            if review.remote != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        confirmation = .init(choice: .restoreCloud, review: review, sessionRevision: revision)
                    } label: {
                        Label("Restore from iCloud", systemImage: "icloud.and.arrow.down")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityIdentifier("cloud-backup-review-restore")
                    Text("Replace the data on this iPhone with the iCloud copy.")
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }
            }
        }
    }

    private func loadReview() async {
        let revision = sessionRevision
        loaded = nil
        loadError = nil
        do {
            let review = try await UserDataCloudBackupService(
                localContainer: modelContext.container, backupStore: backupStore
            ).loadBackupReview()
            guard !Task.isCancelled, revision == sessionRevision else { return }
            loaded = (review, revision)
        } catch {
            guard !Task.isCancelled, revision == sessionRevision else { return }
            loadError = "Check your connection and iCloud sign-in, then try again. Your data is saved on this iPhone."
        }
    }

    private func confirm(_ selection: CloudBackupReview.Selection) {
        guard selection.sessionRevision == sessionRevision else { return }
        onChoose(selection)
        dismiss()
    }
}

@MainActor
@Observable
final class CloudBackupReviewRequest {
    var isPending = false

    func request() { isPending = true }

    nonisolated deinit { }
}

extension EnvironmentValues {
    @Entry var cloudBackupReviewRequest: CloudBackupReviewRequest? = nil
}
