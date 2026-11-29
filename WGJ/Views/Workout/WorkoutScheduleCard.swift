import SwiftUI

struct WorkoutScheduleCard: View {
    let schedule: WorkoutSchedule
    let nextTemplate: StartWorkoutTemplateRowSnapshot?
    let followingTemplate: StartWorkoutTemplateRowSnapshot?
    let start: (UUID) -> Void
    let manage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "repeat")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WGJTheme.accentCyan)
                    .frame(width: 36, height: 36)
                    .background(WGJTheme.accentCyan.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Next Up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WGJTheme.accentCyan)
                        .accessibilityAddTraits(.isHeader)
                    Text(schedule.name)
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                if let nextTemplate {
                    Text(nextTemplate.name)
                        .font(.title2.bold())
                        .foregroundStyle(WGJTheme.textPrimary)
                        .accessibilityIdentifier("workout-schedule-next-name")
                    if let index = schedule.nextIndex {
                        Text("Day \(index + 1) of \(schedule.steps.count)")
                            .font(.subheadline)
                            .foregroundStyle(WGJTheme.textSecondary)
                            .accessibilityIdentifier("workout-schedule-next-position")
                    }
                } else {
                    Text("Template unavailable")
                        .font(.title3.bold())
                        .foregroundStyle(WGJTheme.textPrimary)
                    Text(schedule.steps.count > 1
                        ? "Replace or skip this step in your schedule."
                        : "Replace the template or remove the schedule.")
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let followingTemplate {
                Label("Then \(followingTemplate.name)", systemImage: "arrow.turn.down.right")
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
        }
        .padding(16)
        .wgjCardContainer(strong: true)
    }

    @ViewBuilder private var actions: some View {
        if let nextTemplate {
            Button {
                start(nextTemplate.id)
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .buttonStyle(WGJCompactPrimaryButtonStyle())
            .accessibilityLabel("Start \(nextTemplate.name)")
            .accessibilityIdentifier("workout-schedule-start")
        }

        Button(action: manage) {
            Label("View Schedule", systemImage: "list.bullet")
        }
        .buttonStyle(WGJCompactGhostButtonStyle())
        .accessibilityIdentifier("workout-schedule-manage")
    }
}
