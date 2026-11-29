import Foundation
import SwiftData

nonisolated struct DashboardMetricsRequest: Hashable, Sendable {
    let calendar: Calendar
    var records = true
    var frequency = true
    var history = true
    var allMuscleWeeks = true
    var muscleWeek: Date?

    static func full(calendar: Calendar = .current) -> Self { Self(calendar: calendar) }

    static func profile(widgets: Set<ProfileWidgetKind>, calendar: Calendar, now: Date = .now) -> Self {
        Self(calendar: calendar, records: widgets.contains(.prs), frequency: true, history: false,
             allMuscleWeeks: false,
             muscleWeek: widgets.contains(.weeklyMuscleHeatmap)
                ? calendar.dateInterval(of: .weekOfYear, for: now)?.start : nil)
    }
}

/// Dashboard reads session headers and one row per performed exercise, not every set.
nonisolated struct DashboardMetricsRepository {
    let context: ModelContext
    let calendar: Calendar

    func snapshot(request: DashboardMetricsRequest? = nil, completedSessions: [WorkoutSession]? = nil) throws -> MetricsSnapshotCache {
        try Task.checkCancellation()
        let request = request ?? .full(calendar: calendar)
        let muscleEnd = request.muscleWeek.flatMap { calendar.date(byAdding: .weekOfYear, value: 1, to: $0) }
        func needsMuscles(_ date: Date) -> Bool {
            if request.allMuscleWeeks { return true }
            guard let start = request.muscleWeek, let end = muscleEnd else { return false }
            return date >= start && date < end
        }
        let repository = WorkoutSessionRepository(modelContext: context)
        let sessions = try completedSessions ?? repository.completedSessions()
        let visible = Set(sessions.map(\.id))
        let dirty = sessions.filter {
            $0.projectionVersion != HistoryProjectionRepository.currentVersion || $0.projectionSourceUpdatedAt != $0.updatedAt
        }
        let dirtyIDs = Set(dirty.map(\.id))
        var descriptor = FetchDescriptor<ExerciseSessionSummary>(
            predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
        // Payloads are faulted only for requested metrics or the latest exercise name.
        descriptor.propertiesToFetch = [\.key, \.sessionID, \.catalogExerciseUUID, \.completedAt]
        let needsAllPayloads = request.records || request.history || request.allMuscleWeeks
        if needsAllPayloads { descriptor.propertiesToFetch.append(\.payload) }
        let rows = try context.fetch(descriptor)
        try Task.checkCancellation()
        var entries: [(String, CompletedExerciseHistoryEntry)] = []
        if !dirtyIDs.isEmpty {
            let exercises = try repository.sessionExercises(sessionIDs: dirtyIDs)
            let sets = try repository.sessionSets(sessionExerciseIDs: Set(exercises.map(\.id)))
            let stages = try repository.sessionDropStages(setIDs: Set(sets.map(\.id)))
            let setsByExercise = Dictionary(grouping: sets, by: \.sessionExerciseID)
            let exercisesBySession = Dictionary(grouping: exercises, by: \.sessionID)
            let stagesBySet = Dictionary(grouping: stages, by: \.sessionSetID)
            let persisted = try context.fetch(FetchDescriptor<CompletedSetFact>(predicate: #Predicate { dirtyIDs.contains($0.sessionID) }))
            let persistedBySession = Dictionary(grouping: persisted, by: \.sessionID)
            let activities = try repository.sessionCardioBlocks(sessionIDs: dirtyIDs).filter(\.isCompleted)
            let activitiesBySession = Dictionary(grouping: activities, by: \.sessionID)
            for session in dirty {
                try Task.checkCancellation()
                let exercises = exercisesBySession[session.id, default: []]
                let facts = exercises.isEmpty ? persistedBySession[session.id, default: []] : HistoryProjectionSnapshotBuilder.Source(
                    session: session, exercises: exercises.map { ($0, setsByExercise[$0.id, default: []]) },
                    dropStagesBySetID: stagesBySet
                ).projectedFacts().map { $0.makeModel() }
                let cardio = activitiesBySession[session.id, default: []].map { CompletedCardioFact(activity: $0, session: session) }
                entries.append(contentsOf: ExerciseHistorySummaryBuilder.entries(facts: facts, cardio: cardio).map { ($0.key, $0.value) })
            }
        }

        let recordExerciseIDs = request.records ? Set(rows.map(\.catalogExerciseUUID)).union(entries.map(\.0)) : []
        let addedWeightIDs = try ExerciseLoadContextRepository.addedWeightIDs(for: recordExerciseIDs, in: context)
        let assistanceIDs = try ExerciseLoadContextRepository.assistanceIDs(for: recordExerciseIDs, in: context)
        var best: [String: WorkoutPRRecord] = [:]
        var bodyweight: [String: BodyweightExerciseBestRecord] = [:]
        var frequency: [String: CollectedExerciseFrequency] = [:]
        var history: [String: [CompletedExerciseHistoryEntry]] = [:]
        var muscles: [Date: [ExerciseBodyMapRegion: Double]] = [:]
        let mappings: [String: WorkoutMuscleHeatmapCatalogMapping]
        if request.allMuscleWeeks || request.muscleWeek != nil {
            let ids = Set(rows.lazy.filter { needsMuscles($0.completedAt) }.map(\.catalogExerciseUUID))
                .union(entries.lazy.filter { needsMuscles($0.1.completedAt) }.map(\.0))
            mappings = try WorkoutMuscleHeatmapBuilder.catalogMappings(modelContext: context, catalogExerciseUUIDs: ids)
        } else {
            mappings = [:]
        }

        func ingest(_ exercise: String, date: Date, entry: CompletedExerciseHistoryEntry?) {
            if request.frequency {
                let old = frequency[exercise]
                frequency[exercise] = CollectedExerciseFrequency(
                    exerciseName: old.map { $0.lastPerformedAt >= date ? $0.exerciseName : (entry?.exerciseName ?? $0.exerciseName) }
                        ?? entry?.exerciseName ?? exercise,
                    sessionCount: (old?.sessionCount ?? 0) + 1,
                    lastPerformedAt: max(old?.lastPerformedAt ?? .distantPast, date))
            }
            guard let entry else { return }
            if request.history { history[exercise, default: []].append(entry) }
            if request.records {
                if assistanceIDs.contains(exercise), let set = entry.loadContext?.leastAssistanceSet {
                    let old = best[exercise]
                    let oldKg = old.map { WorkoutPerformanceMath.normalizedLoadInKilograms($0.weight, unit: $0.loadUnit) } ?? .infinity
                    if set.kilograms < oldKg || (set.hasSameLoad(as: .init(reps: 0, kilograms: oldKg)) && set.reps > (old?.reps ?? 0)) {
                        let unit = entry.maxWeightUnit
                        best[exercise] = WorkoutPRRecord(id: exercise, catalogExerciseUUID: exercise,
                            exerciseName: entry.exerciseName, estimatedOneRepMax: nil,
                            weight: unit == .lb ? set.kilograms / 0.45359237 : set.kilograms,
                            reps: set.reps, loadUnit: unit, achievedAt: date, usesAssistance: true)
                    }
                } else if addedWeightIDs.contains(exercise), let set = entry.loadContext?.heaviestSet, set.kilograms > 0 {
                    let old = best[exercise]
                    let oldWeight = old.map { WorkoutPerformanceMath.normalizedLoadInKilograms($0.weight, unit: $0.loadUnit) } ?? -1
                    if set.kilograms > oldWeight || (set.kilograms == oldWeight && set.reps > (old?.reps ?? 0)) {
                        let unit = entry.maxWeightUnit
                        let weight = unit == .lb ? set.kilograms / 0.45359237 : set.kilograms
                        best[exercise] = WorkoutPRRecord(id: exercise, catalogExerciseUUID: exercise,
                            exerciseName: entry.exerciseName, estimatedOneRepMax: nil,
                            weight: weight, reps: set.reps, loadUnit: unit, achievedAt: date, usesAddedWeight: true)
                    }
                } else if !addedWeightIDs.contains(exercise), !assistanceIDs.contains(exercise), let weight = entry.bestWeight, let reps = entry.bestReps, let value = entry.weightedOneRepMaxInKilograms {
                    let old = best[exercise]
                    let oldValue = old.map { WorkoutPerformanceMath.normalizedLoadInKilograms($0.estimatedOneRepMax ?? $0.weight, unit: $0.loadUnit) } ?? -1
                    if value > oldValue || (value == oldValue && date > (old?.achievedAt ?? .distantPast)) {
                        best[exercise] = WorkoutPRRecord(id: exercise, catalogExerciseUUID: exercise,
                            exerciseName: entry.exerciseName, estimatedOneRepMax: WorkoutPerformanceMath.estimatedOneRepMax(weight: weight, reps: reps),
                            weight: weight, reps: reps, loadUnit: entry.weightedOneRepMaxUnit, achievedAt: date)
                    }
                }
                if !assistanceIDs.contains(exercise), let reps = entry.bestBodyweightReps {
                    let old = bodyweight[exercise]
                    if reps > (old?.reps ?? 0) || (reps == old?.reps && date > (old?.achievedAt ?? .distantPast)) {
                        bodyweight[exercise] = BodyweightExerciseBestRecord(catalogExerciseUUID: exercise,
                            exerciseName: entry.exerciseName, reps: reps, achievedAt: date)
                    }
                }
            }
            if needsMuscles(date) {
                let week = request.muscleWeek ?? weekStart(date)
                let scores = WorkoutMuscleHeatmapBuilder.scores(forCatalogExerciseUUID: exercise,
                    catalogMappings: mappings, fallbackMuscleSummary: entry.muscleSummary)
                for (region, score) in scores { muscles[week, default: [:]][region, default: 0] += score * Double(entry.completedSetCount) }
            }
        }
        let validRows = rows.filter { visible.contains($0.sessionID) && !dirtyIDs.contains($0.sessionID) }
        var selectedPayloads: [String: Data] = [:]
        if !needsAllPayloads {
            var seenExercises: Set<String> = []
            let payloadKeys = Set(validRows.compactMap { row -> String? in
                let latest = request.frequency && seenExercises.insert(row.catalogExerciseUUID).inserted
                return needsMuscles(row.completedAt) || latest ? row.key : nil
            })
            if !payloadKeys.isEmpty {
                // Fetch the selected payloads together, avoiding one fault per visible row.
                var descriptor = FetchDescriptor<ExerciseSessionSummary>(predicate: #Predicate { payloadKeys.contains($0.key) })
                descriptor.propertiesToFetch = [\.key, \.payload]
                let payloadRows = try context.fetch(descriptor)
                selectedPayloads = Dictionary(payloadRows.map { ($0.key, $0.payload) }, uniquingKeysWith: { first, _ in first })
            }
        }
        let decoder = JSONDecoder()
        for row in validRows {
            try Task.checkCancellation()
            let payload = needsAllPayloads ? row.payload : selectedPayloads[row.key]
            let entry = try payload.map { try decoder.decode(CompletedExerciseHistoryEntry.self, from: $0) }
            ingest(row.catalogExerciseUUID, date: row.completedAt, entry: entry)
        }
        for (exercise, entry) in entries { ingest(exercise, date: entry.completedAt, entry: entry) }
        for key in history.keys { history[key]?.sort { $0.completedAt > $1.completedAt } }
        var countsByWeek: [Date: Int] = [:]
        var countsByDay: [Date: Int] = [:]
        for session in sessions {
            let date = session.endedAt ?? session.startedAt
            countsByWeek[weekStart(date), default: 0] += 1
            countsByDay[calendar.startOfDay(for: date), default: 0] += 1
        }
        return MetricsSnapshotCache(
            completedSessionCount: sessions.count, bestPRByExercise: best, bestBodyweightByExercise: bodyweight,
            countsByWeek: countsByWeek, countsByDay: countsByDay, muscleScoresByWeek: muscles,
            exerciseFrequencyByUUID: frequency, exerciseHistoryByUUID: history,
            totalDurationSeconds: sessions.reduce(0) { $0 + max(0, $1.durationSeconds) },
            totalPRHits: sessions.reduce(0) { $0 + max(0, $1.prHitsCount) },
            firstWorkoutDate: sessions.map { $0.endedAt ?? $0.startedAt }.min()
        )
    }

    private func weekStart(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)) ?? date
    }
}
