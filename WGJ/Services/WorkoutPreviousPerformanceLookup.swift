import Foundation
import SwiftData

nonisolated enum ActiveWorkoutPreviousPerformanceLoader {
    static func load(
        container: ModelContainer,
        batch: ActiveWorkoutPreviousPerformanceBatch
    ) throws -> [UUID: WorkoutPreviousPerformanceResolution] {
        try Task.checkCancellation()
        // The caller runs this read outside the store actor used for workout writes and rotation.
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return try WGJPerformance.measure("active-workout.previous-performance") {
            try WorkoutPreviousPerformanceLookup(modelContext: context).load(
                requests: batch.requests, templateID: batch.templateID,
                before: batch.startedAt, excludingSessionID: batch.sessionID
            )
        }
    }
}

nonisolated struct ActiveWorkoutPreviousPerformanceBatch: Sendable {
    let sessionID: UUID
    let templateID: UUID?
    let startedAt: Date
    let requests: [WorkoutPreviousPerformanceRequest]

    init(session: ActiveWorkoutRuntimeSession, requests: [WorkoutPreviousPerformanceRequest]) {
        sessionID = session.id
        templateID = session.templateID
        startedAt = session.startedAt
        self.requests = requests
    }

    func matchingResolutions(
        _ resolutions: [UUID: WorkoutPreviousPerformanceResolution],
        in session: ActiveWorkoutRuntimeSession
    ) -> [UUID: WorkoutPreviousPerformanceResolution] {
        guard session.id == sessionID, session.templateID == templateID, session.startedAt == startedAt else {
            return [:]
        }
        let requestsByID = Dictionary(requests.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var matching: [UUID: WorkoutPreviousPerformanceResolution] = [:]
        for exercise in session.exercises {
            guard let request = requestsByID[exercise.id],
                  request.catalogExerciseUUID == exercise.catalogExerciseUUID,
                  request.templateExerciseID == exercise.templateExerciseID else { continue }
            matching[exercise.id] = resolutions[exercise.id]
        }
        return matching
    }
}

nonisolated struct WorkoutPreviousPerformanceRequest: Sendable {
    let id: UUID
    let catalogExerciseUUID: String
    let templateExerciseID: UUID?
    let drafts: [WorkoutSessionSetDraft]
}

nonisolated struct WorkoutPreviousWorkoutSource: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let date: Date
    let sets: [Int: WorkoutPreviousSetSnapshot]
}

/// Immutable history retained for remapping after local set-layout edits, without another fetch.
nonisolated struct WorkoutPreviousPerformanceHistory: Equatable, Sendable {
    struct Sets: Equatable, Sendable {
        let warmups: [Int: WorkoutPreviousSetSnapshot]
        let working: [Int: WorkoutPreviousSetSnapshot]

        func matching(_ warmupFlags: [Bool]) -> [Int: WorkoutPreviousSetSnapshot] {
            var warmupIndex = 0
            var workingIndex = 0
            var result: [Int: WorkoutPreviousSetSnapshot] = [:]
            for (index, isWarmup) in warmupFlags.enumerated() {
                result[index] = isWarmup ? warmups[warmupIndex] : working[workingIndex]
                if isWarmup { warmupIndex += 1 } else { workingIndex += 1 }
            }
            return result
        }
    }

    struct Session: Equatable, Sendable {
        let id: UUID
        let name: String
        let date: Date
        let isPrimary: Bool
        let candidates: [Sets]
    }

    let initialWarmupFlags: [Bool]
    let usesTemplate: Bool
    let sessions: [Session]

    func resolve(warmupFlags: [Bool]) -> WorkoutPreviousPerformanceResolution {
        var previous: [Int: WorkoutPreviousSetSnapshot] = [:]
        var alternate: WorkoutPreviousWorkoutSource?
        for session in sessions {
            for candidate in session.candidates {
                let map = candidate.matching(warmupFlags)
                guard !map.isEmpty else { continue }
                if session.isPrimary {
                    previous.merge(map) { current, _ in current }
                } else if alternate == nil {
                    alternate = WorkoutPreviousWorkoutSource(id: session.id, name: session.name,
                        date: session.date, sets: map)
                }
                break
            }
            if previous.count == warmupFlags.count { break }
        }
        return previous.isEmpty && usesTemplate ? .noTemplateHistory(alternate) : .resolved(previous)
    }
}

/// Reads canonical completed sets. Empty sessions and unfinished sets cannot erase a reference.
nonisolated struct WorkoutPreviousPerformanceLookup {
    let modelContext: ModelContext

    private struct ExerciseSlot: Hashable {
        let catalogID: String
        let templateExerciseID: UUID?
    }

    func load(requests: [WorkoutPreviousPerformanceRequest], templateID: UUID?, before date: Date,
              excludingSessionID: UUID) throws -> [UUID: WorkoutPreviousPerformanceResolution] {
        guard !requests.isEmpty else { return [:] }
        try Task.checkCancellation()
        let catalogIDs = Array(Set(requests.map(\.catalogExerciseUUID)))
        let descriptor = FetchDescriptor<WorkoutSessionExercise>(
            predicate: #Predicate { catalogIDs.contains($0.catalogExerciseUUID) }
        )
        let catalogMatches = try modelContext.fetch(descriptor)
        let sessions = try completedSessions(
            matching: Set(catalogMatches.map(\.sessionID)), before: date, excluding: excludingSessionID
        )
        let visibleSessionIDs = Set(sessions.map(\.id))
        let exercises = catalogMatches.filter { visibleSessionIDs.contains($0.sessionID) }
        let exercisesBySession = Dictionary(grouping: exercises, by: \.sessionID)
        let repository = WorkoutSessionRepository(modelContext: modelContext)
        let setsByExercise = Dictionary(
            grouping: try repository.sessionSets(sessionExerciseIDs: Set(exercises.map(\.id))),
            by: \.sessionExerciseID
        )
        let snapshotsByExercise = try setsByExercise.mapValues { sets in
            try Task.checkCancellation()
            return Self.snapshots(orderedSets: sets)
        }
        var matchesByCatalogID: [String: [(session: WorkoutSession, candidates: [WorkoutSessionExercise])]] = [:]
        for session in sessions {
            try Task.checkCancellation()
            let byCatalogID = Dictionary(grouping: exercisesBySession[session.id, default: []], by: \.catalogExerciseUUID)
            for (catalogID, candidates) in byCatalogID {
                let ordered = candidates.sorted { lhs, rhs in
                    if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                matchesByCatalogID[catalogID, default: []].append((session, ordered))
            }
        }

        var historyBySlot: [ExerciseSlot: [WorkoutPreviousPerformanceHistory.Session]] = [:]
        var result: [UUID: WorkoutPreviousPerformanceResolution] = [:]
        for request in requests {
            try Task.checkCancellation()
            let slot = ExerciseSlot(catalogID: request.catalogExerciseUUID, templateExerciseID: request.templateExerciseID)
            if historyBySlot[slot] == nil {
                historyBySlot[slot] = try matchesByCatalogID[slot.catalogID, default: []].compactMap { session, candidates in
                    try Task.checkCancellation()
                    // A repeated exercise keeps its own slot when that slot exists in the workout.
                    let exactSlot = slot.templateExerciseID.map { id in candidates.filter { $0.templateExerciseID == id } } ?? []
                    let matched = exactSlot.isEmpty ? candidates : exactSlot
                    let snapshots = matched.compactMap { snapshotsByExercise[$0.id] }
                        .filter { !$0.warmups.isEmpty || !$0.working.isEmpty }
                    guard !snapshots.isEmpty else { return nil }
                    return .init(id: session.id, name: session.name, date: session.endedAt ?? session.startedAt,
                        isPrimary: templateID == nil || session.templateID == templateID, candidates: snapshots)
                }
            }
            let history = WorkoutPreviousPerformanceHistory(initialWarmupFlags: request.drafts.map(\.isWarmup),
                usesTemplate: templateID != nil, sessions: historyBySlot[slot, default: []])
            result[request.id] = .remappable(history.resolve(warmupFlags: history.initialWarmupFlags), history)
        }
        return result
    }

    private func completedSessions(matching sessionIDs: Set<UUID>, before date: Date, excluding sessionID: UUID) throws -> [WorkoutSession] {
        guard !sessionIDs.isEmpty else { return [] }
        try Task.checkCancellation()
        let ids = Array(sessionIDs)
        let completed = WorkoutSessionStatus.completed.rawValue
        var descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate {
            ids.contains($0.id) && $0.id != sessionID && $0.statusRaw == completed && $0.archivedAt == nil
                && ($0.endedAt ?? $0.startedAt) < date
        })
        descriptor.propertiesToFetch = [\.id, \.name, \.templateID, \.startedAt, \.endedAt]
        return try WorkoutSessionRepository.orderedByDisplayedCompletionDate(modelContext.fetch(descriptor))
    }

    /// Keep ordinal gaps and every historical row, including rows added to the draft later.
    private static func snapshots(orderedSets: [WorkoutSessionSet]) -> WorkoutPreviousPerformanceHistory.Sets {
        var warmups: [Int: WorkoutPreviousSetSnapshot] = [:]
        var working: [Int: WorkoutPreviousSetSnapshot] = [:]
        var warmupIndex = 0
        var workingIndex = 0
        for set in orderedSets {
            let ordinal = set.isWarmup ? warmupIndex : workingIndex
            if set.isWarmup { warmupIndex += 1 } else { workingIndex += 1 }
            guard set.isCompleted, let reps = set.actualReps, reps > 0 else { continue }
            let load = WorkoutLoggedLoadNormalization.resolved(actualWeight: set.actualWeight,
                actualLoadUnit: set.actualLoadUnit, targetLoadUnit: set.targetLoadUnit)
            let snapshot = WorkoutPreviousSetSnapshot(reps: reps, weight: load.weight, unit: load.unit)
            if set.isWarmup { warmups[ordinal] = snapshot } else { working[ordinal] = snapshot }
        }
        return .init(warmups: warmups, working: working)
    }
}
