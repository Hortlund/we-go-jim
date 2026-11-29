import SwiftUI

struct ProfileCoachAnalysisSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    let presentation: ProfileCoachPresentation
    let followUpSummaries: [CoachFollowUpKind: CoachNarrativeSummary]
    let loadingKinds: Set<CoachFollowUpKind>
    let refreshRecap: (WeeklyCoachInsightSnapshot) async throws -> CoachNarrativeSummary
    let runFollowUp: (CoachFollowUpKind) -> Void

    @State private var selectedFollowUp: CoachFollowUpKind?
    @State private var loadedRecap: (revisionKey: String, summary: CoachNarrativeSummary)?

    private var snapshot: WeeklyCoachInsightSnapshot { presentation.snapshot }

    private var recapSummary: CoachNarrativeSummary {
        if let loadedRecap, loadedRecap.revisionKey == snapshot.revisionKey { return loadedRecap.summary }
        return presentation.measuredRecap
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    periodHeader
                    metrics
                    recap
                    if snapshot.fallbackSummary.isEmpty {
                        exerciseBreakdown
                        if !snapshot.followUpKinds.isEmpty {
                            followUps
                        }
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("profile-coach-analysis-sheet")
            .navigationTitle("Coach Brief")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("profile-coach-analysis-done")
                }
            }
            .wgjScreenBackground()
            .wgjNavigationChrome()
            .onChange(of: snapshot.revisionKey) { selectedFollowUp = nil }
        }
        .task(id: scenePhase == .active ? snapshot.revisionKey : nil) {
            guard scenePhase == .active else { return }
            let snapshot = snapshot
            guard let summary = try? await refreshRecap(snapshot), !Task.isCancelled else { return }
            loadedRecap = (snapshot.revisionKey, summary)
        }
    }

    private var periodHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(presentation.periodDates, systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WGJTheme.accentCyan)

            Text("Last 7 days")
                .font(.largeTitle.bold())
                .foregroundStyle(WGJTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            if let dates = presentation.baselineDates {
                Text("Baseline · \(dates)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WGJTheme.textPrimary)
                Text(snapshot.baselineWeekCount == 1
                     ? String(localized: "1 earlier seven-day period with workouts")
                     : String(localized: "\(snapshot.baselineWeekCount) earlier seven-day periods with workouts"))
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)
            }
        }
        .accessibilityIdentifier("profile-coach-period")
    }

    private var metrics: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            metric("Strength workouts", value: snapshot.completedWorkoutCount.formatted(),
                   detail: snapshot.baselineAverageWorkoutCount.map { average in
                       let count = average.formatted(.number.precision(.fractionLength(0...1)))
                       return String(localized: "\(count) on average")
                   } ?? String(localized: "With logged strength sets"), icon: "checkmark.circle")
            if let volume = snapshot.totalVolumeDelta {
                metric("Lifting volume", value: formattedDelta(volume),
                       detail: String(localized: "Compared with your baseline"), icon: "chart.bar")
            }
        }
    }

    private var recap: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Training recap", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(WGJTheme.accentCyan)
                .accessibilityAddTraits(.isHeader)

            let summary = recapSummary
            if summary.availabilityMode == .generated {
                Text(summary.headline)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(WGJTheme.textPrimary)
            }

            Text(summary.body)
                .font(.body)
                .foregroundStyle(WGJTheme.textPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wgjCardContainer()
    }

    private var exerciseBreakdown: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Exercise breakdown")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WGJTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            if snapshot.topRisingSignals.isEmpty && snapshot.topWatchSignals.isEmpty {
                Text("There were no changes to show for exercises logged in both periods.")
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)
            } else {
                Text("Average work per session, using weight × reps for weighted lifts and reps for bodyweight lifts.")
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)

                signalGroup("More work", icon: "arrow.up", signals: snapshot.topRisingSignals, tint: WGJTheme.success)
                signalGroup("Less work", icon: "arrow.down", signals: snapshot.topWatchSignals, tint: WGJTheme.accentCyan)
            }
        }
        .accessibilityIdentifier("profile-coach-exercise-breakdown")
    }

    @ViewBuilder
    private func signalGroup(_ title: LocalizedStringKey, icon: String, signals: [WeeklyCoachSignal], tint: Color) -> some View {
        if !signals.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .accessibilityAddTraits(.isHeader)

                ForEach(signals) { signal in
                    Divider().accessibilityHidden(true)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(signal.exerciseName)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            signalValue(signal, tint: tint)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(signal.exerciseName)
                            signalValue(signal, tint: tint)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textPrimary)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .wgjCardContainer()
        }
    }

    private var followUps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask Coach")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WGJTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(snapshot.followUpKinds, id: \.self) { kind in
                    if kind != snapshot.followUpKinds.first { Divider() }
                    followUp(kind)
                }
            }
            .padding(.horizontal, 14)
            .wgjCardContainer()
        }
    }

    private func followUp(_ kind: CoachFollowUpKind) -> some View {
        let isExpanded = selectedFollowUp == kind
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                selectedFollowUp = isExpanded ? nil : kind
                if !isExpanded { runFollowUp(kind) }
            } label: {
                HStack(spacing: 10) {
                    Text(kind.buttonTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WGJTheme.textPrimary)
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WGJTheme.textSecondary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? String(localized: "Expanded") : String(localized: "Collapsed"))
            .accessibilityIdentifier("profile-coach-follow-up-\(kind.rawValue)")

            if isExpanded {
                Group {
                    if loadingKinds.contains(kind) {
                        ProgressView("Reviewing your workouts…")
                    } else if let summary = followUpSummaries[kind] {
                        Text(summary.body)
                            .accessibilityIdentifier("profile-coach-follow-up-answer")
                    } else {
                        Button("Try again") { runFollowUp(kind) }
                    }
                }
                .font(.subheadline)
                .foregroundStyle(WGJTheme.textSecondary)
                .padding(.bottom, 14)
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, value: String, detail: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WGJTheme.accentCyan)
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(WGJTheme.textPrimary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(WGJTheme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wgjCardContainer()
        .accessibilityElement(children: .combine)
    }

    private func signalValue(_ signal: WeeklyCoachSignal, tint: Color) -> some View {
        Text(formattedDelta(signal.deltaPercentage))
            .fontWeight(.semibold)
            .monospacedDigit()
            .foregroundStyle(tint)
    }

    private func formattedDelta(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
    }
}

private extension CoachFollowUpKind {
    var buttonTitle: LocalizedStringKey {
        switch self {
        case .whatImproved: return "Where did I do more?"
        case .whyFlat: return "Where did I do less?"
        case .whatChanged: return "How does it compare?"
        }
    }
}
