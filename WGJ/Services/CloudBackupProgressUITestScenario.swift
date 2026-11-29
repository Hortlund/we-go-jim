#if DEBUG
import CloudKit
import Foundation
import SwiftData
import UIKit

/// Exercises the real presentation path without requiring an iCloud account or
/// replacing any user data. Only available with an explicitly in-memory launch.
@MainActor
enum CloudBackupProgressUITestScenario {
    private static var installed = false
    private static var hasSwitchedReviewAccount = false

    static var reviewStore: (any UserDataCloudBackupStoring)? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("UITEST_IN_MEMORY_STORE"),
              arguments.contains(where: { $0.hasPrefix("UITEST_BACKUP_PROGRESS_REVIEW") }) else { return nil }
        return ReviewStore()
    }

    static func installIfRequested(container: ModelContainer, workoutCompletion: WorkoutCompletionPresentationState) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard !installed, arguments.contains("UITEST_IN_MEMORY_STORE"),
              let scenario = arguments.first(where: { $0.hasPrefix("UITEST_BACKUP_PROGRESS_") }) else { return }
        installed = true
        if let reviewStore {
            let context = ModelContext(container)
            let workout = WorkoutSession(name: "New workout", status: .completed, endedAt: .now)
            context.insert(WorkoutSession(name: "Transferred workout", status: .completed, endedAt: .now))
            context.insert(workout)
            try? context.saveWithRecoveryProtection()
            if scenario == "UITEST_BACKUP_PROGRESS_REVIEW_WORKOUT" {
                workoutCompletion.present(sessionID: workout.id)
            }
            let state = AppRuntimeState.shared
            state.updateCloudState(runtimeMode: .available, isEnabled: true, errorDescription: nil)
            let metadata = try? await reviewStore.fetchBackupMetadata()
            if let revision = state.beginCloudBackupMetadataCheck(isStartup: true) {
                state.finishCloudBackupMetadataCheck(metadata, requiresReview: true, matching: revision)
            }
            if scenario == "UITEST_BACKUP_PROGRESS_REVIEW_ACCOUNT_CHANGE" {
                let foregroundEvents = NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification)
                    .map { _ in () }
                for await _ in foregroundEvents {
                    hasSwitchedReviewAccount = true
                    NotificationCenter.default.post(name: .CKAccountChanged, object: nil)
                    break
                }
            }
            return
        }
        let center = CloudBackupProgressCenter.shared
        let isAutomatic = scenario == "UITEST_BACKUP_PROGRESS_AUTOMATIC"
        let isRetry = scenario == "UITEST_BACKUP_PROGRESS_RETRY"
        let requestID = UUID()
        let operation: CloudBackupOperation
        if isRetry {
            guard let started = center.beginRestore(requestID: requestID, foreground: true) else { return }
            operation = started
        } else {
            operation = center.begin(kind: isAutomatic ? .backup : .restore, foreground: !isAutomatic)
        }
        operation.update(.init(stage: isAutomatic ? .uploading : .downloading, completed: 50, total: 200))
        try? await Task.sleep(for: .seconds(12))
        if isRetry {
            center.finish(operation, outcome: .failure("The connection was interrupted."))
            try? await Task.sleep(for: .seconds(5))
            guard let retry = center.beginRestore(requestID: requestID, foreground: true) else { return }
            retry.update(.init(stage: .restoring))
            try? await Task.sleep(for: .seconds(12))
            center.finish(retry, outcome: .success("Your backup has been restored on this device."))
        } else if scenario == "UITEST_BACKUP_PROGRESS_FAILURE" {
            center.finish(operation, outcome: .failure("The connection was interrupted. Check your connection and try again."))
        } else {
            center.finish(operation, outcome: .success("Your backup has been restored on this device."))
        }
    }

    private nonisolated struct ReviewStore: UserDataCloudBackupStoring {
        let updatedAt = Date(timeIntervalSince1970: 1_767_225_600)

        func accountIdentifier() async throws -> String {
            await hasSwitchedReviewAccount ? "review-test-new-account" : "review-test-account"
        }

        func fetchBackupMetadata() async throws -> UserDataCloudBackupRemoteMetadata? {
            let workouts = await hasSwitchedReviewAccount ? 3 : 1
            return .init(updatedAt: updatedAt, contentSummary: .init(profileCount: 1, profileWidgetCount: 0, customExerciseCount: 0,
                templateFolderCount: 0, workoutTemplateCount: 0, templateCardioBlockCount: 0, templateExerciseCount: 0,
                templateComponentCount: 0, templateSetCount: 0, templateDropStageCount: 0, completedWorkoutCount: workouts,
                workoutCardioBlockCount: 0, workoutExerciseCount: 0, workoutSetCount: 0, workoutDropStageCount: 0))
        }

        func fetchBackup() async throws -> UserDataCloudBackupRemoteRecord? { nil }
        func saveBackup(_ record: UserDataCloudBackupRemoteRecord, expectedUpdatedAt: Date?) async throws {
            guard expectedUpdatedAt == updatedAt else { throw UserDataCloudBackupSafetyError.remoteChanged }
            try await Task.sleep(for: .seconds(2))
        }
        func deleteBackup() async throws { throw CocoaError(.featureUnsupported) }
    }
}
#endif
