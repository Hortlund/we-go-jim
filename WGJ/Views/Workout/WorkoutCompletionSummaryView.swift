import SwiftData
import SwiftUI
import UIKit

nonisolated enum WorkoutCompletionCelebrationVariant: Equatable, Sendable {
    case standard
    case personalRecord

    static func make(hasPersonalRecords: Bool) -> Self {
        hasPersonalRecords ? .personalRecord : .standard
    }
}

nonisolated enum WorkoutCompletionConfettiColorRole: Equatable, Sendable {
    case blue
    case gold
    case success
    case cyan
    case purple
    case warning
}

nonisolated enum WorkoutCompletionConfettiOrigin {
    static func tapOrigin(locationInGlobalSpace location: CGPoint, heroFrame: CGRect) -> CGPoint {
        location
    }

    static func overlayOrigin(
        locationInGlobalSpace location: CGPoint,
        overlayFrameInGlobalSpace: CGRect
    ) -> CGPoint {
        guard !overlayFrameInGlobalSpace.isEmpty else { return location }

        return CGPoint(
            x: location.x - overlayFrameInGlobalSpace.minX,
            y: location.y - overlayFrameInGlobalSpace.minY
        )
    }
}

nonisolated enum WorkoutCompletionConfettiLaunchOrigin: Equatable, Sendable {
    case overlayCenter
    case global(CGPoint)

    func resolvedPoint(
        overlaySize: CGSize,
        overlayFrameInGlobalSpace: CGRect
    ) -> CGPoint {
        switch self {
        case .overlayCenter:
            return CGPoint(x: overlaySize.width / 2, y: overlaySize.height / 2)
        case .global(let point):
            return WorkoutCompletionConfettiOrigin.overlayOrigin(
                locationInGlobalSpace: point,
                overlayFrameInGlobalSpace: overlayFrameInGlobalSpace
            )
        }
    }
}

nonisolated enum WorkoutCompletionConfettiIntensity {
    case completedWorkout
    case manualTap
}

nonisolated enum WorkoutCompletionConfettiBurstRole: Equatable, Sendable {
    case centralThrow
}

nonisolated struct WorkoutCompletionConfettiBurstDescriptor: Equatable, Sendable {
    let origin: WorkoutCompletionConfettiLaunchOrigin
    let role: WorkoutCompletionConfettiBurstRole
    let pieceCount: Int
    let delay: Double
    let variant: WorkoutCompletionCelebrationVariant
}

nonisolated struct WorkoutCompletionCelebrationPresentation: Equatable, Sendable {
    let showsConfetti: Bool
    let initialHeroScale: CGFloat
    let initialIconScale: CGFloat
    let peakIconScale: CGFloat
    let peakGlowOpacity: Double
    let settledGlowOpacity: Double

    static func make(
        variant: WorkoutCompletionCelebrationVariant,
        reduceMotion: Bool
    ) -> Self {
        if reduceMotion {
            let glow = variant == .personalRecord ? 0.18 : 0.12
            return Self(
                showsConfetti: false,
                initialHeroScale: 1,
                initialIconScale: 1,
                peakIconScale: 1,
                peakGlowOpacity: glow,
                settledGlowOpacity: glow
            )
        }

        return Self(
            showsConfetti: true,
            initialHeroScale: 0.96,
            initialIconScale: variant == .personalRecord ? 0.74 : 0.84,
            peakIconScale: variant == .personalRecord ? 1.18 : 1.08,
            peakGlowOpacity: variant == .personalRecord ? 0.46 : 0.30,
            settledGlowOpacity: variant == .personalRecord ? 0.18 : 0.12
        )
    }
}

nonisolated enum WorkoutCompletionCelebrationPhase: Equatable, Sendable {
    case prepared
    case peak
    case settled

    static func startingPhase(reduceMotion: Bool) -> Self {
        reduceMotion ? .settled : .peak
    }

    func heroScale(using presentation: WorkoutCompletionCelebrationPresentation) -> CGFloat {
        self == .prepared ? presentation.initialHeroScale : 1
    }

    func iconScale(using presentation: WorkoutCompletionCelebrationPresentation) -> CGFloat {
        switch self {
        case .prepared:
            return presentation.initialIconScale
        case .peak:
            return presentation.peakIconScale
        case .settled:
            return 1
        }
    }

    func glowOpacity(using presentation: WorkoutCompletionCelebrationPresentation) -> Double {
        switch self {
        case .prepared:
            return 0
        case .peak:
            return presentation.peakGlowOpacity
        case .settled:
            return presentation.settledGlowOpacity
        }
    }
}

nonisolated enum WorkoutCompletionConfettiPolicy {
    static let automaticCelebrationDelay: Duration = .milliseconds(180)
    static let burstLifetime: Duration = .seconds(7.0)

    static func pieceCount(
        for intensity: WorkoutCompletionConfettiIntensity,
        variant: WorkoutCompletionCelebrationVariant
    ) -> Int {
        switch intensity {
        case .completedWorkout:
            return variant == .personalRecord ? 54 : 46
        case .manualTap:
            return 22
        }
    }

    static func burstDescriptors(
        origin: WorkoutCompletionConfettiLaunchOrigin,
        intensity: WorkoutCompletionConfettiIntensity,
        variant: WorkoutCompletionCelebrationVariant,
        birthday: Bool = false
    ) -> [WorkoutCompletionConfettiBurstDescriptor] {
        if birthday {
            let first = WorkoutCompletionConfettiBurstDescriptor(origin: origin, role: .centralThrow,
                pieceCount: intensity == .completedWorkout ? 120 : 40, delay: 0, variant: variant)
            guard intensity == .completedWorkout else { return [first] }
            return [first, WorkoutCompletionConfettiBurstDescriptor(origin: origin, role: .centralThrow,
                pieceCount: 60, delay: 0.3, variant: variant)]
        }
        var descriptors = [
            WorkoutCompletionConfettiBurstDescriptor(
                origin: origin,
                role: .centralThrow,
                pieceCount: pieceCount(for: intensity, variant: variant),
                delay: 0.0,
                variant: variant
            ),
        ]

        if intensity == .completedWorkout, variant == .personalRecord {
            descriptors.append(
                WorkoutCompletionConfettiBurstDescriptor(
                    origin: origin,
                    role: .centralThrow,
                    pieceCount: 24,
                    delay: 0.18,
                    variant: variant
                )
            )
        }

        return descriptors
    }

    static func colorRoles(
        for variant: WorkoutCompletionCelebrationVariant
    ) -> [WorkoutCompletionConfettiColorRole] {
        switch variant {
        case .standard:
            return [.blue, .gold, .success, .cyan, .purple, .warning]
        case .personalRecord:
            return [.gold, .blue, .gold, .success, .gold, .cyan, .purple, .warning]
        }
    }

    static func initialSpreadX(for screenWidth: CGFloat) -> CGFloat {
        min(max(screenWidth * 0.34, 112), 170)
    }

    static func initialSpreadY(for screenHeight: CGFloat) -> CGFloat {
        min(max(screenHeight * 0.07, 42), 68)
    }

    static func horizontalMotionScale(for screenWidth: CGFloat) -> CGFloat {
        min(max(screenWidth, 320), 440)
    }

    static func verticalMotionScale(for screenHeight: CGFloat) -> CGFloat {
        min(max(screenHeight, 560), 680)
    }
}

struct WorkoutCompletionSummaryView: View {
    @AppStorage(GymEasterEggPolicy.enabledKey) private var gymBroMode = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appBackgroundStore) private var appBackgroundStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.userDataSyncStatus) private var userDataSyncStatus
    @Environment(AppTabState.self) private var appTabState
    @Environment(WorkoutCompletionPresentationState.self) private var workoutCompletionPresentationState

    let sessionID: UUID
    var nextScheduledWorkoutName: String? = nil
    var onReviewBackup: (() -> Void)?

    @State private var snapshot: WorkoutCompletionSnapshot?
    @State private var hasTriggeredCelebration = false
    @State private var celebrationBurstCount = 0
    @State private var celebrationPhase = WorkoutCompletionCelebrationPhase.prepared
    @State private var confettiBursts: [WorkoutCompletionConfettiBurst] = []
    @State private var confettiDismissTasks: [UUID: Task<Void, Never>] = [:]
    @State private var automaticCelebrationTask: Task<Void, Never>?
    @State private var heroCardFrame: CGRect = .zero
    @State private var sharePreviewItem: WorkoutSharePreviewItem?

    private var completionBackgroundStore: AppBackgroundStore {
        appBackgroundStore ?? AppBackgroundStore(container: modelContext.container)
    }

    private var celebrationVariant: WorkoutCompletionCelebrationVariant {
        .make(hasPersonalRecords: !(snapshot?.personalRecords.isEmpty ?? true))
    }

    private var celebrationPresentation: WorkoutCompletionCelebrationPresentation {
        .make(variant: celebrationVariant, reduceMotion: reduceMotion)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let snapshot {
                        heroCard(snapshot)
                        if userDataSyncStatus.state == .needsReview, let onReviewBackup {
                            backupReviewCard(onReview: onReviewBackup)
                        }
                        if let nextScheduledWorkoutName {
                            Label {
                                Text("Next up: \(nextScheduledWorkoutName)")
                                    .foregroundStyle(WGJTheme.textPrimary)
                            } icon: {
                                Image(systemName: "arrow.trianglehead.clockwise.rotate.90")
                                    .foregroundStyle(WGJTheme.accentCyan)
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .wgjCardContainer()
                            .accessibilityIdentifier("workout-completion-next-scheduled-workout")
                        }
                        if let egg = GymEasterEggPolicy.completion(sessionID: snapshot.sessionID,
                            workingSets: snapshot.completedSetCount, hasWeightPR: snapshot.hasWeightPR,
                            isLegDay: snapshot.isLegDay, gymBroMode: gymBroMode) {
                            GymCompletionEasterEgg(egg: egg)
                        }
                        if snapshot.exerciseCount == 0 && !snapshot.cardioRecap.isEmpty {
                            personalRecordsSection(snapshot)
                            cardioRecapSection(snapshot)
                            estimatedCaloriesCard(snapshot)
                        } else {
                            statGrid(snapshot)
                            muscleHeatmapSection(snapshot)
                            personalRecordsSection(snapshot)
                            cardioRecapSection(snapshot)
                            exerciseRecapSection(snapshot)
                        }
                    } else {
                        loadingState
                    }
                }
                .padding(.top, 12)
                .padding(.horizontal, 16)
                .padding(.bottom, 120)
            }
            .wgjScreenBackground()

            if !confettiBursts.isEmpty && !reduceMotion {
                ZStack {
                    ForEach(confettiBursts) { burst in
                        WorkoutCompletionConfettiOverlay(
                            origin: burst.origin,
                            pieces: burst.pieces,
                            startDate: burst.startDate
                        )
                            .id(burst.id)
                    }
                }
                .ignoresSafeArea()
                .transition(.opacity)
                .accessibilityIdentifier("workout-completion-confetti-overlay")
            }
        }
        .coordinateSpace(name: "workout-completion-summary-space")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomAction
        }
        .task {
            await loadSnapshotIfNeeded()
        }
        .sheet(item: $sharePreviewItem) { item in
            WorkoutSharePreviewSheet(presentation: item.presentation)
        }
        .onDisappear {
            automaticCelebrationTask?.cancel()
            automaticCelebrationTask = nil
            confettiDismissTasks.values.forEach { $0.cancel() }
            confettiDismissTasks = [:]
        }
        .accessibilityIdentifier("workout-completion-summary")
    }

    private func backupReviewCard(onReview: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WGJSectionHeader("Workout saved on this iPhone", subtitle: "Review your iCloud backup when you’re ready.")
            Button("Review Backup", action: onReview)
                .buttonStyle(WGJCompactGhostButtonStyle())
                .accessibilityIdentifier("workout-completion-review-backup")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .wgjCardContainer()
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)

            Text("Loading your workout recap...")
                .font(.headline.weight(.semibold))
                .foregroundStyle(WGJTheme.textPrimary)

            Text("Saving the session and preparing your summary.")
                .font(.subheadline)
                .foregroundStyle(WGJTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .wgjCardContainer(strong: true)
    }

    private var bottomAction: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(WGJTheme.outline.opacity(0.28))

            HStack(spacing: 10) {
                Button {
                    continueToHistory()
                } label: {
                    Label("View History", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(WGJPrimaryButtonStyle())
                .accessibilityIdentifier("workout-completion-confirm-button")

                Button {
                    shareWorkout()
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(WGJCompactGhostButtonStyle())
                .disabled(snapshot == nil)
                .accessibilityIdentifier("workout-completion-share-button")
            }
            .padding(16)
        }
        .background(WGJTheme.bgBase.opacity(0.98))
    }

    private func heroCard(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        Button { } label: {
            VStack(alignment: .leading, spacing: 16) {
                if WGJTheme.isChristmas { WGJChristmasGarland() }
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(snapshot.celebrationTitle.uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(snapshot.personalRecords.isEmpty ? WGJTheme.accentCyan : WGJTheme.accentGold)

                        Text(snapshot.sessionName)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(WGJTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        if snapshot.isBirthday {
                            Label("Birthday reps hit different.", systemImage: "birthday.cake.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(WGJTheme.accentGold)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if WGJTheme.isChristmas {
                            Text("Sleigh all day. You earned this.")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(WGJTheme.accentGold)
                        }

                        Text(snapshot.celebrationSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(WGJTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 12)

                    ZStack {
                        if WGJTheme.isChristmas {
                            Circle()
                                .fill(WGJChristmasStyle.ribbonGradient)
                                .overlay(Circle().strokeBorder(WGJChristmasStyle.gold, lineWidth: 2))
                                .frame(width: 74, height: 74)
                        } else {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            WGJTheme.accentBlue.opacity(0.92),
                                            snapshot.personalRecords.isEmpty ? WGJTheme.accentCyan.opacity(0.80) : WGJTheme.accentGold.opacity(0.86),
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 74, height: 74)
                        }

                        Image(systemName: snapshot.personalRecords.isEmpty ? (WGJTheme.isChristmas ? "gift.fill" : "checkmark.seal.fill") : "trophy.fill")
                            .font(.title.weight(.bold))
                            .foregroundStyle(WGJTheme.isChristmas ? WGJChristmasStyle.cream : WGJTheme.textInverse)
                    }
                    .scaleEffect(celebrationPhase.iconScale(using: celebrationPresentation))
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        WGJMetricPill(
                            systemImage: "calendar",
                            value: snapshot.completedAtText,
                            tint: WGJTheme.accentCyan
                        )
                        if snapshot.exerciseCount > 0 {
                            WGJMetricPill(
                                systemImage: snapshot.personalRecords.isEmpty ? "sparkles" : "trophy.fill",
                                value: snapshot.prHeadline,
                                tint: snapshot.personalRecords.isEmpty ? WGJTheme.accentBlue : WGJTheme.accentGold
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        WGJMetricPill(
                            systemImage: "calendar",
                            value: snapshot.completedAtText,
                            tint: WGJTheme.accentCyan
                        )
                        if snapshot.exerciseCount > 0 {
                            WGJMetricPill(
                                systemImage: snapshot.personalRecords.isEmpty ? "sparkles" : "trophy.fill",
                                value: snapshot.prHeadline,
                                tint: snapshot.personalRecords.isEmpty ? WGJTheme.accentBlue : WGJTheme.accentGold
                            )
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .preference(
                            key: WorkoutCompletionHeroFramePreferenceKey.self,
                            value: geometry.frame(in: .global)
                        )
                }
            }
            .background {
                RoundedRectangle(cornerRadius: WGJRadius.card, style: .continuous)
                    .fill(WGJTheme.cardStrong.opacity(0.98))
                    .overlay {
                        RoundedRectangle(cornerRadius: WGJRadius.card, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        WGJTheme.accentBlue.opacity(0.18),
                                        WGJTheme.accentCyan.opacity(0.10),
                                        Color.clear,
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: WGJRadius.card, style: .continuous)
                            .stroke(WGJTheme.accentBlue.opacity(0.18), lineWidth: 1)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: WGJRadius.card, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: celebrationVariant == .personalRecord
                                        ? [WGJTheme.accentGold.opacity(0.34), Color.clear]
                                        : [WGJTheme.accentCyan.opacity(0.22), Color.clear],
                                    startPoint: .topTrailing,
                                    endPoint: .bottomLeading
                                )
                            )
                            .opacity(celebrationPhase.glowOpacity(using: celebrationPresentation))
                    }
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(celebrationPhase.heroScale(using: celebrationPresentation))
        .contentShape(RoundedRectangle(cornerRadius: WGJRadius.card, style: .continuous))
        .onPreferenceChange(WorkoutCompletionHeroFramePreferenceKey.self) { frame in
            guard !heroFrameMatches(frame, heroCardFrame) else { return }
            heroCardFrame = frame
        }
        .simultaneousGesture(
            SpatialTapGesture(coordinateSpace: .global)
                .onEnded { value in
                    triggerCelebration(origin: confettiOrigin(for: value.location), intensity: .manualTap)
                }
        )
        .accessibilityAction {
            triggerCelebration(origin: defaultConfettiOrigin(), intensity: .manualTap)
        }
        .accessibilityIdentifier("workout-completion-hero-card")
        .accessibilityLabel("Workout completion celebration")
        .accessibilityValue("Celebration burst \(celebrationBurstCount)")
        .accessibilityHint(
            reduceMotion
            ? "Double tap to replay the celebration feedback."
            : "Double tap to launch more confetti."
        )
    }

    private func statGrid(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            WorkoutCompletionStatCard(
                title: "Duration",
                value: snapshot.durationText,
                systemImage: "clock.fill",
                tint: WGJTheme.accentCyan
            )
            WorkoutCompletionStatCard(
                title: "Exercises",
                value: "\(snapshot.exerciseCount)",
                systemImage: "list.number",
                tint: WGJTheme.accentBlue
            )
            WorkoutCompletionStatCard(
                title: "Working Sets",
                value: "\(snapshot.completedSetCount)",
                systemImage: "checkmark.circle.fill",
                tint: WGJTheme.success
            )
            WorkoutCompletionStatCard(
                title: "Volume",
                value: snapshot.totalVolumeText,
                systemImage: "scalemass.fill",
                tint: WGJTheme.accentGold
            )
            estimatedCaloriesCard(snapshot)
        }
    }

    @ViewBuilder
    private func estimatedCaloriesCard(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        if let text = snapshot.estimatedActiveCaloriesText,
           let label = snapshot.estimatedActiveCaloriesAccessibilityLabel {
            WorkoutCompletionStatCard(
                title: "Est. active calories", value: text,
                systemImage: "flame.fill", tint: WGJTheme.warning
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
        }
    }

    private func personalRecordsSection(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WGJActionHeader("PR Highlights", subtitle: snapshot.prSupportText)

            if snapshot.personalRecords.isEmpty {
                WGJEmptyStateCard(
                    title: snapshot.prHeadline,
                    message: snapshot.prSupportText,
                    icon: "sparkles"
                )
            } else {
                ForEach(snapshot.personalRecords) { record in
                    WorkoutCompletionPersonalRecordCard(record: record, achievedAtText: snapshot.completedAtText)
                }
            }
        }
    }

    private func muscleHeatmapSection(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        WorkoutMuscleHeatmapCard(
            title: "Muscle Heatmap",
            subtitle: "Worked this session",
            snapshot: snapshot.muscleHeatmap,
            emptyMessage: "No working-set muscle data was found for this workout."
        )
    }

    private func exerciseRecapSection(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WGJActionHeader("Exercise Recap", subtitle: "Every exercise you closed out in this session.")

            ForEach(snapshot.exerciseRecap) { recap in
                WorkoutCompletionExerciseRecapCard(recap: recap)
            }
        }
    }

    @ViewBuilder
    private func cardioRecapSection(_ snapshot: WorkoutCompletionSnapshot) -> some View {
        if !snapshot.cardioRecap.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                WGJActionHeader(
                    String(localized: "Cardio Activities"),
                    subtitle: snapshot.exerciseCount == 0 ? String(localized: "Your saved time, distance and pace.") : String(localized: "Your saved results grouped by workout role.")
                )

                ForEach(WorkoutCardioRole.allCases) { role in
                    let roleActivities = snapshot.cardioRecap.filter { $0.role == role }
                    if !roleActivities.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            if snapshot.exerciseCount > 0 {
                                Text(role.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(WGJTheme.textSecondary)
                            }

                            ForEach(roleActivities) { cardio in
                                WorkoutCardioResultSummaryCard(
                                    role: cardio.role,
                                    exerciseName: cardio.exerciseName,
                                    descriptor: cardio.descriptor,
                                    summary: cardio.summary,
                                    statusText: cardio.isCompleted
                                        ? String(localized: "Complete")
                                        : String(localized: "Not finished"),
                                    isCompleted: cardio.isCompleted,
                                    footnote: cardio.isCompleted
                                        ? nil
                                        : String(
                                            localized: "This workout was finished before this activity was completed."
                                        )
                                )
                                SavedCardioRouteView(activityID: cardio.id)
                            }
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func loadSnapshotIfNeeded() async {
        guard snapshot == nil else { return }
        let backgroundStore = completionBackgroundStore

        do {
            let builtSnapshot = try await backgroundStore.perform("workout-completion.summary") { backgroundContext in
                try WorkoutCompletionSnapshotBuilder.build(
                    sessionID: sessionID,
                    modelContext: backgroundContext
                )
            }
            guard !Task.isCancelled else { return }
            guard let builtSnapshot else {
                continueToHistory()
                return
            }

            snapshot = builtSnapshot
            scheduleAutomaticCelebrationIfReady()
        } catch {
            continueToHistory()
        }
    }

    private func scheduleAutomaticCelebrationIfReady() {
        guard snapshot != nil, !hasTriggeredCelebration else { return }
        hasTriggeredCelebration = true

        if reduceMotion {
            celebrationPhase = .settled
        }

        automaticCelebrationTask?.cancel()
        automaticCelebrationTask = Task { @MainActor in
            try? await Task.sleep(for: WorkoutCompletionConfettiPolicy.automaticCelebrationDelay)
            guard !Task.isCancelled, snapshot != nil else { return }

            let startingPhase = WorkoutCompletionCelebrationPhase.startingPhase(
                reduceMotion: reduceMotion
            )
            if startingPhase == .peak {
                withAnimation(.spring(duration: 0.52, bounce: 0.30)) {
                    celebrationPhase = startingPhase
                }
            } else {
                celebrationPhase = startingPhase
            }

            triggerCelebration(
                origin: defaultConfettiOrigin(),
                intensity: .completedWorkout,
                variant: celebrationVariant
            )

            guard startingPhase == .peak else {
                automaticCelebrationTask = nil
                return
            }

            try? await Task.sleep(for: .milliseconds(520))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.20)) {
                celebrationPhase = .settled
            }
            automaticCelebrationTask = nil
        }
    }

    private func triggerCelebration(
        origin: WorkoutCompletionConfettiLaunchOrigin,
        intensity: WorkoutCompletionConfettiIntensity,
        variant: WorkoutCompletionCelebrationVariant? = nil
    ) {
        celebrationBurstCount += 1

        WorkoutFeedbackCenter.shared.workoutCompleted()

        guard celebrationPresentation.showsConfetti else { return }

        for descriptor in WorkoutCompletionConfettiPolicy.burstDescriptors(
            origin: origin,
            intensity: intensity,
            variant: variant ?? celebrationVariant,
            birthday: snapshot?.isBirthday == true
        ) {
            let burst = WorkoutCompletionConfettiBurst(descriptor: descriptor, birthday: snapshot?.isBirthday == true)
            confettiBursts.append(burst)
            confettiDismissTasks[burst.id]?.cancel()
            confettiDismissTasks[burst.id] = Task.detached(priority: .utility) {
                try? await Task.sleep(for: WorkoutCompletionConfettiPolicy.burstLifetime)
                guard !Task.isCancelled else { return }
                await self.removeConfettiBurstAfterDelayIfStillNeeded(id: burst.id)
            }
        }
    }

    @MainActor
    private func removeConfettiBurstAfterDelayIfStillNeeded(id: UUID) {
        guard !Task.isCancelled else { return }
        confettiBursts.removeAll { $0.id == id }
        confettiDismissTasks[id] = nil
    }

    private func confettiOrigin(for location: CGPoint) -> WorkoutCompletionConfettiLaunchOrigin {
        .global(WorkoutCompletionConfettiOrigin.tapOrigin(
            locationInGlobalSpace: location,
            heroFrame: heroCardFrame
        ))
    }

    private func defaultConfettiOrigin() -> WorkoutCompletionConfettiLaunchOrigin {
        .overlayCenter
    }

    private func continueToHistory() {
        appTabState.selectedTab = .history
        workoutCompletionPresentationState.dismiss()
    }

    @MainActor
    private func shareWorkout() {
        guard let snapshot else { return }
        let presentation = WorkoutSharePresentation.make(snapshot: snapshot)
        sharePreviewItem = WorkoutSharePreviewItem(presentation: presentation)
    }

    private func heroFrameMatches(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 0.5
            && abs(lhs.minY - rhs.minY) < 0.5
            && abs(lhs.width - rhs.width) < 0.5
            && abs(lhs.height - rhs.height) < 0.5
    }
}

struct WorkoutCompletionSnapshot: Equatable, Sendable {
    let sessionID: UUID
    let sessionName: String
    let celebrationTitle: String
    let celebrationSubtitle: String
    let completedAtText: String
    let durationText: String
    let exerciseCount: Int
    let completedSetCount: Int
    let completedWarmupSetCount: Int
    let totalVolume: Double
    let totalVolumeText: String
    let estimatedActiveCaloriesText: String?
    let estimatedActiveCaloriesAccessibilityLabel: String?
    let prHeadline: String
    let prSupportText: String
    let personalRecords: [WorkoutCompletionPersonalRecord]
    let cardioRecap: [WorkoutCompletionCardioRecap]
    let muscleHeatmap: WorkoutMuscleHeatmapSnapshot
    let exerciseRecap: [WorkoutCompletionExerciseRecap]
    var hasWeightPR = false
    var isLegDay = false
    var isBirthday = false
}

nonisolated struct WorkoutCalorieMetricPresentation: Equatable, Sendable {
    let text: String
    let accessibilityLabel: String
}

nonisolated struct WorkoutCaloriePresentationPolicy: Equatable, Sendable {
    private let isEffectivelyEligible: Bool

    init(
        profile: WorkoutCalorieProfileSnapshot?,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        isEffectivelyEligible = profile?.showsCalorieEstimates == true
            && profile?.validated(referenceDate: referenceDate, calendar: calendar) != nil
    }

    func metric(
        estimatedActiveCalories: Int?,
        calorieEstimateVersion: Int?
    ) -> WorkoutCalorieMetricPresentation? {
        guard isEffectivelyEligible else {
            return nil
        }

        if let estimatedActiveCalories, estimatedActiveCalories > 0 {
            return WorkoutCalorieMetricPresentation(
                text: String(localized: "\(estimatedActiveCalories) kcal"),
                accessibilityLabel: String(
                    localized: "\(estimatedActiveCalories) estimated active calories"
                )
            )
        }

        guard estimatedActiveCalories == nil, calorieEstimateVersion != nil else {
            return nil
        }

        return WorkoutCalorieMetricPresentation(
            text: String(localized: "<5 kcal"),
            accessibilityLabel: String(localized: "Under 5 estimated active calories")
        )
    }
}

struct WorkoutCompletionExerciseRecap: Identifiable, Equatable, Sendable {
    let id: UUID
    let exerciseName: String
    let completedSetCount: Int
    let totalSetCount: Int
    let completedWarmupSetCount: Int
    let totalWarmupSetCount: Int
    let bestSetText: String
    let structure: WorkoutExerciseStructurePresentation
}

struct WorkoutCompletionCardioRecap: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: WorkoutCardioRole
    let exerciseName: String
    let descriptor: String?
    let summary: WorkoutCardioResultSummary
    let isCompleted: Bool
}

private struct WorkoutCompletionExerciseData: Sendable {
    let completedSetCount: Int
    let completedWarmupSetCount: Int
    let recap: WorkoutCompletionExerciseRecap
}

nonisolated enum WorkoutCompletionSnapshotBuilder {
    static func build(sessionID: UUID, modelContext: ModelContext) throws -> WorkoutCompletionSnapshot? {
        let repository = WorkoutSessionRepository(modelContext: modelContext)
        guard let session = try repository.session(id: sessionID), session.status == .completed else {
            return nil
        }

        let calorieProfile = try? ProfileRepository(modelContext: modelContext)
            .currentProfile()?
            .calorieProfileSnapshot
        let calorieMetric = WorkoutCaloriePresentationPolicy(profile: calorieProfile)
            .metric(
                estimatedActiveCalories: session.estimatedActiveCalories,
                calorieEstimateVersion: session.calorieEstimateVersion
            )

        let exercises = try repository.sessionExercises(sessionID: sessionID)
        let cardioBlocks = try repository.sessionCardioBlocks(sessionID: sessionID)
        let addedWeightIDs = try repository.addedWeightExerciseIDs(Set(exercises.map(\.catalogExerciseUUID)))
        let assistanceIDs = try repository.assistanceExerciseIDs(Set(exercises.map(\.catalogExerciseUUID)))
        let exerciseData = exercises.map { makeExerciseData($0, usesAddedWeight: addedWeightIDs.contains($0.catalogExerciseUUID), usesAssistance: assistanceIDs.contains($0.catalogExerciseUUID)) }
        let completedSetCount = exerciseData.reduce(0) { partialResult, data in
            partialResult + data.completedSetCount
        }
        let completedWarmupSetCount = exerciseData.reduce(0) { partialResult, data in
            partialResult + data.completedWarmupSetCount
        }
        let catalogMuscleMappings = try WorkoutMuscleHeatmapBuilder.catalogMappings(
            modelContext: modelContext,
            catalogExerciseUUIDs: Set(exercises.map(\.catalogExerciseUUID))
        )
        let muscleHeatmapScores = exercises.reduce(into: [ExerciseBodyMapRegion: Double]()) { scores, exercise in
            let exerciseScores = WorkoutMuscleHeatmapBuilder.scores(
                for: exercise,
                catalogMappings: catalogMuscleMappings
            )
            for (region, score) in exerciseScores {
                scores[region, default: 0] += score
            }
        }
        let achievements = try WorkoutMetricsService(modelContext: modelContext)
            .sessionSetPRAchievements(sessionID: sessionID)
        let personalRecords = try achievements.map(makePersonalRecord)
            + CardioPersonalRecordService.records(sessionID: sessionID, context: modelContext)

        let prHeadline: String
        let prSupportText: String
        switch personalRecords.count {
        case 0:
            prHeadline = "No new PRs today"
            let warmupSummary = completedWarmupSetCount > 0
                ? " plus \(completedWarmupSetCount) warm-up set\(completedWarmupSetCount == 1 ? "" : "s")"
                : ""
            prSupportText = exercises.isEmpty ? String(localized: "Every activity builds your baseline. Keep showing up.") : "You logged \(completedSetCount) working sets\(warmupSummary) across \(exercises.count) exercise\(exercises.count == 1 ? "" : "s")."
        case 1:
            prHeadline = "1 new PR today"
            prSupportText = "Your new PR from this session is listed below."
        default:
            prHeadline = "\(personalRecords.count) new PRs today"
            prSupportText = "Your new PRs from this session are listed below."
        }

        return WorkoutCompletionSnapshot(
            sessionID: session.id,
            sessionName: session.name,
            celebrationTitle: personalRecords.isEmpty ? "Workout Complete" : "New PRs Logged",
            celebrationSubtitle: personalRecords.isEmpty
                ? "Your session has been saved and is ready in History."
                : "Your session has been saved, and your new PRs are ready in History.",
            completedAtText: (session.endedAt ?? session.startedAt).formatted(date: .abbreviated, time: .shortened),
            durationText: formattedDuration(session.durationSeconds),
            exerciseCount: exercises.count,
            completedSetCount: completedSetCount,
            completedWarmupSetCount: completedWarmupSetCount,
            totalVolume: session.totalVolume,
            totalVolumeText: formattedVolume(session.totalVolume),
            estimatedActiveCaloriesText: calorieMetric?.text,
            estimatedActiveCaloriesAccessibilityLabel: calorieMetric?.accessibilityLabel,
            prHeadline: prHeadline,
            prSupportText: prSupportText,
            personalRecords: personalRecords,
            cardioRecap: cardioBlocks.map(makeCardioRecap),
            muscleHeatmap: WorkoutMuscleHeatmapBuilder.snapshot(scores: muscleHeatmapScores),
            exerciseRecap: exerciseData.map(\.recap),
            hasWeightPR: achievements.contains { $0.kinds.contains(.weight) && !$0.usesAssistance },
            isLegDay: GymEasterEggPolicy.isLegDay(scores: muscleHeatmapScores),
            isBirthday: BirthdayCelebrationPolicy.isBirthday(dateOfBirth: calorieProfile?.dateOfBirth,
                                                              on: session.endedAt ?? session.startedAt)
        )
    }

    private static func makeExerciseData(_ exercise: WorkoutSessionExercise, usesAddedWeight: Bool, usesAssistance: Bool) -> WorkoutCompletionExerciseData {
        let sets = orderedSessionSets(for: exercise)
        let completedSets = sets.filter {
            WorkoutSessionSetDraft(model: $0).isCycleCompleted
        }
        let workingSets = sets.filter { !$0.isWarmup }
        let warmupSets = sets.filter(\.isWarmup)
        let completedWorkingSets = completedSets.filter { !$0.isWarmup }
        let completedWarmupSets = completedSets.filter(\.isWarmup)

        return WorkoutCompletionExerciseData(
            completedSetCount: completedWorkingSets.count,
            completedWarmupSetCount: completedWarmupSets.count,
            recap: WorkoutCompletionExerciseRecap(
                id: exercise.id,
                exerciseName: exercise.exerciseNameSnapshot,
                completedSetCount: completedWorkingSets.count,
                totalSetCount: workingSets.count,
                completedWarmupSetCount: completedWarmupSets.count,
                totalWarmupSetCount: warmupSets.count,
                bestSetText: WorkoutMetricsService.bestSetText(for: sets, emptyText: "No working set logged", usesAddedWeight: usesAddedWeight, usesAssistance: usesAssistance),
                structure: WorkoutExerciseStructurePresentation(
                    supersetMembership: exercise.supersetMembership,
                    hasDropset: sets.contains { !($0.dropStages ?? []).isEmpty }
                )
            )
        )
    }

    private static func makePersonalRecord(_ achievement: SessionSetPRAchievement) -> WorkoutCompletionPersonalRecord {
        WorkoutCompletionPersonalRecord(
            id: achievement.id,
            exerciseName: achievement.exerciseName,
            performanceText: performanceText(for: achievement),
            detailText: detailText(for: achievement)
        )
    }

    private static func makeCardioRecap(_ cardioBlock: WorkoutSessionCardioBlock) -> WorkoutCompletionCardioRecap {
        let trackingProfile = WorkoutCardioTrackingProfileResolver.resolved(
            storedProfile: cardioBlock.trackingProfile,
            identity: "\(cardioBlock.catalogExerciseUUID) \(cardioBlock.exerciseNameSnapshot)",
            hasDistance: cardioBlock.actualDistanceMeters != nil || cardioBlock.targetDistanceMeters != nil
        )
        return WorkoutCompletionCardioRecap(
            id: cardioBlock.id,
            role: cardioBlock.role,
            exerciseName: cardioBlock.exerciseNameSnapshot,
            descriptor: cardioDescriptor(
                category: cardioBlock.categorySnapshot,
                muscleSummary: cardioBlock.muscleSummarySnapshot
            ),
            summary: WorkoutCardioResultSummaryFormatter.summary(
                durationSeconds: cardioBlock.actualDurationSeconds,
                distanceMeters: cardioBlock.actualDistanceMeters,
                displayUnit: cardioBlock.preferredDistanceUnit ?? .kilometers,
                profile: trackingProfile,
                inclinePercent: cardioBlock.inclinePercent,
                resistanceLevel: cardioBlock.resistanceLevel,
                notes: cardioBlock.cardioNotes
            ),
            isCompleted: cardioBlock.isCompleted
        )
    }

    private static func performanceText(for achievement: SessionSetPRAchievement) -> String {
        achievement.performanceText
    }

    private static func detailText(for achievement: SessionSetPRAchievement) -> String {
        achievement.detailText
    }

    private static func orderedSessionSets(for exercise: WorkoutSessionExercise) -> [WorkoutSessionSet] {
        (exercise.sets ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    private static func formattedDuration(_ seconds: Int) -> String {
        let totalMinutes = max(0, seconds) / 60
        let hours = totalMinutes / 60
        let remainingMinutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(remainingMinutes)m"
        }
        return "\(remainingMinutes)m"
    }

    private static func formattedVolume(_ volume: Double) -> String {
        if volume == 0 {
            return "0 kg"
        }
        return "\(WGJFormatters.integerString(volume)) kg"
    }

    private static func cardioDescriptor(category: String, muscleSummary: String) -> String? {
        let trimmedMuscleSummary = muscleSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedMuscleSummary.isEmpty {
            return trimmedMuscleSummary
        }

        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCategory.caseInsensitiveCompare("Cardio") == .orderedSame {
            return String(localized: "Cardio")
        }
        return trimmedCategory.isEmpty ? nil : trimmedCategory
    }
}

private struct WorkoutCompletionStatCard: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(WGJTheme.textSecondary)
            }

            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WGJTheme.textPrimary)
                .wgjSingleLineText(scale: 0.78)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(WGJTheme.cardStrong.opacity(0.98))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(0.14),
                                    Color.clear,
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(tint.opacity(0.22), lineWidth: 1)
                }
        }
    }
}

struct WorkoutCompletionPersonalRecordCard: View {
    let record: WorkoutCompletionPersonalRecord
    let achievedAtText: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "trophy.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(WGJTheme.accentGold)
                .frame(width: 40, height: 40)
                .background {
                    Circle()
                        .fill(WGJTheme.accentGold.opacity(0.14))
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(record.exerciseName)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(WGJTheme.textPrimary)

                Text(record.performanceText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WGJTheme.accentGold)

                Text(record.detailText)
                    .font(.caption)
                    .foregroundStyle(WGJTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                PersonalRecordShareButton(record: record, achievedAtText: achievedAtText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
        }
        .padding(16)
        .wgjCardContainer(strong: true)
    }
}

private struct WorkoutCompletionExerciseRecapCard: View {
    let recap: WorkoutCompletionExerciseRecap

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recap.exerciseName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(WGJTheme.textPrimary)

                    Text(recap.setBreakdownText)
                        .font(.subheadline)
                        .foregroundStyle(WGJTheme.textSecondary)
                }

                Spacer(minLength: 12)

                WGJMetricPill(
                    systemImage: "checkmark.circle.fill",
                    value: "\(recap.completedSetCount)",
                    tint: recap.completedSetCount > 0 ? WGJTheme.success : WGJTheme.textSecondary
                )
            }

            structureBadgeRow

            VStack(alignment: .leading, spacing: 4) {
                Text("Best Set")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(WGJTheme.textSecondary)

                Text(recap.bestSetText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WGJTheme.textPrimary)
            }
        }
        .padding(16)
        .wgjCardContainer(strong: true)
    }

    @ViewBuilder
    private var structureBadgeRow: some View {
        if recap.structure.isSuperset || recap.structure.hasDropset {
            HStack(spacing: 8) {
                if recap.structure.isSuperset {
                    structureBadge("Superset", tint: WGJTheme.accentBlue)
                }
                if let position = recap.structure.supersetPosition {
                    structureBadge(position.label, tint: WGJTheme.accentCyan)
                }
                if recap.structure.hasDropset {
                    structureBadge("Dropset", tint: WGJTheme.accentGold)
                }
            }
        }
    }

    private func structureBadge(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(tint.opacity(0.12))
                    .overlay(
                        Capsule()
                            .stroke(tint.opacity(0.24), lineWidth: 1)
                    )
            )
    }
}

private extension WorkoutCompletionExerciseRecap {
    var setBreakdownText: String {
        let working = completedSetCount == totalSetCount
            ? "\(completedSetCount) working"
            : "\(completedSetCount)/\(totalSetCount) working"
        guard totalWarmupSetCount > 0 else {
            return "\(working) set\(totalSetCount == 1 ? "" : "s")"
        }
        let warmups = completedWarmupSetCount == totalWarmupSetCount
            ? "\(completedWarmupSetCount) warm-up"
            : "\(completedWarmupSetCount)/\(totalWarmupSetCount) warm-up"
        return "\(working) · \(warmups)"
    }
}

private struct WorkoutCompletionHeroFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

struct WorkoutCompletionConfettiBurst: Identifiable {
    let id = UUID()
    let origin: WorkoutCompletionConfettiLaunchOrigin
    let pieces: [WorkoutCompletionConfettiPiece]
    let startDate: Date

    init(descriptor: WorkoutCompletionConfettiBurstDescriptor, birthday: Bool = false) {
        origin = descriptor.origin
        startDate = Date().addingTimeInterval(descriptor.delay)
        self.pieces = WorkoutCompletionConfettiPiece.random(
            seed: UInt64.random(in: 1...UInt64.max),
            role: descriptor.role,
            count: descriptor.pieceCount,
            variant: descriptor.variant,
            christmas: WGJTheme.isChristmas,
            birthday: birthday
        )
    }
}

struct WorkoutCompletionConfettiOverlay: View {
    let origin: WorkoutCompletionConfettiLaunchOrigin
    let pieces: [WorkoutCompletionConfettiPiece]
    let startDate: Date

    var body: some View {
        GeometryReader { proxy in
            let overlayFrameInGlobal = proxy.frame(in: .global)
            let resolvedOrigin = origin.resolvedPoint(
                overlaySize: proxy.size,
                overlayFrameInGlobalSpace: overlayFrameInGlobal
            )

            WorkoutCompletionConfettiLayerView(
                origin: resolvedOrigin,
                pieces: pieces,
                startDate: startDate
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .allowsHitTesting(false)
    }
}

struct WorkoutCompletionConfettiPiece: Identifiable {
    let id: Int
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let originX: CGFloat
    let originY: CGFloat
    let driftX: CGFloat
    let launchHeight: CGFloat
    let fallDistance: CGFloat
    let startRotation: Double
    let rotationDelta: Double
    let delay: Double
    let duration: Double
    let color: Color
    var symbolName: String? = nil

    static func random(
        seed: UInt64,
        role: WorkoutCompletionConfettiBurstRole,
        count: Int,
        variant: WorkoutCompletionCelebrationVariant,
        christmas: Bool = false,
        birthday: Bool = false
    ) -> [WorkoutCompletionConfettiPiece] {
        var generator = WorkoutCompletionConfettiRandom(seed: seed)
        let colorRoles = WorkoutCompletionConfettiPolicy.colorRoles(for: variant)

        return (0..<count).map { index in
            let width = generator.value(in: CGFloat(6)...CGFloat(12))
            let height = generator.value(in: CGFloat(8)...CGFloat(18))
            let spreadProgress = count > 1 ? CGFloat(index) / CGFloat(count - 1) : 0.5
            let originX = min(
                1.45,
                max(
                    -1.45,
                    -1.45 + (spreadProgress * 2.9) + generator.value(in: CGFloat(-0.22)...CGFloat(0.22))
                )
            )
            let driftX = horizontalDrift(for: originX, role: role, generator: &generator)
            let delay = index.isMultiple(of: 4)
                ? generator.value(in: 0...0.02)
                : generator.value(in: 0.02...0.14)
            let birthdaySymbol: String? = index % 6 == 0 ? "🎂" : (index % 6 == 1 ? "🕯️" : nil)
            let symbol = birthday ? birthdaySymbol : (christmas ? ["snowflake", "bell.fill", "🎄", "snowflake", "star.fill"][index % 5] : nil)
            let symbolSize: CGFloat = birthday ? 26 : 18
            return WorkoutCompletionConfettiPiece(
                id: index,
                width: symbol != nil ? symbolSize : width,
                height: symbol != nil ? symbolSize : height,
                cornerRadius: min(width, height) * generator.value(in: 0.18...0.5),
                originX: originX,
                originY: generator.value(in: CGFloat(-0.75)...CGFloat(0.65)),
                driftX: driftX,
                launchHeight: generator.value(in: CGFloat(0.30)...CGFloat(0.50)),
                fallDistance: generator.value(in: CGFloat(0.52)...CGFloat(0.88)),
                startRotation: generator.value(in: -45...45),
                rotationDelta: generator.value(in: 210...520) * (generator.nextBool() ? 1 : -1),
                delay: delay,
                duration: generator.value(in: 4.2...5.4),
                color: christmas && !birthday ? christmasColor(index: index) : color(for: colorRoles[index % colorRoles.count]),
                symbolName: symbol
            )
        }
    }

    private static func christmasColor(index: Int) -> Color {
        switch index % 5 {
        case 0, 3: WGJTheme.textPrimary
        case 2: WGJTheme.accentPurple
        default: WGJTheme.accentGold
        }
    }

    private static func color(for role: WorkoutCompletionConfettiColorRole) -> Color {
        switch role {
        case .blue:
            return WGJTheme.accentBlue
        case .gold:
            return WGJTheme.accentGold
        case .success:
            return WGJTheme.success
        case .cyan:
            return WGJTheme.accentCyan
        case .purple:
            return WGJTheme.accentPurple
        case .warning:
            return WGJTheme.warning
        }
    }

    func progress(at elapsed: TimeInterval) -> Double {
        guard elapsed >= delay else { return 0 }

        return min(1, (elapsed - delay) / duration)
    }

    func xOffset(progress: Double) -> CGFloat {
        let clampedProgress = min(max(progress, 0), 1)
        let easedProgress = 1 - pow(1 - clampedProgress, 2)

        return driftX * CGFloat(easedProgress)
    }

    func yOffset(progress: Double) -> CGFloat {
        let clampedProgress = min(max(progress, 0), 1)
        let riseProgress = min(clampedProgress / 0.28, 1)
        let fallProgress = max(0, (clampedProgress - 0.16) / 0.84)
        let rise = -launchHeight * CGFloat(sin(riseProgress * Double.pi / 2))
        let fall = fallDistance * CGFloat(fallProgress * fallProgress)

        return rise + fall
    }

    func rotation(progress: Double) -> Double {
        startRotation + (rotationDelta * min(max(progress, 0), 1))
    }

    func opacity(progress: Double) -> Double {
        let clampedProgress = min(max(progress, 0), 1)
        guard clampedProgress > 0.78 else { return 1 }

        return max(0, 1 - ((clampedProgress - 0.78) / 0.22))
    }

    private static func horizontalDrift(
        for originX: CGFloat,
        role: WorkoutCompletionConfettiBurstRole,
        generator: inout WorkoutCompletionConfettiRandom
    ) -> CGFloat {
        switch role {
        case .centralThrow:
            let direction: CGFloat
            if abs(originX) > 0.25 {
                direction = originX > 0 ? 1 : -1
            } else {
                direction = generator.nextBool() ? 1 : -1
            }

            return direction * generator.value(in: CGFloat(0.06)...CGFloat(0.22))
                + generator.value(in: CGFloat(-0.05)...CGFloat(0.05))
        }
    }
}

private struct WorkoutCompletionConfettiRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 1 : seed
    }

    mutating func nextBool() -> Bool {
        nextUnit() >= 0.5
    }

    mutating func value(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + nextUnit() * (range.upperBound - range.lowerBound)
    }

    mutating func value(in range: ClosedRange<CGFloat>) -> CGFloat {
        CGFloat(value(in: Double(range.lowerBound)...Double(range.upperBound)))
    }

    private mutating func nextUnit() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(UInt64.max >> 11)
    }
}
