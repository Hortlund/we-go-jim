import Foundation
import SwiftData

nonisolated struct WorkoutScheduleRepository {
    let modelContext: ModelContext
    var boundaryEffects: UserDataBackupBoundaryEffects = .live

    func schedule() throws -> WorkoutSchedule? {
        guard let record = try record() else { return nil }
        let schedule = try JSONDecoder().decode(WorkoutSchedule.self, from: record.data)
        try schedule.validate()
        return schedule
    }

    func save(
        id: UUID?,
        name: String,
        steps: [WorkoutScheduleStep],
        startingStepID: UUID?
    ) throws -> WorkoutSchedule {
        let current = try schedule()
        guard current?.id == id else { throw WorkoutScheduleError.scheduleChanged }
        let previousSteps = Dictionary(uniqueKeysWithValues: (current?.steps ?? []).map { ($0.id, $0) })
        let templates = TemplateRepository(modelContext: modelContext)
        for step in steps where previousSteps[step.id]?.templateID != step.templateID {
            guard try templates.template(id: step.templateID) != nil else { throw WorkoutScheduleError.templateUnavailable }
        }
        guard let first = steps.first else { throw WorkoutScheduleError.invalidSchedule }
        let nextStep: WorkoutScheduleStep
        if let current, let nextIndex = current.nextIndex {
            let rotated = current.steps[nextIndex...] + current.steps[..<nextIndex]
            let stepsByID = Dictionary(steps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            nextStep = rotated.lazy.compactMap { stepsByID[$0.id] }.first ?? first
        } else {
            nextStep = steps.first { $0.id == startingStepID } ?? first
        }

        let updated = WorkoutSchedule(
            id: current?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            steps: steps,
            nextStepID: nextStep.id,
            turnID: current?.nextStep == nextStep ? current?.turnID ?? UUID() : UUID()
        )
        if updated != current { try saveAtBoundary(updated) }
        return updated
    }

    func selectNext(scheduleID: UUID, stepID: UUID) throws -> WorkoutSchedule {
        guard var schedule = try schedule(), schedule.id == scheduleID,
              let step = schedule.steps.first(where: { $0.id == stepID }) else { throw WorkoutScheduleError.scheduleChanged }
        guard try TemplateRepository(modelContext: modelContext).template(id: step.templateID) != nil else {
            throw WorkoutScheduleError.templateUnavailable
        }
        if schedule.nextStepID != stepID {
            schedule.nextStepID = stepID
            schedule.turnID = UUID()
            try saveAtBoundary(schedule)
        }
        return schedule
    }

    func skip(turnID: UUID) throws -> WorkoutSchedule {
        guard var schedule = try schedule(), schedule.turnID == turnID else {
            throw WorkoutScheduleError.scheduleChanged
        }
        schedule.advance()
        try saveAtBoundary(schedule)
        return schedule
    }

    func remove(scheduleID: UUID) throws {
        guard try schedule()?.id == scheduleID, let record = try record() else { throw WorkoutScheduleError.scheduleChanged }
        modelContext.delete(record)
        try modelContext.saveWithRecoveryProtection()
        boundaryEffects.scheduleBackup(modelContext.container, .workoutScheduleSaved)
    }

    func validateStart(turnID: UUID, templateID: UUID) throws {
        guard let schedule = try schedule(), schedule.turnID == turnID,
              schedule.nextStep?.templateID == templateID else { throw WorkoutScheduleError.scheduleChanged }
    }

    /// Staged in the completed workout's ModelContext, before its protected save.
    func advanceAfterCompletion(turnID: UUID, templateID: UUID) throws -> WorkoutSchedule? {
        guard var schedule = try schedule(), schedule.turnID == turnID,
              schedule.nextStep?.templateID == templateID else { return nil }
        schedule.advance()
        try stage(schedule)
        return schedule
    }

    func stage(_ schedule: WorkoutSchedule) throws {
        try schedule.validate()
        let data = try JSONEncoder().encode(schedule)
        if let record = try record() {
            record.data = data
        } else {
            modelContext.insert(WorkoutScheduleRecord(data: data))
        }
    }

    private func saveAtBoundary(_ schedule: WorkoutSchedule) throws {
        try stage(schedule)
        try modelContext.saveWithRecoveryProtection()
        boundaryEffects.scheduleBackup(modelContext.container, .workoutScheduleSaved)
    }

    private func record() throws -> WorkoutScheduleRecord? {
        var descriptor = FetchDescriptor<WorkoutScheduleRecord>()
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
