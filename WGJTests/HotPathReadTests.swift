import SwiftData
import XCTest
@testable import WGJ

@MainActor
final class HotPathReadTests: XCTestCase {
    func testTemplateRecencyReadsVisibleLinkedWorkoutsAndUsesLegacyStartDate() throws {
        try withDiskContext { context in
            let templateID = UUID()
            func addWorkout(_ seconds: TimeInterval, template: UUID?, archived: Bool = false,
                            status: WorkoutSessionStatus = .completed, legacy: Bool = false) {
                let date = Date(timeIntervalSince1970: seconds)
                let workout = WorkoutSession(templateID: template, name: "Workout", status: status,
                                             startedAt: date, endedAt: legacy ? nil : date.addingTimeInterval(10))
                if archived { workout.archivedAt = date }
                context.insert(workout)
            }
            addWorkout(100, template: templateID)
            addWorkout(200, template: templateID, legacy: true)
            addWorkout(300, template: templateID, archived: true)
            addWorkout(400, template: templateID, status: .active)
            addWorkout(500, template: UUID())
            addWorkout(600, template: nil)
            try context.save()

            let read = ModelContext(context.container)
            let repository = WorkoutSessionRepository(modelContext: read)
            XCTAssertEqual(try repository.latestCompletedDates(forTemplateIDs: [templateID]),
                           [templateID: Date(timeIntervalSince1970: 200)])
            XCTAssertTrue(try repository.latestCompletedDates(forTemplateIDs: []).isEmpty)
            XCTAssertFalse(read.hasChanges)
        }
    }

    func testPageStartedDuringReloadCannotRestoreHiddenWorkoutAfterReloadPublishes() throws {
        try withDiskContext { context in
            _ = insertWorkout(context, at: 100, exerciseUUID: "bench", weight: 50)
            _ = insertWorkout(context, at: 200, exerciseUUID: "bench", weight: 60)
            let newest = insertWorkout(context, at: 300, exerciseUUID: "bench", weight: 70)
            try context.save()
            let controller = HistoryOverviewController()
            controller.apply(try HistoryOverviewSnapshotLoader.load(
                modelContext: context, selectedDayFilter: nil, pageSize: 1
            ))

            // A reload is in flight when pagination captures the old list.
            let pageBaseRevision = controller.snapshotRevision
            let pendingPage = try HistoryOverviewSnapshotLoader.loadPage(
                modelContext: context, after: try XCTUnwrap(controller.pageCursor),
                pageSize: 1
            )
            newest.archivedAt = Date(timeIntervalSince1970: 400)
            try context.save()
            controller.apply(try HistoryOverviewSnapshotLoader.load(
                modelContext: context, selectedDayFilter: nil, pageSize: 1
            ))
            let refreshedSections = controller.sections
            let refreshedCounts = controller.calendarWorkoutCountsByDay
            let refreshedRevision = controller.snapshotRevision

            // The old page finishes after the reload has published.
            XCTAssertFalse(controller.applyAppendedPage(pendingPage, basedOn: pageBaseRevision))
            XCTAssertEqual(controller.sections, refreshedSections)
            XCTAssertEqual(controller.calendarWorkoutCountsByDay, refreshedCounts)
            XCTAssertEqual(controller.snapshotRevision, refreshedRevision)
            XCTAssertFalse(controller.sections.flatMap(\.cards).contains { $0.sessionID == newest.id })

            // Rejecting the stale result must still allow a fresh page to load.
            let freshPage = try HistoryOverviewSnapshotLoader.loadPage(
                modelContext: context, after: try XCTUnwrap(controller.pageCursor),
                pageSize: 1
            )
            XCTAssertTrue(controller.applyAppendedPage(freshPage, basedOn: refreshedRevision))
            XCTAssertEqual(controller.sections.flatMap(\.cards).count, 2)
            XCTAssertFalse(controller.hasMorePages)
        }
    }

    func testHistoryPagesAppendOnlyNewCardsAndCombineTheirSharedMonth() throws {
        try withDiskContext { context in
            let old = insertWorkout(context, at: 1_698_500_000, exerciseUUID: "bench", weight: 50)
            let middle = insertWorkout(context, at: 1_700_000_000, exerciseUUID: "bench", weight: 60)
            let newest = insertWorkout(context, at: 1_700_000_100, exerciseUUID: "bench", weight: 70)
            let earliest = insertWorkout(context, at: 1_695_000_000, exerciseUUID: "bench", weight: 40)
            try context.save()
            let first = try HistoryOverviewSnapshotLoader.load(
                modelContext: context, selectedDayFilter: nil, pageSize: 1
            )
            let controller = HistoryOverviewController()
            controller.apply(first)
            let cursor = try XCTUnwrap(controller.pageCursor)
            let next = try HistoryOverviewSnapshotLoader.loadPage(
                modelContext: context,
                after: cursor,
                pageSize: 2
            )
            XCTAssertEqual(next.sections.flatMap(\.cards).map(\.sessionID), [middle.id, old.id])
            controller.applyAppendedPage(next, basedOn: controller.snapshotRevision)
            XCTAssertEqual(controller.sections.map { $0.cards.map(\.sessionID) }, [[newest.id, middle.id], [old.id]])
            XCTAssertTrue(controller.hasMorePages)
            // Repeated rows must leave both the rendered list and the fetch cursor valid.
            controller.applyAppendedPage(next, basedOn: controller.snapshotRevision)
            XCTAssertEqual(controller.sections.flatMap(\.cards).map(\.sessionID), [newest.id, middle.id, old.id])
            XCTAssertEqual(controller.pageCursor?.sessionID, old.id)
            XCTAssertEqual(controller.calendarWorkoutCountsByDay, first.calendarWorkoutCountsByDay)
            let last = try HistoryOverviewSnapshotLoader.loadPage(
                modelContext: context, after: try XCTUnwrap(controller.pageCursor),
                pageSize: 1
            )
            controller.applyAppendedPage(last, basedOn: controller.snapshotRevision)
            XCTAssertEqual(controller.sections.flatMap(\.cards).map(\.sessionID), [newest.id, middle.id, old.id, earliest.id])
            XCTAssertFalse(controller.hasMorePages)
            XCTAssertFalse(context.hasChanges)
        }
    }

    func testRebasingSelectedDayPreservesSeparatelyBrowsedMonth() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        var stockholm = newYork
        stockholm.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Stockholm"))
        let october15 = DateComponents(year: 2026, month: 10, day: 15)
        let november1 = DateComponents(year: 2026, month: 11, day: 1)
        var selection = HistoryCalendarSelection(
            calendar: newYork, displayedMonth: try XCTUnwrap(newYork.date(from: november1)),
            selectedDay: try XCTUnwrap(newYork.date(from: october15))
        )
        XCTAssertTrue(selection.updateCalendar(stockholm))
        XCTAssertEqual(selection.selectedDay, stockholm.date(from: october15))
        XCTAssertEqual(selection.displayedMonth, stockholm.date(from: november1))
        XCTAssertFalse(selection.updateCalendar(stockholm))
    }

    func testHistoryPagesCannotMixCalendarTimeZones() throws {
        try withDiskContext { context in
            let older = insertWorkout(context, at: 1_700_000_000, exerciseUUID: "bench", weight: 50)
            let newer = insertWorkout(context, at: 1_700_000_100, exerciseUUID: "bench", weight: 60)
            try context.saveWithRecoveryProtection()

            var newYork = Calendar(identifier: .gregorian)
            newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
            var stockholm = newYork
            stockholm.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Stockholm"))
            let controller = HistoryOverviewController()
            controller.apply(try HistoryOverviewSnapshotLoader.load(
                modelContext: context, selectedDayFilter: nil, pageSize: 1, calendar: newYork
            ))

            let stockholmPage = try HistoryOverviewSnapshotLoader.loadPage(
                modelContext: context, after: try XCTUnwrap(controller.pageCursor), pageSize: 1, calendar: stockholm
            )
            XCTAssertNotEqual(controller.sections.first?.id, stockholmPage.sections.first?.id)
            XCTAssertFalse(controller.applyAppendedPage(stockholmPage, basedOn: controller.snapshotRevision))
            XCTAssertEqual(controller.sections.flatMap(\.cards).map(\.sessionID), [newer.id])

            controller.apply(try HistoryOverviewSnapshotLoader.load(
                modelContext: context, selectedDayFilter: nil, pageSize: 1, calendar: stockholm
            ))
            XCTAssertTrue(controller.applyAppendedPage(stockholmPage, basedOn: controller.snapshotRevision))
            XCTAssertEqual(controller.sections.count, 1)
            XCTAssertEqual(controller.sections.flatMap(\.cards).map(\.sessionID), [newer.id, older.id])
            XCTAssertEqual(controller.calendarWorkoutCountsByDay, [stockholm.startOfDay(for: try XCTUnwrap(newer.endedAt)): 2])
        }
    }

    func testCancelledImageReadDoesNotReturnFileContents() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1, 2, 3]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await ExerciseImageDiskWorker.shared.readData(from: url)
        }.value
        XCTAssertNil(data)
        let normalRead = await ExerciseImageDiskWorker.shared.readData(from: url)
        XCTAssertEqual(normalRead, Data([1, 2, 3]))
    }

    func testPreviousPerformanceReadsLegacyWorkoutsWithScalarLinksFromDisk() throws {
        try withDiskContext { context in
            _ = insertWorkout(context, at: 100, exerciseUUID: "bench", weight: 50)
            let legacy = insertWorkout(context, at: 250, exerciseUUID: "bench", weight: 60)
            legacy.endedAt = nil // The older format uses the start date, which is 200 here.
            _ = insertWorkout(context, at: 300, exerciseUUID: "row", weight: 70)
            try context.saveWithRecoveryProtection()

            let read = ModelContext(context.container)
            let bench = WorkoutPreviousPerformanceRequest(id: UUID(), catalogExerciseUUID: "bench",
                templateExerciseID: nil, drafts: [.init()])
            let unusedExercise = WorkoutPreviousPerformanceRequest(id: UUID(), catalogExerciseUUID: "squat",
                templateExerciseID: nil, drafts: [.init()])
            let results = try WorkoutPreviousPerformanceLookup(modelContext: read).load(
                requests: [bench, unusedExercise], templateID: nil,
                before: Date(timeIntervalSince1970: 225), excludingSessionID: UUID()
            )
            XCTAssertEqual(results[bench.id]?.previous(at: 0)?.weight, 60)
            XCTAssertEqual(results[unusedExercise.id]?.previousBySetIndex, [:])
            XCTAssertFalse(read.hasChanges)
        }
    }

    func testPreviousSetsPreferLatestCanonicalRowsAndExcludeHiddenFutureAndActiveWorkouts() throws {
        try withDiskContext { context in
            let old = insertWorkout(context, at: 100, exerciseUUID: "bench", weight: 50)
            _ = try HistoryProjectionRepository(modelContext: context).rebuildFacts(forSessionID: old.id)
            _ = insertWorkout(context, at: 200, exerciseUUID: "bench", weight: 60)
            let hidden = insertWorkout(context, at: 250, exerciseUUID: "bench", weight: 70)
            hidden.archivedAt = Date(timeIntervalSince1970: 260)
            let active = insertWorkout(context, at: 270, exerciseUUID: "bench", weight: 80)
            active.status = .active
            _ = insertWorkout(context, at: 400, exerciseUUID: "bench", weight: 90)
            let excluded = insertWorkout(context, at: 280, exerciseUUID: "bench", weight: 100)
            _ = insertWorkout(context, at: 150, exerciseUUID: "squat", weight: 110)
            try context.save()

            let maps = try WorkoutSessionRepository(modelContext: context).previousSetMaps(
                forExercises: [" bench ", "squat", "missing"],
                before: Date(timeIntervalSince1970: 300), excludingSessionID: excluded.id
            )
            XCTAssertEqual(maps["bench"]?[0]?.weight, 60)
            XCTAssertEqual(maps["squat"]?[0]?.weight, 110)
            XCTAssertNil(maps["missing"])
            XCTAssertFalse(context.hasChanges)
            XCTAssertEqual(try WorkoutSessionRepository(modelContext: context).archivedSessions().map(\.id), [hidden.id])
        }
    }

    func testBatchedSourceUsesScalarForeignKeysAndPreservesExerciseAndSetOrder() throws {
        try withDiskContext { context in
            let session = insertWorkout(context, at: 100, exerciseUUID: "bench", weight: 50)
            let exercise = WorkoutSessionExercise(
                sessionID: session.id, catalogExerciseUUID: "squat",
                exerciseNameSnapshot: "Squat", categorySnapshot: "Strength",
                muscleSummarySnapshot: "Legs", sortOrder: 1
            )
            context.insert(exercise)
            for index in [2, 0, 1] {
                context.insert(WorkoutSessionSet(
                    sessionExerciseID: exercise.id, sortOrder: index,
                    actualReps: 8, actualWeight: Double(70 + index), isCompleted: true
                ))
            }
            try context.save()
            let source = try HistoryProjectionSnapshotBuilder.loadSource(
                for: session, repository: WorkoutSessionRepository(modelContext: context)
            )
            XCTAssertEqual(source.exercises.map { $0.exercise.catalogExerciseUUID }, ["bench", "squat"])
            XCTAssertEqual(source.exercises[1].sets.map(\.sortOrder), [0, 1, 2])
            XCTAssertEqual(source.projectedFacts().count, 4)
            let progress = try WorkoutProgressSessionInput(
                session: session, repository: WorkoutSessionRepository(modelContext: context)
            )
            XCTAssertEqual(progress.exercises[1].sets.map(\.weight), [70, 71, 72])
            XCTAssertFalse(context.hasChanges)
        }
    }

    func testFilteredFactsReturnOnlyRequestedExercisesInNewestFirstOrder() throws {
        try withDiskContext { context in
            let repository = HistoryProjectionRepository(modelContext: context)
            for (time, exercise) in [(100.0, "bench"), (200.0, "squat"), (300.0, "bench")] {
                let session = insertWorkout(context, at: time, exerciseUUID: exercise, weight: 50)
                try context.save()
                _ = try repository.rebuildFacts(forSessionID: session.id)
            }
            XCTAssertEqual(try repository.facts(forExercises: ["bench"]).map(\.completedAt),
                           [Date(timeIntervalSince1970: 300), Date(timeIntervalSince1970: 100)])
            XCTAssertTrue(try repository.facts(forExercises: []).isEmpty)
            XCTAssertFalse(context.hasChanges)
        }
    }

    private func insertWorkout(
        _ context: ModelContext, at time: Double, exerciseUUID: String, weight: Double
    ) -> WorkoutSession {
        let date = Date(timeIntervalSince1970: time)
        let session = WorkoutSession(name: "Workout", status: .completed,
                                     startedAt: date.addingTimeInterval(-50), endedAt: date)
        context.insert(session)
        let exercise = WorkoutSessionExercise(
            sessionID: session.id, catalogExerciseUUID: exerciseUUID,
            exerciseNameSnapshot: exerciseUUID, categorySnapshot: "Strength",
            muscleSummarySnapshot: "Chest", sortOrder: 0
        )
        context.insert(exercise)
        context.insert(WorkoutSessionSet(sessionExerciseID: exercise.id, sortOrder: 0,
                                        actualReps: 8, actualWeight: weight, isCompleted: true))
        return session
    }

    private func withDiskContext(_ body: (ModelContext) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = AppSchema.makeFull()
        let configuration = ModelConfiguration(
            schema: schema, url: directory.appendingPathComponent("test.store"), cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try body(context)
    }
}
