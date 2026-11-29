import SwiftData
import XCTest
@testable import WGJ

@MainActor
final class WorkoutScheduleTests: XCTestCase {
    func testScheduledCompletionsAdvanceExactlyOnceAndLoopThroughRepeatedTemplates() throws {
        let fixture = try makeFixture()
        let pushAgain = WorkoutScheduleStep(templateID: fixture.push.templateID)
        let saved = try fixture.repository.save(id: nil, name: "Push / Pull", steps: [fixture.push, fixture.pull, pushAgain], startingStepID: nil)
        let scheduledPush = try fixture.session(for: saved)
        let first = try fixture.completion.completeWorkout(session: scheduledPush)
        XCTAssertEqual(first.nextScheduledWorkoutName, "Pull")
        XCTAssertEqual(try fixture.readSchedule().nextStep, fixture.pull)

        XCTAssertEqual(try fixture.completion.completeWorkout(session: scheduledPush).disposition, .alreadyCompleted)
        let unscheduledPull = ActiveWorkoutRuntimeSession(templateID: fixture.pull.templateID, name: "Pull")
        XCTAssertNil(try fixture.completion.completeWorkout(session: unscheduledPull).nextScheduledWorkoutName)
        XCTAssertEqual(try fixture.readSchedule().nextStep, fixture.pull)

        let second = try fixture.completion.completeWorkout(session: fixture.session(for: fixture.readSchedule()))
        XCTAssertEqual(second.nextScheduledWorkoutName, "Push")
        XCTAssertEqual(try fixture.readSchedule().nextStep, pushAgain)

        let last = try fixture.completion.completeWorkout(session: fixture.session(for: fixture.readSchedule()))
        XCTAssertEqual(last.nextScheduledWorkoutName, "Push")
        XCTAssertEqual(try fixture.readSchedule().nextStep, fixture.push)
        XCTAssertNotEqual(try fixture.readSchedule().turnID, saved.turnID)
    }

    func testSkipAndSelectInvalidateAnEarlierDraftEvenAfterReturningToTheSameStep() throws {
        let fixture = try makeFixture()
        let original = try fixture.repository.save(id: nil, name: "Push / Pull", steps: [fixture.push, fixture.pull], startingStepID: fixture.pull.id)
        let encoded = try JSONEncoder().encode(fixture.session(for: original))
        let resumed = try JSONDecoder().decode(ActiveWorkoutRuntimeSession.self, from: encoded)
        XCTAssertEqual(resumed.scheduleTurnID, original.turnID)

        let skipped = try fixture.repository.skip(turnID: original.turnID)
        XCTAssertEqual(skipped.nextStep, fixture.push)
        XCTAssertThrowsError(try fixture.repository.skip(turnID: original.turnID))
        let selected = try fixture.repository.selectNext(scheduleID: skipped.id, stepID: fixture.pull.id)
        XCTAssertEqual(selected.nextStep, fixture.pull)
        XCTAssertThrowsError(try fixture.repository.validateStart(turnID: original.turnID, templateID: fixture.pull.templateID))

        XCTAssertNil(try fixture.completion.completeWorkout(session: resumed).nextScheduledWorkoutName)
        XCTAssertEqual(try fixture.readSchedule(), selected)
        try fixture.repository.remove(scheduleID: selected.id)
        XCTAssertNil(try fixture.repository.schedule())
    }

    func testFailedWorkoutSaveLeavesTheScheduleInPlaceForRetry() throws {
        let fixture = try makeFixture()
        let schedule = try fixture.repository.save(id: nil, name: "Push / Pull", steps: [fixture.push, fixture.pull], startingStepID: nil)
        let session = try fixture.session(for: schedule)
        let failedWriteContext = ModelContext(fixture.context.container)
        failedWriteContext.autosaveEnabled = false
        let completion = WorkoutCompletionRepository(modelContext: failedWriteContext, boundaryEffects: .init(scheduleBackup: { _, _ in }))

        XCTAssertThrowsError(try LocalStoreWriteBarrier.exclusively {
            try completion.completeWorkout(session: session)
        }) { error in
            XCTAssertTrue(error is LocalStoreWriteBarrier.RestoreInProgress)
        }
        failedWriteContext.rollback()
        XCTAssertEqual(try fixture.readSchedule(), schedule)
        XCTAssertEqual(try fixture.context.fetchCount(FetchDescriptor<WorkoutSession>()), 0)

        XCTAssertEqual(try fixture.completion.completeWorkout(session: session).nextScheduledWorkoutName, "Pull")
        XCTAssertEqual(try fixture.readSchedule().nextStep, fixture.pull)
    }

    func testEditingFollowsTemplateIdentityAndRepairsMissingSteps() throws {
        let fixture = try makeFixture()
        let original = try fixture.repository.save(id: nil, name: "My plan", steps: [fixture.push, fixture.pull], startingStepID: fixture.pull.id)
        let reordered = try fixture.repository.save(id: original.id, name: "My split", steps: [fixture.pull, fixture.push], startingStepID: nil)
        XCTAssertEqual(reordered.nextStep, fixture.pull)
        XCTAssertEqual(reordered.turnID, original.turnID)

        let templates = TemplateRepository(modelContext: fixture.context)
        let deleted = try XCTUnwrap(templates.template(id: fixture.pull.templateID))
        fixture.context.delete(deleted)
        try fixture.context.saveWithRecoveryProtection()
        XCTAssertEqual(try fixture.readSchedule().nextStep, fixture.pull)
        XCTAssertThrowsError(try fixture.repository.save(id: reordered.id, name: reordered.name,
            steps: [WorkoutScheduleStep(templateID: fixture.pull.templateID)], startingStepID: nil))

        let replacement = WorkoutScheduleStep(id: fixture.pull.id, templateID: fixture.push.templateID)
        let repaired = try fixture.repository.save(id: reordered.id, name: reordered.name,
            steps: [replacement, fixture.push], startingStepID: nil)
        XCTAssertEqual(repaired.nextStep, replacement)
        XCTAssertNotEqual(repaired.turnID, reordered.turnID)
    }

    func testSavingSkippingAndRemovingScheduleRecordDeferredBackupTickets() throws {
        let fixture = try makeFixture()
        let container = fixture.context.container
        let repository = WorkoutScheduleRepository(modelContext: fixture.context, boundaryEffects: .init { container, reason in
            do { try BoundaryCloudBackupScheduler.recordPendingExport(container: container, reason: reason) }
            catch { XCTFail("Could not record the backup ticket: \(error)") }
        })

        let schedule = try repository.save(id: nil, name: "Push / Pull", steps: [fixture.push, fixture.pull], startingStepID: nil)
        let saved = try XCTUnwrap(BackupLocalJournal.pending(for: container))
        _ = try repository.skip(turnID: schedule.turnID)
        let skipped = try XCTUnwrap(BackupLocalJournal.pending(for: container))
        try repository.remove(scheduleID: schedule.id)
        let removed = try XCTUnwrap(BackupLocalJournal.pending(for: container))

        XCTAssertEqual(Set([saved.ticket, skipped.ticket, removed.ticket]).count, 3)
        for pending in [saved, skipped, removed] {
            XCTAssertFalse(pending.canExport(in: .checking))
            XCTAssertFalse(pending.canExport(in: .degraded("iCloud temporarily unavailable")))
            XCTAssertTrue(pending.canExport(in: .available))
        }
        XCTAssertNil(try repository.schedule())

        try BoundaryCloudBackupScheduler.recordPendingExport(container: container, reason: .manual)
        let manual = try XCTUnwrap(BackupLocalJournal.pending(for: container))
        XCTAssertTrue(manual.canExport(in: .checking))
    }

    func testBackupSharedChunkPreservesOrderAndCurrentStep() throws {
        let fixture = try makeFixture()
        let schedule = try fixture.repository.save(id: nil, name: "Push / Pull", steps: [fixture.push, fixture.pull], startingStepID: fixture.pull.id)
        let (shared, _) = try UserDataBackupPayloadCodec.makeChunk(context: fixture.context, sessionID: nil)
        let (push, _) = try UserDataBackupPayloadCodec.makeChunk(context: fixture.context, sessionID: nil, templateID: fixture.push.templateID)
        let (pull, _) = try UserDataBackupPayloadCodec.makeChunk(context: fixture.context, sessionID: nil, templateID: fixture.pull.templateID)
        let archive = try UserDataBackupPayloadCodec.combine([shared, push, pull], generatedAt: .now)
        let payload = try UserDataCloudBackupPayload.decodeForRestore(archive)
        XCTAssertEqual(payload.workoutSchedule, schedule)

        let restoredContext = try ModelContext(AppSchema.makeInMemoryContainer())
        try payload.mergeDatabaseGraph(into: restoredContext)
        try restoredContext.saveWithRecoveryProtection()
        XCTAssertEqual(try WorkoutScheduleRepository(modelContext: restoredContext).schedule(), schedule)
    }

    private struct Fixture {
        let context: ModelContext
        let push: WorkoutScheduleStep
        let pull: WorkoutScheduleStep

        private static let noBackup = UserDataBackupBoundaryEffects(scheduleBackup: { _, _ in })
        var repository: WorkoutScheduleRepository { .init(modelContext: context, boundaryEffects: Self.noBackup) }
        var completion: WorkoutCompletionRepository { .init(modelContext: context, boundaryEffects: Self.noBackup) }

        func readSchedule() throws -> WorkoutSchedule {
            try XCTUnwrap(WorkoutScheduleRepository(modelContext: ModelContext(context.container)).schedule())
        }

        func session(for schedule: WorkoutSchedule) throws -> ActiveWorkoutRuntimeSession {
            let step = try XCTUnwrap(schedule.nextStep)
            try repository.validateStart(turnID: schedule.turnID, templateID: step.templateID)
            var session = try ActiveWorkoutSessionFactory(modelContext: context).createSessionFromTemplate(templateID: step.templateID)
            session.scheduleTurnID = schedule.turnID
            return session
        }
    }

    private func makeFixture() throws -> Fixture {
        let context = try ModelContext(AppSchema.makeInMemoryContainer())
        context.autosaveEnabled = false
        let push = WorkoutTemplate(folderID: TemplateRepository.unfiledFolderID, name: "Push")
        let pull = WorkoutTemplate(folderID: TemplateRepository.unfiledFolderID, name: "Pull")
        context.insert(push)
        context.insert(pull)
        try context.saveWithRecoveryProtection()
        return Fixture(context: context, push: .init(templateID: push.id), pull: .init(templateID: pull.id))
    }
}
