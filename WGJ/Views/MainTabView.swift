import SwiftData
import SwiftUI

struct MainTabView: View {
    @Environment(AppTabState.self) private var tabState
    @Environment(WorkoutCompletionPresentationState.self) private var workoutCompletionPresentationState
    @Environment(ActiveWorkoutPresentationState.self) private var activeWorkoutPresentationState
    @Environment(RestTimerState.self) private var restTimerState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isKeyboardVisible = false
    @State private var activeWorkoutStripHeight: CGFloat = 0
    @State private var backupProgress = CloudBackupProgressCenter.shared

    private var overlayAnimation: Animation {
        WGJMotion.overlayAnimation(reduceMotion: reduceMotion)
    }

    private var activeWorkoutOverlayAnimation: Animation {
        WGJMotion.activeWorkoutPresentationAnimation(reduceMotion: reduceMotion)
    }

    var body: some View {
        if #available(iOS 27.1, *) {
            MainTabBarLayout { usesVerticalTabChrome in
                tabs(usesVerticalTabChrome: usesVerticalTabChrome)
            }
        } else {
            tabs(usesVerticalTabChrome: false)
        }
    }

    private func tabs(usesVerticalTabChrome: Bool) -> some View {
        @Bindable var tabState = tabState
        @Bindable var workoutCompletionPresentationState = workoutCompletionPresentationState
        @Bindable var activeWorkoutPresentationState = activeWorkoutPresentationState

        return GeometryReader { proxy in
            let bottomSafeAreaInset = proxy.safeAreaInsets.bottom
            let stripBottomGap = MainTabOverlayLayoutPolicy.activeWorkoutStripBottomGap(
                screenHeight: proxy.size.height,
                usesModernTabChrome: usesModernTabChrome,
                usesVerticalTabChrome: usesVerticalTabChrome
            )
            let overlayBottomInset = activeWorkoutOverlayBottomInset(stripBottomGap: stripBottomGap)

            ZStack(alignment: .bottom) {
                TabView(selection: $tabState.selectedTab) {
                    rootTab(
                        .profile,
                        title: "Profile",
                        systemImage: "person.fill",
                        activeWorkoutOverlayBottomInset: overlayBottomInset
                    ) {
                        NavigationStack {
                            ProfileView()
                        }
                    }

                    rootTab(
                        .history,
                        title: "History",
                        systemImage: "clock.fill",
                        activeWorkoutOverlayBottomInset: overlayBottomInset
                    ) {
                        NavigationStack {
                            HistoryOverviewView()
                        }
                    }

                    rootTab(
                        .startWorkout,
                        title: "Start Workout",
                        systemImage: "plus",
                        activeWorkoutOverlayBottomInset: overlayBottomInset
                    ) {
                        NavigationStack {
                            StartWorkoutHomeView()
                        }
                    }

                    rootTab(
                        .progress,
                        title: "Progress",
                        systemImage: "chart.line.uptrend.xyaxis",
                        activeWorkoutOverlayBottomInset: overlayBottomInset
                    ) {
                        NavigationStack {
                            ProgressDashboardView()
                        }
                    }

                    rootTab(
                        .exercises,
                        title: "Exercises",
                        systemImage: "dumbbell.fill",
                        role: .search,
                        activeWorkoutOverlayBottomInset: overlayBottomInset
                    ) {
                        NavigationStack {
                            ExercisesCatalogView()
                        }
                    }
                }
                .tint(WGJTheme.accentBlue)
                .wgjTabChrome()
                .environment(\.activeWorkoutOverlayBottomInset, overlayBottomInset)

                MainTabBottomOverlayChrome(
                    stripHeight: $activeWorkoutStripHeight,
                    bottomSafeAreaInset: bottomSafeAreaInset,
                    isKeyboardVisible: isKeyboardVisible,
                    stripBottomGap: stripBottomGap,
                    overlayBottomInset: overlayBottomInset,
                    overlayAnimation: overlayAnimation,
                    activeWorkoutAnimation: activeWorkoutOverlayAnimation,
                    onPresentActiveWorkout: presentActiveWorkout
                )

                activeWorkoutOverlayChrome(size: proxy.size)
                    .animation(activeWorkoutOverlayAnimation, value: activeWorkoutPresentationState.isActiveWorkoutPresented)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .overlay(alignment: .top) {
                CloudBackupStatusBannerHost(topSafeAreaInset: proxy.safeAreaInsets.top)
                    .ignoresSafeArea(edges: .top)
            }
            .sheet(item: $backupProgress.presentedOperation, onDismiss: { backupProgress.didDismiss() }) { operation in
                CloudBackupProgressSheet(operation: operation)
            }
            .task {
                #if DEBUG
                await CloudBackupProgressUITestScenario.installIfRequested()
                #endif
            }
            .fullScreenCover(
                item: $workoutCompletionPresentationState.presentedWorkout,
                onDismiss: { workoutCompletionPresentationState.didDismiss() }
            ) { presentation in
                WorkoutCompletionSummaryView(
                    sessionID: presentation.sessionID,
                    nextScheduledWorkoutName: presentation.nextScheduledWorkoutName
                )
                    .interactiveDismissDisabled()
            }
            .wgjTrackKeyboardVisibility(
                $isKeyboardVisible,
                isEnabled: !activeWorkoutPresentationState.isActiveWorkoutPresented
            )
            .onChange(of: activeWorkoutPresentationState.activeSessionID) { _, newValue in
                if newValue == nil {
                    activeWorkoutPresentationState.clearActiveWorkout(restTimerState: restTimerState)
                    Task { @MainActor in
                        await Task.yield()
                        workoutCompletionPresentationState.presentQueuedIfNeeded()
                    }
                } else if !activeWorkoutPresentationState.isActiveWorkoutPresented {
                    activeWorkoutPresentationState.isActiveWorkoutStripCollapsed = true
                }
            }
        }
    }

    private func activeWorkoutOverlayBottomInset(stripBottomGap: CGFloat) -> CGFloat {
        guard activeWorkoutPresentationState.activeSessionID != nil,
              activeWorkoutPresentationState.isActiveWorkoutStripCollapsed,
              !isKeyboardVisible
        else {
            return 0
        }

        return MainTabOverlayLayoutPolicy.activeWorkoutScrollBottomInset(
            stripHeight: activeWorkoutStripHeight,
            stripBottomGap: stripBottomGap
        )
    }

    private func rootTab<Content: View>(
        _ tab: AppMainTab,
        title: LocalizedStringKey,
        systemImage: String,
        role: TabRole? = nil,
        activeWorkoutOverlayBottomInset: CGFloat,
        @ViewBuilder content: @escaping () -> Content
    ) -> some TabContent<AppMainTab> {
        Tab(title, systemImage: systemImage, value: tab, role: role) {
            content()
                .contentMargins(.bottom, activeWorkoutOverlayBottomInset, for: .scrollContent)
                .environment(\.isTabActive, tabState.selectedTab == tab)
        }
    }

    @ViewBuilder
    private func activeWorkoutOverlayChrome(size: CGSize) -> some View {
        if let activeSessionID = activeWorkoutPresentationState.activeSessionID,
           activeWorkoutPresentationState.isActiveWorkoutPresented
        {
            NavigationStack {
                ActiveWorkoutView(sessionID: activeSessionID)
            }
            .frame(width: sanitizedOverlayLength(size.width), height: sanitizedOverlayLength(size.height))
            .background(WGJTheme.bgBase.ignoresSafeArea())
            .transition(activeWorkoutOverlayTransition(reduceMotion: reduceMotion))
            .zIndex(20)
            .accessibilityIdentifier("active-workout-overlay")
        }
    }

    private func sanitizedOverlayLength(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0 }
        return max(value, 0)
    }

    private var usesModernTabChrome: Bool {
        if #available(iOS 26.0, *) {
            return true
        }
        return false
    }

    private func presentActiveWorkout(sessionID: UUID) {
        withAnimation(activeWorkoutOverlayAnimation) {
            activeWorkoutPresentationState.present(sessionID: sessionID)
        }
    }
}

private struct CloudBackupStatusBannerHost: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.userDataSyncStatus) private var userDataSyncStatus

    let topSafeAreaInset: CGFloat

    @State private var presentation = CloudBackupBannerPresentation()
    @State private var backupProgress = CloudBackupProgressCenter.shared

    private var overlayAnimation: Animation {
        WGJMotion.overlayAnimation(reduceMotion: reduceMotion)
    }

    private var presentationInput: CloudBackupBannerPresentation.Input {
        .init(status: userDataSyncStatus, operationID: backupProgress.activeOperation?.id,
              isSheetPresented: backupProgress.presentedOperation != nil)
    }

    var body: some View {
        cloudBackupTopBanner
            .onChange(of: presentationInput, initial: true) { _, input in
                presentation.update(input)
            }
            .onDisappear { presentation.reset() }
            .animation(overlayAnimation, value: presentation.showsActivity)
            .animation(overlayAnimation, value: presentation.status)
    }

    @ViewBuilder
    private var cloudBackupTopBanner: some View {
        if let operation = backupProgress.activeOperation, backupProgress.presentedOperation == nil {
            WGJTransientBanner(
                title: operation.title,
                message: operation.progress.countDescription.map { "\(operation.progress.stage.rawValue) \($0)" } ?? operation.progress.stage.rawValue,
                icon: operation.kind == .backup ? "icloud.and.arrow.up" : "icloud.and.arrow.down",
                tint: WGJTheme.accentBlue,
                style: .topDocked,
                topInset: topSafeAreaInset,
                showsActivity: presentation.showsActivity && operation.progress.stage != .waiting
            )
            .allowsHitTesting(false)
            .accessibilityIdentifier("cloud-backup-status-banner")
        } else if let banner = presentation.status, backupProgress.presentedOperation == nil {
            WGJTransientBanner(
                title: cloudBackupBannerTitle(for: banner),
                message: cloudBackupBannerMessage(for: banner),
                icon: cloudBackupBannerIcon(for: banner),
                tint: cloudBackupBannerTint(for: banner),
                style: .topDocked,
                topInset: topSafeAreaInset,
                showsActivity: presentation.showsActivity && (banner.state == .checking || banner.state == .pending)
            )
            .frame(maxWidth: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityIdentifier("cloud-backup-status-banner")
        }
    }

    private func cloudBackupBannerTitle(for status: UserDataSyncStatusSnapshot) -> String {
        status.title
    }

    private func cloudBackupBannerMessage(for status: UserDataSyncStatusSnapshot) -> String? {
        status.detail.isEmpty ? nil : status.detail
    }

    private func cloudBackupBannerIcon(for status: UserDataSyncStatusSnapshot) -> String {
        switch status.state {
        case .checking:
            return "magnifyingglass"
        case .checked:
            return status.hasKnownRemoteBackup ? "checkmark.icloud.fill" : "icloud.slash"
        case .pending:
            return "icloud.and.arrow.up"
        case .backedUp:
            return "checkmark.icloud.fill"
        case .checkFailed, .degraded:
            return "exclamationmark.icloud.fill"
        case .localOnly:
            return "icloud.slash"
        }
    }

    private func cloudBackupBannerTint(for status: UserDataSyncStatusSnapshot) -> Color {
        switch status.state {
        case .checking:
            return WGJTheme.accentCyan
        case .checked:
            return status.hasKnownRemoteBackup ? WGJTheme.success : WGJTheme.textSecondary
        case .pending:
            return WGJTheme.accentBlue
        case .backedUp:
            return WGJTheme.success
        case .checkFailed, .degraded:
            return WGJTheme.accentGold
        case .localOnly:
            return WGJTheme.textSecondary
        }
    }
}

@available(iOS 27.1, *)
private struct MainTabBarLayout<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge

    let content: (Bool) -> Content

    var body: some View {
        content(toolbarVerticalEdge != nil)
    }
}

private struct MainTabBottomOverlayChrome: View {
    @Environment(ActiveWorkoutPresentationState.self) private var activeWorkoutPresentationState
    @Environment(RestTimerState.self) private var restTimerState
    @Binding var stripHeight: CGFloat

    let bottomSafeAreaInset: CGFloat
    let isKeyboardVisible: Bool
    let stripBottomGap: CGFloat
    let overlayBottomInset: CGFloat
    let overlayAnimation: Animation
    let activeWorkoutAnimation: Animation
    let onPresentActiveWorkout: (UUID) -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            if let activeSessionID = activeWorkoutPresentationState.activeSessionID,
               activeWorkoutPresentationState.isActiveWorkoutStripCollapsed,
               !isKeyboardVisible
            {
                ActiveWorkoutStripView(sessionID: activeSessionID) {
                    onPresentActiveWorkout(activeSessionID)
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    stripHeight = height
                }
                .padding(.bottom, activeWorkoutStripBottomLift)
                .transition(activeWorkoutStripTransition)
                .zIndex(2)
            }

            if let popup = restTimerState.restTimerPopup,
               !activeWorkoutPresentationState.isActiveWorkoutPresented,
               !isKeyboardVisible
            {
                WGJTransientBanner(
                    title: popup.title,
                    message: popup.message,
                    icon: "bell.badge.fill",
                    tint: WGJTheme.success
                )
                .padding(.horizontal, WGJSpacing.page)
                .padding(.bottom, popupBottomLift)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .wgjGlassContainer(spacing: 16)
        .animation(activeWorkoutAnimation, value: activeWorkoutPresentationState.isActiveWorkoutStripCollapsed)
        .animation(overlayAnimation, value: restTimerState.restTimerPopup?.id)
        // Remove immediately before the keyboard changes the bottom safe area;
        // animating the strip's removal can carry it upward with that inset.
        .animation(nil, value: isKeyboardVisible)
    }

    private var activeWorkoutStripBottomLift: CGFloat {
        bottomSafeAreaInset + stripBottomGap
    }

    private var popupBottomLift: CGFloat {
        if overlayBottomInset > 0 {
            return bottomSafeAreaInset + overlayBottomInset
        }
        return bottomSafeAreaInset + 72
    }
}

private func activeWorkoutOverlayTransition(reduceMotion: Bool) -> AnyTransition {
    guard !reduceMotion else { return .opacity }
    // Keep the NavigationStack at its final scale throughout presentation.
    return .move(edge: .bottom).combined(with: .opacity)
}

private var activeWorkoutStripTransition: AnyTransition {
    .asymmetric(
        insertion: .move(edge: .bottom)
            .combined(with: .opacity)
            .combined(with: .scale(scale: 0.96, anchor: .bottom)),
        removal: .move(edge: .bottom)
            .combined(with: .opacity)
            .combined(with: .scale(scale: 0.98, anchor: .bottom))
    )
}

#Preview {
    MainTabView()
        .environment(AppTabState())
        .environment(TemplateFileOpenState())
        .environment(AppNotificationRouter.shared)
        .environment(WorkoutCompletionPresentationState())
        .environment(ActiveWorkoutPresentationState())
        .environment(RestTimerState())
        .environment(AppWarmupState())
        .environment(\.cloudSyncEnabled, false)
        .wgjPreviewModelContainer()
}
