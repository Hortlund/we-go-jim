import SwiftUI

nonisolated struct ProfileCoachPresentation: Equatable, Sendable {
    let snapshot: WeeklyCoachInsightSnapshot
    let measuredRecap: CoachNarrativeSummary

    var periodDates: String { displayDates(for: snapshot.period) }

    var baselineDates: String? {
        snapshot.baselinePeriod.map(displayDates(for:))
    }

    var workoutCountTitle: String {
        if snapshot.completedWorkoutCount == 1 {
            return String(localized: "1 strength workout logged")
        }
        return String(localized: "\(snapshot.completedWorkoutCount) strength workouts logged")
    }

    var previewDetail: String? {
        guard snapshot.completedWorkoutCount > 0 else { return nil }
        guard snapshot.fallbackSummary.isEmpty else { return String(localized: "Building your baseline") }
        if let signal = snapshot.topRisingSignals.first { return signal.summary }
        guard let change = snapshot.totalVolumeDelta else { return nil }
        if change == 0 { return String(localized: "Lifting volume matched your usual amount") }
        let amount = (abs(change) / 100).formatted(.percent.precision(.fractionLength(0...1)))
        return change > 0
            ? String(localized: "\(amount) more lifting volume than usual")
            : String(localized: "\(amount) less lifting volume than usual")
    }

    private func displayDates(for period: DateInterval) -> String {
        let lastDay = snapshot.calendar.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        let formatter = DateIntervalFormatter()
        formatter.calendar = snapshot.calendar
        formatter.timeZone = snapshot.calendar.timeZone
        formatter.dateTemplate = snapshot.calendar.isDate(period.start, equalTo: lastDay, toGranularity: .year)
            ? "MMMd" : "yMMMd"
        return formatter.string(from: period.start, to: max(period.start, lastDay))
    }
}

struct ProfileCoachBriefWidgetView: View {
    let presentation: ProfileCoachPresentation
    let openAnalysis: () -> Void

    var body: some View {
        Button(action: openAnalysis) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(WGJTheme.accentCyan)
                        .padding(9)
                        .background(WGJTheme.accentCyan.opacity(0.12), in: RoundedRectangle(cornerRadius: WGJRadius.control))
                        .accessibilityHidden(true)

                    WGJSectionHeader("Coach Brief", subtitle: "Last 7 days")
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WGJTheme.textSecondary)
                        .padding(.top, 5)
                        .accessibilityHidden(true)
                }

                Divider()

                Text(presentation.workoutCountTitle)
                    .font(.headline)
                    .foregroundStyle(WGJTheme.textPrimary)

                if let detail = presentation.previewDetail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .wgjCardContainer()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the training recap and comparison")
        .accessibilityIdentifier("profile-coach-brief-widget-button")
    }
}
