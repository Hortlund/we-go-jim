import Foundation
import SwiftData

nonisolated enum TrainingJourneyLoader {
    static func load(context: ModelContext, calendar: Calendar = .current, now: Date = .now) throws -> TrainingJourneySnapshot {
        let repository = WorkoutSessionRepository(modelContext: context)
        let sessions = try repository.completedSessions(includeArchived: false)
        let visible = Set(sessions.map(\.id))
        let activities = try repository.sessionCardioBlocks(sessionIDs: visible).filter(\.isCompleted)
        let bySession = Dictionary(grouping: activities, by: \.sessionID)
        let metrics = try DashboardMetricsRepository(context: context, calendar: calendar).snapshot(
            request: DashboardMetricsRequest(calendar: calendar, records: false, frequency: false,
                history: true, allMuscleWeeks: false), completedSessions: sessions)
        let exerciseIDs = Set(metrics.exerciseHistoryByUUID.keys)
        let added = try ExerciseLoadContextRepository.addedWeightIDs(for: exerciseIDs, in: context)
        let assisted = try ExerciseLoadContextRepository.assistanceIDs(for: exerciseIDs, in: context)
        let mappings = try WorkoutMuscleHeatmapBuilder.catalogMappings(modelContext: context,
            catalogExerciseUUIDs: exerciseIDs)
        let legMuscles: Set<Int> = [5, 6, 7, 9, 13]
        var completedBySession: [UUID: [JourneyCompletedExercise]] = [:]
        for (id, entries) in metrics.exerciseHistoryByUUID {
            try Task.checkCancellation()
            let isLeg = !(mappings[id]?.primaryMuscleIDs ?? []).isDisjoint(with: legMuscles)
            for entry in entries where entry.completedSetCount > 0 {
                completedBySession[entry.sessionID, default: []].append(
                    .init(id: id, name: entry.exerciseName, isLegExercise: isLeg))
            }
        }
        let workouts = sessions.map { session in
            let completedExercises = completedBySession[session.id, default: []]
            let cardio = bySession[session.id, default: []]
            return JourneyWorkout(id: session.id, name: session.name, date: session.endedAt ?? session.startedAt,
                durationSeconds: session.durationSeconds, hasStrength: !completedExercises.isEmpty, hasCardio: !cardio.isEmpty,
                activities: cardio.map(CardioPersonalRecordService.activity), completedExercises: completedExercises)
        }
        var exercises: [JourneyExercise] = []
        for (id, entries) in metrics.exerciseHistoryByUUID where !assisted.contains(id) {
            try Task.checkCancellation()
            guard let name = entries.first?.exerciseName else { continue }
            let weights = entries.compactMap { entry -> JourneyPerformance? in
                guard let value = entry.maxWeightInKilograms, entry.completedSetCount > 0 else { return nil }
                return .init(sessionID: entry.sessionID, date: entry.completedAt, value: value)
            }
            exercises.append(.init(id: "\(id)-weight", name: name, isReps: false,
                usesAddedWeight: added.contains(id), performances: weights))
            let reps = entries.compactMap { entry -> JourneyPerformance? in
                // Only explicitly bodyweight sets are comparable for rep records.
                // A missing resistance load is not evidence of a bodyweight set.
                guard let value = entry.bestBodyweightReps else { return nil }
                return .init(sessionID: entry.sessionID, date: entry.completedAt, value: Double(value))
            }
            exercises.append(.init(id: "\(id)-reps", name: name, isReps: true, usesAddedWeight: false, performances: reps))
        }
        try Task.checkCancellation()
        let profile = try ProfileRepository(modelContext: context).currentProfile()
        var snapshot = TrainingJourneyBuilder.build(workouts: workouts, exercises: exercises,
            distanceUnit: profile?.preferredDistanceUnit ?? .regionalDefault(locale: .current),
            loadUnit: profile?.preferredLoadUnit ?? .kg, calendar: calendar, now: now)
        snapshot.celebrationScope = profile?.id.uuidString ?? "local"
        return snapshot
    }
}
