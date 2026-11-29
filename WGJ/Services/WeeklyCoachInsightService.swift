import Foundation
import SwiftData
import Synchronization

nonisolated final class WeeklyCoachInsightService {
    private static let baselineWindowCount = 6
    private static let daysPerPeriod = 7
    private static let maxSignalCount = 3

    private let calendar: Calendar
    private let modelContext: ModelContext
    private struct CacheKey: Hashable {
        let revision: HistoryRevision
        let calendar: Calendar
        let period: DateInterval
    }
    private static let snapshots = Mutex<[ObjectIdentifier: (CacheKey, WeeklyCoachInsightSnapshot)]>([:])

    init(modelContext: ModelContext, calendar: Calendar = .current) {
        self.calendar = calendar
        self.modelContext = modelContext
    }

    func weeklyInsightSnapshot(asOf referenceDate: Date = .now) throws -> WeeklyCoachInsightSnapshot {
        let today = calendar.startOfDay(for: referenceDate)
        let end = startOfDay(addingDays: 1, to: today) ?? referenceDate
        let start = startOfDay(addingDays: -(Self.daysPerPeriod - 1), to: today) ?? today
        let period = DateInterval(start: start, end: end)

        let key = CacheKey(revision: HistoryAnalyticsCache.shared.token(for: modelContext.container), calendar: calendar, period: period)
        if !modelContext.hasChanges, let cached = Self.snapshots.withLock({ $0[key.revision.containerID] }), cached.0 == key {
            return cached.1
        }
        let facts = try projectedFacts(for: period)
        let allFacts = facts.recent + facts.baseline.flatMap(\.facts)
        let assistanceIDs = try ExerciseLoadContextRepository.assistanceIDs(for: Set(allFacts.map(\.catalogExerciseUUID)), in: modelContext)
        let weightedIDs = Set(allFacts.filter { ($0.volumeKg ?? 0) > 0 }.map(\.catalogExerciseUUID))
        func bucket(for facts: [CompletedSetFact]) -> WeeklyCoachWeekBucket {
            facts.reduce(into: WeeklyCoachWeekBucket()) { bucket, fact in
                bucket.ingest(fact, usesAssistance: assistanceIDs.contains(fact.catalogExerciseUUID),
                              tracksVolume: weightedIDs.contains(fact.catalogExerciseUUID))
            }
        }
        let recent = bucket(for: facts.recent)
        let baselineWeeks = facts.baseline.map { bucket(for: $0.facts) }
        let baselineWeekCount = baselineWeeks.count
        let currentWorkoutCount = recent.sessionIDs.count
        let baselinePeriod = facts.baseline.last.flatMap { oldest in
            facts.baseline.first.map { DateInterval(start: oldest.period.start, end: $0.period.end) }
        }

        let fallbackSummary = fallbackSummary(workoutCount: currentWorkoutCount, baselineWeekCount: baselineWeekCount)
        let canCompare = fallbackSummary.isEmpty
        let baselineAverageWorkouts = canCompare
            ? Double(baselineWeeks.reduce(0) { $0 + $1.sessionIDs.count }) / Double(baselineWeekCount)
            : nil
        let baselineAverageVolume = canCompare
            ? baselineWeeks.map(\.totalVolume).reduce(0, +) / Double(baselineWeekCount)
            : 0
        let totalVolumeDelta = recent.totalVolume > 0 && baselineAverageVolume > 0
            ? percentageChange(current: recent.totalVolume, baseline: baselineAverageVolume)
            : nil

        let signals = canCompare ? buildSignals(current: recent, baselineWeeks: baselineWeeks) : []
        let topRisingSignals = Array(signals.filter { $0.deltaPercentage > 0 }.prefix(Self.maxSignalCount))
        let topWatchSignals = Array(
            signals
                .filter { $0.deltaPercentage < 0 }
                .sorted { lhs, rhs in
                    if lhs.deltaPercentage != rhs.deltaPercentage {
                        return lhs.deltaPercentage < rhs.deltaPercentage
                    }
                    if lhs.exerciseName != rhs.exerciseName {
                        return lhs.exerciseName.localizedStandardCompare(rhs.exerciseName) == .orderedAscending
                    }
                    return lhs.id < rhs.id
                }
                .prefix(Self.maxSignalCount)
        )
        var followUpKinds: [CoachFollowUpKind] = canCompare ? [.whatChanged] : []
        if (totalVolumeDelta ?? 0) > 0 || !topRisingSignals.isEmpty {
            followUpKinds.insert(.whatImproved, at: 0)
        }
        if (totalVolumeDelta ?? 0) < 0 || !topWatchSignals.isEmpty {
            followUpKinds.append(.whyFlat)
        }

        let snapshot = WeeklyCoachInsightSnapshot(
            period: period,
            calendar: calendar,
            baselinePeriod: baselinePeriod,
            revisionKey: revisionKey(
                period: period,
                baselinePeriod: baselinePeriod,
                baselineWeekCount: baselineWeekCount,
                completedWorkoutCount: currentWorkoutCount,
                totalVolumeDelta: totalVolumeDelta,
                baselineAverageWorkoutCount: baselineAverageWorkouts,
                topRisingSignals: topRisingSignals,
                topWatchSignals: topWatchSignals,
                fallbackSummary: fallbackSummary,
                followUpKinds: followUpKinds
            ),
            baselineWeekCount: baselineWeekCount,
            completedWorkoutCount: currentWorkoutCount,
            totalVolumeDelta: totalVolumeDelta,
            baselineAverageWorkoutCount: baselineAverageWorkouts,
            topRisingSignals: topRisingSignals,
            topWatchSignals: topWatchSignals,
            fallbackSummary: fallbackSummary,
            followUpKinds: followUpKinds
        )

        if !modelContext.hasChanges, HistoryAnalyticsCache.shared.token(for: modelContext.container) == key.revision {
            Self.snapshots.withLock {
                if $0.count >= 16 { $0.removeAll() }
                $0[key.revision.containerID] = (key, snapshot)
            }
        }
        return snapshot
    }

    /// Step back in seven-day periods aligned with the recap, skipping periods without logged sets.
    func projectedFacts(for period: DateInterval) throws -> (
        recent: [CompletedSetFact], baseline: [(period: DateInterval, facts: [CompletedSetFact])]
    ) {
        func facts(start: Date, end: Date) throws -> [CompletedSetFact] {
            try modelContext.fetch(FetchDescriptor<CompletedSetFact>(predicate: #Predicate {
                !$0.isWarmup && !$0.isArchived && $0.completedAt >= start && $0.completedAt < end
            }))
        }
        let recent = try facts(start: period.start, end: period.end)
        var baseline: [(period: DateInterval, facts: [CompletedSetFact])] = []
        var before = period.start
        for _ in 0..<Self.baselineWindowCount {
            try Task.checkCancellation()
            let cutoff = before
            var latest = FetchDescriptor<CompletedSetFact>(predicate: #Predicate {
                !$0.isWarmup && !$0.isArchived && $0.completedAt < cutoff
            }, sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
            latest.fetchLimit = 1
            latest.propertiesToFetch = [\.completedAt]
            guard let date = try modelContext.fetch(latest).first?.completedAt else { break }
            let daysBack = localDayIndex(for: cutoff) - localDayIndex(for: date)
            guard daysBack > 0 else { break }
            let skippedDays = ((daysBack - 1) / Self.daysPerPeriod) * Self.daysPerPeriod
            guard let end = startOfDay(addingDays: -skippedDays, to: cutoff),
                  let start = startOfDay(addingDays: -Self.daysPerPeriod, to: end) else { break }
            baseline.append((DateInterval(start: start, end: end), try facts(start: start, end: end)))
            before = start
        }
        return (recent, baseline)
    }

    private func startOfDay(addingDays days: Int, to date: Date) -> Date? {
        calendar.date(byAdding: .day, value: days, to: date).map(calendar.startOfDay(for:))
    }

    private func localDayIndex(for date: Date) -> Int {
        // Map the local date onto a fixed timeline so skipped or repeated
        // hours do not affect the distance between date labels.
        let offset = Double(calendar.timeZone.secondsFromGMT(for: date))
        let localTime = date.timeIntervalSince1970 + offset
        return Int((localTime / 86_400).rounded(.down))
    }

    private func buildSignals(
        current: WeeklyCoachWeekBucket,
        baselineWeeks: [WeeklyCoachWeekBucket]
    ) -> [WeeklyCoachSignal] {
        var signals: [WeeklyCoachSignal] = []
        signals.reserveCapacity(current.workByExercise.count)

        for (catalogExerciseUUID, recentWork) in current.workByExercise {
            let priorWork = baselineWeeks.compactMap { $0.workByExercise[catalogExerciseUUID] }
            let priorWorkoutCount = priorWork.reduce(0) { $0 + $1.sessionIDs.count }
            guard priorWorkoutCount > 0 else { continue }
            let currentEffort = recentWork.total / Double(recentWork.sessionIDs.count)
            let baselineEffort = priorWork.reduce(0) { $0 + $1.total } / Double(priorWorkoutCount)

            let deltaPercentage = percentageChange(current: currentEffort, baseline: baselineEffort)
            guard deltaPercentage != 0 else { continue }

            let exerciseName = recentWork.name
            let amount = (abs(deltaPercentage) / 100).formatted(.percent.precision(.fractionLength(0...1)))
            let summary = deltaPercentage > 0
                ? "You logged \(amount) more work per session for \(exerciseName)."
                : "You logged \(amount) less work per session for \(exerciseName)."

            signals.append(
                WeeklyCoachSignal(
                    id: catalogExerciseUUID,
                    catalogExerciseUUID: catalogExerciseUUID,
                    exerciseName: exerciseName,
                    deltaPercentage: deltaPercentage,
                    summary: summary
                )
            )
        }

        return signals.sorted { lhs, rhs in
            if lhs.deltaPercentage != rhs.deltaPercentage {
                return lhs.deltaPercentage > rhs.deltaPercentage
            }
            if lhs.exerciseName != rhs.exerciseName {
                return lhs.exerciseName.localizedStandardCompare(rhs.exerciseName) == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    private func fallbackSummary(workoutCount: Int, baselineWeekCount: Int) -> String {
        guard workoutCount > 0 else {
            return "No strength workouts were logged in the last 7 days."
        }
        guard baselineWeekCount == Self.baselineWindowCount else {
            return "Coach compares your training once you have six earlier seven-day periods with logged workouts."
        }
        return ""
    }

    private func revisionKey(
        period: DateInterval,
        baselinePeriod: DateInterval?,
        baselineWeekCount: Int,
        completedWorkoutCount: Int,
        totalVolumeDelta: Double?,
        baselineAverageWorkoutCount: Double?,
        topRisingSignals: [WeeklyCoachSignal],
        topWatchSignals: [WeeklyCoachSignal],
        fallbackSummary: String,
        followUpKinds: [CoachFollowUpKind]
    ) -> String {
        let payload = WeeklyCoachInsightRevisionPayload(
            period: period,
            baselinePeriod: baselinePeriod,
            baselineWeekCount: baselineWeekCount,
            completedWorkoutCount: completedWorkoutCount,
            totalVolumeDelta: totalVolumeDelta,
            baselineAverageWorkoutCount: baselineAverageWorkoutCount,
            risingSignals: topRisingSignals.map { WeeklyCoachInsightRevisionSignalPayload(signal: $0) },
            watchSignals: topWatchSignals.map { WeeklyCoachInsightRevisionSignalPayload(signal: $0) },
            fallbackSummary: fallbackSummary,
            followUpKinds: followUpKinds.map(\.rawValue)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970

        guard let data = try? encoder.encode(payload),
              let encoded = String(data: data, encoding: .utf8)
        else {
            return UUID().uuidString
        }

        return encoded
    }

    private func percentageChange(current: Double, baseline: Double) -> Double {
        (((current - baseline) / baseline) * 1_000).rounded() / 10
    }
}

nonisolated struct WeeklyCoachInsightRevisionPayload: Codable, Equatable, Sendable {
    let period: DateInterval
    let baselinePeriod: DateInterval?
    let baselineWeekCount: Int
    let completedWorkoutCount: Int
    let totalVolumeDelta: Double?
    let baselineAverageWorkoutCount: Double?
    let risingSignals: [WeeklyCoachInsightRevisionSignalPayload]
    let watchSignals: [WeeklyCoachInsightRevisionSignalPayload]
    let fallbackSummary: String
    let followUpKinds: [String]
}

nonisolated struct WeeklyCoachInsightRevisionSignalPayload: Codable, Equatable, Sendable {
    let id: String
    let catalogExerciseUUID: String
    let exerciseName: String
    let deltaPercentage: Double
    let summary: String

    init(signal: WeeklyCoachSignal) {
        self.id = signal.id
        self.catalogExerciseUUID = signal.catalogExerciseUUID
        self.exerciseName = signal.exerciseName
        self.deltaPercentage = signal.deltaPercentage
        self.summary = signal.summary
    }
}

private nonisolated struct WeeklyCoachWeekBucket: Equatable, Sendable {
    struct ExerciseWork: Equatable, Sendable {
        var total: Double = 0
        var sessionIDs: Set<UUID> = []
        var name: String
        var nameDate: Date
    }

    var sessionIDs: Set<UUID> = []
    var totalVolume: Double = 0
    var workByExercise: [String: ExerciseWork] = [:]

    mutating func ingest(_ fact: CompletedSetFact, usesAssistance: Bool, tracksVolume: Bool) {
        sessionIDs.insert(fact.sessionID)
        guard !usesAssistance else { return }

        if let volumeKg = fact.volumeKg {
            totalVolume += volumeKg
        }

        let effort = tracksVolume ? (fact.volumeKg ?? 0) : effort(for: fact)
        guard effort > 0 else { return }
        var work = workByExercise[fact.catalogExerciseUUID]
            ?? ExerciseWork(name: fact.exerciseNameSnapshot, nameDate: fact.completedAt)
        work.total += effort
        work.sessionIDs.insert(fact.sessionID)
        if fact.completedAt >= work.nameDate {
            work.nameDate = fact.completedAt
            work.name = fact.exerciseNameSnapshot
        }
        workByExercise[fact.catalogExerciseUUID] = work
    }

    private func effort(for fact: CompletedSetFact) -> Double {
        if let volumeKg = fact.volumeKg {
            return volumeKg
        }

        guard fact.loadUnit == .bodyweight, fact.reps > 0 else {
            return 0
        }

        return Double(fact.reps)
    }
}
