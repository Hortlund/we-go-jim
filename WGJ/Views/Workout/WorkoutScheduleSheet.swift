import SwiftUI

enum WorkoutScheduleSheetRoute: Identifiable {
    case create
    case manage

    var id: Self { self }
}

nonisolated enum WorkoutScheduleChange: Sendable {
    case save(id: UUID?, name: String, steps: [WorkoutScheduleStep], startingStepID: UUID?)
    case selectNext(scheduleID: UUID, stepID: UUID)
    case skip(turnID: UUID)
    case remove(scheduleID: UUID)
}

struct WorkoutScheduleSheet: View {
    let route: WorkoutScheduleSheetRoute
    let controller: StartWorkoutHomeController
    let applyChange: (WorkoutScheduleChange) async throws -> Void

    var body: some View {
        NavigationStack {
            switch route {
            case .create:
                WorkoutScheduleEditor(schedule: nil, controller: controller, applyChange: applyChange)
            case .manage:
                WorkoutScheduleDetails(controller: controller, applyChange: applyChange)
            }
        }
        .wgjSheetSurface()
    }
}

private struct WorkoutScheduleDetails: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let controller: StartWorkoutHomeController
    let applyChange: (WorkoutScheduleChange) async throws -> Void

    @State private var isSaving = false
    @State private var confirmRemoval = false
    @State private var errorMessage = ""
    @State private var showsError = false

    private var schedule: WorkoutSchedule? { controller.snapshot.workoutSchedule }

    var body: some View {
        List {
            if let schedule {
                Section {
                    ForEach(Array(schedule.steps.enumerated()), id: \.element.id) { index, step in
                        stepRow(schedule: schedule, step: step, index: index)
                    }
                } header: {
                    Text("Workout order")
                } footer: {
                    Text("Saving a workout started from this schedule advances to the next step. The last step loops back to the first.")
                }

                if schedule.steps.count > 1 {
                    Button {
                        submit(.skip(turnID: schedule.turnID))
                    } label: {
                        Label("Skip This Step", systemImage: "forward.end")
                    }
                    .accessibilityIdentifier("workout-schedule-skip")
                }

                Section {
                    NavigationLink {
                        WorkoutScheduleEditor(schedule: schedule, controller: controller, applyChange: applyChange)
                    } label: {
                        Label("Edit Schedule", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("workout-schedule-edit")

                    Button("Remove Schedule", role: .destructive) { confirmRemoval = true }
                }
            }
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .navigationTitle(schedule?.name ?? String(localized: "Workout Schedule"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .disabled(isSaving)
                    .accessibilityIdentifier("workout-schedule-done")
            }
        }
        .confirmationDialog("Remove this schedule?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            if let schedule {
                Button("Remove Schedule", role: .destructive) {
                    submit(.remove(scheduleID: schedule.id), dismissAfterSaving: true)
                }
            }
        }
        .alert("Couldn’t update schedule", isPresented: $showsError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private func stepRow(schedule: WorkoutSchedule, step: WorkoutScheduleStep, index: Int) -> some View {
        let template = controller.snapshot.templates.first { $0.id == step.templateID }
        let isNext = schedule.nextStepID == step.id
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(index + 1)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Day \(index + 1)")

                VStack(alignment: .leading, spacing: 4) {
                    Text(template?.name ?? String(localized: "Template unavailable"))
                        .font(.body.weight(isNext ? .semibold : .regular))
                    if isNext {
                        Label("Next Up", systemImage: "arrow.right.circle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WGJTheme.accentCyan)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isNext, let template {
                Button("Set as Next") {
                    submit(.selectNext(scheduleID: schedule.id, stepID: step.id))
                }
                .buttonStyle(.borderless)
                .font(.subheadline)
                .accessibilityLabel("Set \(template.name), day \(index + 1), as next")
                .accessibilityIdentifier("workout-schedule-set-next-\(index + 1)")
            }
        }
    }

    private func submit(_ change: WorkoutScheduleChange, dismissAfterSaving: Bool = false) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await applyChange(change)
                if dismissAfterSaving { dismiss() }
            } catch {
                errorMessage = error.localizedDescription
                showsError = true
            }
        }
    }
}

private struct WorkoutScheduleEditor: View {
    @Environment(\.dismiss) private var dismiss

    let schedule: WorkoutSchedule?
    let controller: StartWorkoutHomeController
    let applyChange: (WorkoutScheduleChange) async throws -> Void

    @State private var name: String
    @State private var steps: [WorkoutScheduleStep]
    @State private var startingStepID: UUID?
    @State private var editMode = EditMode.inactive
    @State private var picker: TemplatePickerRoute?
    @State private var isSaving = false
    @State private var errorMessage = ""
    @State private var showsError = false

    init(schedule: WorkoutSchedule?, controller: StartWorkoutHomeController, applyChange: @escaping (WorkoutScheduleChange) async throws -> Void) {
        self.schedule = schedule
        self.controller = controller
        self.applyChange = applyChange
        _name = State(initialValue: schedule?.name ?? String(localized: "My Schedule"))
        _steps = State(initialValue: schedule?.steps ?? [])
    }

    var body: some View {
        Form {
            Section("Schedule name") {
                TextField("Schedule name", text: $name)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("workout-schedule-name")
            }

            Section {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    editorRow(step: step, index: index)
                }
                .onMove { steps.move(fromOffsets: $0, toOffset: $1) }

                Button {
                    picker = .add
                } label: {
                    Label("Add Template", systemImage: "plus.circle")
                }
                .disabled(controller.snapshot.templates.isEmpty)
                .accessibilityIdentifier("workout-schedule-add-template")
            } header: {
                HStack {
                    Text("Workout order")
                    Spacer()
                    if steps.count > 1 {
                        Button(editMode.isEditing ? "Done Reordering" : "Reorder") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                        .accessibilityIdentifier("workout-schedule-reorder")
                    }
                }
            }

            if schedule == nil, steps.count > 1 {
                Section {
                    Picker("Start at", selection: $startingStepID) {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            Text("Day \(index + 1) · \(templateName(for: step))").tag(Optional(step.id))
                        }
                    }
                    .accessibilityIdentifier("workout-schedule-starting-step")
                }
            }
        }
        .environment(\.editMode, $editMode)
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .navigationTitle(schedule == nil ? "New Schedule" : "Edit Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if schedule == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(isSaving || steps.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("workout-schedule-save")
            }
        }
        .sheet(item: $picker) { route in
            WorkoutScheduleTemplatePicker(sections: controller.snapshot.sections) { templateID in
                switch route {
                case .add:
                    let step = WorkoutScheduleStep(templateID: templateID)
                    steps.append(step)
                    if startingStepID == nil { startingStepID = step.id }
                case let .replace(stepID):
                    if let index = steps.firstIndex(where: { $0.id == stepID }) {
                        steps[index].templateID = templateID
                    }
                }
            }
        }
        .alert("Couldn’t save schedule", isPresented: $showsError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private func editorRow(step: WorkoutScheduleStep, index: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("Day \(index + 1)")
            Text(templateName(for: step))
                .frame(maxWidth: .infinity, alignment: .leading)
            if !editMode.isEditing {
                Menu {
                    Button("Replace Template", systemImage: "arrow.left.arrow.right") {
                        picker = .replace(step.id)
                    }
                    .disabled(controller.snapshot.templates.isEmpty)
                    Button("Remove Step", systemImage: "trash", role: .destructive) {
                        steps.removeAll { $0.id == step.id }
                        if startingStepID == step.id { startingStepID = steps.first?.id }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .padding(.vertical, 4)
                }
                .accessibilityLabel("Options for day \(index + 1)")
            }
        }
    }

    private func templateName(for step: WorkoutScheduleStep) -> String {
        controller.snapshot.templates.first { $0.id == step.templateID }?.name ?? String(localized: "Template unavailable")
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await applyChange(.save(id: schedule?.id, name: name, steps: steps, startingStepID: startingStepID))
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showsError = true
            }
        }
    }
}

private enum TemplatePickerRoute: Identifiable, Hashable {
    case add
    case replace(UUID)

    var id: Self { self }
}

private struct WorkoutScheduleTemplatePicker: View {
    @Environment(\.dismiss) private var dismiss

    let sections: [StartWorkoutTemplateSection]
    let select: (UUID) -> Void

    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections) { section in
                    let matches = section.templates.filter { searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) }
                    if !matches.isEmpty {
                        Section(section.title) {
                            ForEach(matches) { template in
                                Button(template.name) {
                                    select(template.id)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Choose Template")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a template")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .wgjSheetSurface()
    }
}
