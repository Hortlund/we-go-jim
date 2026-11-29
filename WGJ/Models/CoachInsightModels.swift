import Foundation

nonisolated enum CoachFollowUpKind: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case whatImproved
    case whyFlat
    case whatChanged
}

nonisolated enum CoachNarrativeAvailabilityMode: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case generated
    case fallback
}

nonisolated struct CoachNarrativeSummary: Equatable, Sendable {
    let headline: String
    let body: String
    let availabilityMode: CoachNarrativeAvailabilityMode
}

nonisolated struct WeeklyCoachSignal: Identifiable, Equatable, Sendable {
    let id: String
    let catalogExerciseUUID: String
    let exerciseName: String
    let deltaPercentage: Double
    let summary: String
}

nonisolated struct WeeklyCoachInsightSnapshot: Equatable, Sendable {
    let period: DateInterval
    let calendar: Calendar
    let baselinePeriod: DateInterval?
    let revisionKey: String
    let baselineWeekCount: Int
    let completedWorkoutCount: Int
    let totalVolumeDelta: Double?
    let baselineAverageWorkoutCount: Double?
    let topRisingSignals: [WeeklyCoachSignal]
    let topWatchSignals: [WeeklyCoachSignal]
    let fallbackSummary: String
    let followUpKinds: [CoachFollowUpKind]
}
