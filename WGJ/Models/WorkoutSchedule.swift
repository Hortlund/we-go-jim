import Foundation
import SwiftData

nonisolated struct WorkoutScheduleStep: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var templateID: UUID

    init(id: UUID = UUID(), templateID: UUID) {
        self.id = id
        self.templateID = templateID
    }
}

nonisolated struct WorkoutSchedule: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var steps: [WorkoutScheduleStep]
    var nextStepID: UUID
    // Unique for each visit to a step, including the next lap through a one-step loop.
    var turnID: UUID

    var nextIndex: Int? { steps.firstIndex { $0.id == nextStepID } }
    var nextStep: WorkoutScheduleStep? { nextIndex.map { steps[$0] } }
    var followingStep: WorkoutScheduleStep? { nextIndex.map { steps[($0 + 1) % steps.count] } }

    mutating func advance() {
        guard let followingStep else { return }
        nextStepID = followingStep.id
        turnID = UUID()
    }

    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Set(steps.map(\.id)).count == steps.count,
              nextIndex != nil else { throw WorkoutScheduleError.invalidSchedule }
    }
}

@Model
nonisolated final class WorkoutScheduleRecord {
    var data: Data = Data()

    init(data: Data) { self.data = data }
}

nonisolated enum WorkoutScheduleError: LocalizedError {
    case invalidSchedule
    case templateUnavailable
    case scheduleChanged

    var errorDescription: String? {
        switch self {
        case .invalidSchedule: String(localized: "Give your schedule a name and add at least one template.")
        case .templateUnavailable: String(localized: "This template is unavailable. Choose another template for this step.")
        case .scheduleChanged: String(localized: "Your schedule changed. Check what’s next and try again.")
        }
    }
}
