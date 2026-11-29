import Combine
import Foundation
import SwiftData
import SwiftUI

nonisolated enum HistoryPaginationRequestPolicy {
    static func shouldLoadMore(isLoading: Bool, hasMore: Bool) -> Bool {
        hasMore && !isLoading
    }
}

nonisolated struct HistorySnapshotRefreshTrigger: Equatable, Sendable {
    fileprivate let generation: Int
}

nonisolated struct HistorySnapshotReloadRequest: Equatable, Sendable {
    fileprivate let generation: Int
    fileprivate let requiresActiveTab: Bool
}

nonisolated private struct HistoryCalendarLoadKey: Equatable, Sendable {
    let month: Date
    let revision: UInt64
    let calendar: Calendar
}

nonisolated struct HistoryCalendarSelection {
    private(set) var calendar = Calendar.current
    var displayedMonth = Date.now
    var selectedDay: Date?

    mutating func showMonth(containing date: Date) {
        displayedMonth = calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    mutating func updateCalendar(_ updated: Calendar) -> Bool {
        guard calendar != updated else { return false }
        let previous = calendar
        func rebased(_ date: Date) -> Date {
            guard previous.identifier == updated.identifier else { return date }
            let day = previous.dateComponents([.era, .year, .month, .day], from: date)
            return updated.date(from: day) ?? date
        }

        calendar = updated
        showMonth(containing: rebased(displayedMonth))
        selectedDay = selectedDay.map { updated.startOfDay(for: rebased($0)) }
        return true
    }
}

nonisolated struct HistorySnapshotRefreshState: Equatable, Sendable {
    private(set) var needsExplicitRefresh = true
    private var generation = 0

    mutating func markNeedsExplicitRefresh() {
        needsExplicitRefresh = true
    }

    mutating func workoutHistoryDidChange(
        isTabActive: Bool
    ) -> HistorySnapshotRefreshTrigger? {
        generation += 1
        needsExplicitRefresh = true
        guard isTabActive else { return nil }
        return HistorySnapshotRefreshTrigger(generation: generation)
    }

    mutating func beginReload(
        triggeredBy trigger: HistorySnapshotRefreshTrigger? = nil,
        isTabActive: Bool,
        requiresActiveTab: Bool
    ) -> HistorySnapshotReloadRequest? {
        if let trigger, trigger.generation != generation {
            return nil
        }
        guard !requiresActiveTab || isTabActive else { return nil }

        generation += 1
        return HistorySnapshotReloadRequest(
            generation: generation,
            requiresActiveTab: requiresActiveTab
        )
    }

    func canContinueReload(
        _ request: HistorySnapshotReloadRequest,
        isTabActive: Bool
    ) -> Bool {
        generation == request.generation
            && (!request.requiresActiveTab || isTabActive)
    }

    mutating func finishReload(
        _ request: HistorySnapshotReloadRequest,
        isTabActive: Bool
    ) -> Bool {
        guard canContinueReload(request, isTabActive: isTabActive) else {
            return false
        }
        needsExplicitRefresh = false
        return true
    }
}

struct HistoryOverviewView: View {
    nonisolated private static let historyPageSize = 40

    @Environment(\.modelContext) private var modelContext
    @Environment(\.appBackgroundStore) private var appBackgroundStore
    @Environment(\.isTabActive) private var isTabActive
    @Environment(\.scenePhase) private var scenePhase

    @State private var calendarSelection = HistoryCalendarSelection()
    @State private var showingWorkoutCalendar = false
    @State private var showingArchivedWorkouts = false
    @State private var controller = HistoryOverviewController()
    @State private var hasLoadedSnapshot = false
    @State private var snapshotRefreshState = HistorySnapshotRefreshState()
    @State private var pageLoadGeneration = AsyncLoadGenerationTracker()
    @State private var calendarLoadGeneration = AsyncLoadGenerationTracker()
    @State private var lastLoadedContentUpdatedAt: Date?
    @State private var lastRefreshAt: Date?
    @State private var isLoadingMoreHistory = false
    @State private var isLoadingCalendarMonth = false
    @State private var preparingShareSessionID: UUID?
    @State private var sharePreviewItem: WorkoutSharePreviewItem?
    @State private var errorMessage = ""
    @State private var showingError = false

    private var historyCalendar: Calendar { calendarSelection.calendar }
    private var selectedDayFilter: Date? { calendarSelection.selectedDay }

    private var historyBackgroundStore: AppBackgroundStore {
        appBackgroundStore ?? AppBackgroundStore(container: modelContext.container)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                WGJRootHeader("History", subtitle: "Completed sessions, volume, and best sets.") {
                    Button("Calendar") {
                        openWorkoutCalendar()
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityIdentifier("history-calendar-button")

                    Button("Hidden") {
                        showingArchivedWorkouts = true
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityIdentifier("history-hidden-button")
                }

                if let selectedDayFilter {
                    selectedDayFilterCard(selectedDayFilter)
                }

                if controller.sections.isEmpty {
                    WGJEmptyStateCard(
                        title: selectedDayFilter == nil ? "No completed workouts yet" : "No workouts on this day",
                        message: selectedDayFilter == nil
                            ? "Completed workouts will appear here."
                            : "No workouts were logged for this date.",
                        icon: "clock.arrow.trianglehead.counterclockwise.rotate.90"
                    )
                }

                ForEach(controller.sections) { section in
                    LazyVStack(alignment: .leading, spacing: 10) {
                        WGJCompactSectionHeader(section.title)

                        ForEach(section.cards) { card in
                            historyCard(card)
                        }
                    }
                }

                if selectedDayFilter == nil, controller.hasMorePages {
                    historyLoadMoreSentinel
                }
            }
            .padding(.top, 8)
            .padding(16)
        }
        .wgjScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showingWorkoutCalendar) {
            workoutCalendarSheet
        }
        .sheet(isPresented: $showingArchivedWorkouts, onDismiss: {
            Task {
                await reloadSnapshotIfNeeded(force: true)
            }
        }) {
            NavigationStack {
                HistoryArchivedWorkoutsSheet()
            }
            .wgjSheetSurface()
            .presentationDetents([.large])
        }
        .sheet(item: $sharePreviewItem) { item in
            WorkoutSharePreviewSheet(presentation: item.presentation)
        }
        .task(id: isTabActive) {
            guard isTabActive else { return }
            await reloadSnapshotIfNeeded(force: false, requiresActiveTab: true)
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .wgjWorkoutHistoryDidChange)
                .receive(on: RunLoop.main)
        ) { _ in
            handleWorkoutHistoryDidChange()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in
            refreshHistoryCalendarIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshHistoryCalendarIfNeeded() }
        }
        .onChange(of: selectedDayFilter) {
            Task {
                await reloadSnapshotIfNeeded(force: true, requiresActiveTab: true)
            }
        }
        .alert("History Error", isPresented: $showingError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private var workoutCalendarSheet: some View {
        let key = HistoryCalendarLoadKey(month: calendarSelection.displayedMonth, revision: controller.calendarRevision, calendar: historyCalendar)
        return NavigationStack {
            HistoryWorkoutCalendarSheet(
                displayedMonth: $calendarSelection.displayedMonth,
                selectedDay: $calendarSelection.selectedDay,
                workoutCountsByDay: controller.calendar == historyCalendar ? controller.calendarWorkoutCountsByDay : [:],
                isLoadingMonth: isLoadingCalendarMonth,
                calendar: historyCalendar,
                onClose: { showingWorkoutCalendar = false }
            )
        }
        .presentationDetents([.large])
        .task(id: key) {
            await loadCalendarMonthIfNeeded(key)
        }
    }

    private var historyLoadMoreSentinel: some View {
        HStack {
            Spacer()
            if isLoadingMoreHistory {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button("Load more workouts") {
                    Task { await loadMoreHistoryIfNeeded() }
                }
                .buttonStyle(WGJGhostButtonStyle())
            }
            Spacer()
        }
        .padding(.vertical, 12)
        .task(id: isTabActive ? controller.snapshotRevision : nil) {
            await loadMoreHistoryIfNeeded()
        }
        .accessibilityIdentifier("history-load-more-sentinel")
    }

    private func historyCard(_ card: HistorySessionCardData) -> some View {
        HistorySessionCardView(
            card: card,
            isPreparingShare: preparingShareSessionID == card.sessionID,
            onShare: { shareSession(card.sessionID) },
            onArchive: { archiveSession(card.sessionID) }
        )
        .equatable()
    }

    private func openWorkoutCalendar() {
        let referenceDate = selectedDayFilter
            ?? controller.newestWorkoutDate
            ?? Date()
        calendarSelection.showMonth(containing: referenceDate)
        showingWorkoutCalendar = true
    }

    private func selectedDayFilterCard(_ day: Date) -> some View {
        let dayStart = historyCalendar.startOfDay(for: day)
        let workoutCount = controller.calendar == historyCalendar
            ? controller.calendarWorkoutCountsByDay[dayStart, default: 0] : 0

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(day.formatted(Date.FormatStyle(date: .complete, calendar: historyCalendar, timeZone: historyCalendar.timeZone)))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(WGJTheme.textPrimary)

                Text("\(workoutCount) logged workout\(workoutCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(WGJTheme.textSecondary)
            }

            Spacer()

            Button("Show All") {
                calendarSelection.selectedDay = nil
            }
            .buttonStyle(WGJGhostButtonStyle())
        }
        .padding(14)
        .wgjCardContainer()
    }

    private func refreshHistoryCalendarIfNeeded() {
        guard calendarSelection.updateCalendar(.current) else { return }
        handleWorkoutHistoryDidChange()
    }

    private func archiveSession(_ id: UUID) {
        let backgroundStore = historyBackgroundStore
        Task.detached(priority: .utility) {
            do {
                try await backgroundStore.performWrite("history-overview.archive") { backgroundContext in
                    try WorkoutSessionRepository(modelContext: backgroundContext).archiveSession(id: id)
                }
                await markNeedsExplicitRefresh()
                await reloadSnapshotIfNeeded(force: true)
            } catch {
                await showError(error)
            }
        }
    }

    private func shareSession(_ id: UUID) {
        guard preparingShareSessionID == nil else { return }
        preparingShareSessionID = id
        let backgroundStore = historyBackgroundStore

        Task { @MainActor in
            defer { preparingShareSessionID = nil }
            do {
                let loadedSnapshot = try await backgroundStore.perform(
                    "history-overview.share-snapshot"
                ) { backgroundContext in
                    try WorkoutCompletionSnapshotBuilder.build(
                        sessionID: id,
                        modelContext: backgroundContext
                    )
                }
                guard let snapshot = loadedSnapshot else {
                    throw WorkoutSessionRepositoryError.sessionNotFound
                }

                sharePreviewItem = WorkoutSharePreviewItem(
                    presentation: WorkoutSharePresentation.make(snapshot: snapshot)
                )
            } catch {
                showError(error)
            }
        }
    }

    @MainActor
    private func markNeedsExplicitRefresh() {
        snapshotRefreshState.markNeedsExplicitRefresh()
    }

    private func handleWorkoutHistoryDidChange() {
        guard let trigger = snapshotRefreshState.workoutHistoryDidChange(
            isTabActive: isTabActive
        ) else { return }

        Task {
            guard isTabActive else { return }
            await reloadSnapshotIfNeeded(
                force: true,
                triggeredBy: trigger,
                requiresActiveTab: true
            )
        }
    }

    @MainActor
    private func showError(_ error: Error) {
        errorMessage = String(describing: error)
        showingError = true
    }

    @MainActor
    private func reloadSnapshotIfNeeded(
        force: Bool,
        triggeredBy trigger: HistorySnapshotRefreshTrigger? = nil,
        requiresActiveTab: Bool = false
    ) async {
        guard let reloadRequest = snapshotRefreshState.beginReload(
            triggeredBy: trigger,
            isTabActive: isTabActive,
            requiresActiveTab: requiresActiveTab
        ) else { return }

        await Task.yield()
        guard !Task.isCancelled,
              snapshotRefreshState.canContinueReload(
                reloadRequest,
                isTabActive: isTabActive
              )
        else { return }

        let currentContentUpdatedAt = await currentHistoryContentUpdatedAt()
        guard snapshotRefreshState.canContinueReload(
            reloadRequest,
            isTabActive: isTabActive
        ) else { return }
        guard force || TimestampedReloadPolicy.shouldReload(
            hasLoaded: hasLoadedSnapshot,
            needsExplicitRefresh: snapshotRefreshState.needsExplicitRefresh,
            currentContentUpdatedAt: currentContentUpdatedAt,
            lastLoadedContentUpdatedAt: lastLoadedContentUpdatedAt,
            lastRefreshAt: lastRefreshAt
        ) else {
            return
        }

        await reloadSnapshot(
            contentUpdatedAt: currentContentUpdatedAt,
            reloadRequest: reloadRequest
        )
    }

    @MainActor
    private func reloadSnapshot(
        contentUpdatedAt: Date?,
        reloadRequest: HistorySnapshotReloadRequest
    ) async {
        pageLoadGeneration.invalidate()
        isLoadingMoreHistory = false
        do {
            let loaded: HistoryOverviewLoadedSnapshot
            let dayFilter = selectedDayFilter
            let calendar = historyCalendar
            let backgroundStore = historyBackgroundStore
            loaded = try await backgroundStore.performRead("history-overview.snapshot.reload") { backgroundContext in
                try HistoryOverviewSnapshotLoader.load(
                    modelContext: backgroundContext,
                    selectedDayFilter: dayFilter,
                    pageSize: Self.historyPageSize,
                    calendar: calendar
                )
            }
            guard calendar == historyCalendar, snapshotRefreshState.finishReload(
                reloadRequest,
                isTabActive: isTabActive
            ) else { return }
            controller.apply(loaded)
            hasLoadedSnapshot = true
            lastLoadedContentUpdatedAt = contentUpdatedAt
            lastRefreshAt = .now
        } catch is CancellationError {
            return
        } catch {
            guard snapshotRefreshState.canContinueReload(
                reloadRequest,
                isTabActive: isTabActive
            ) else { return }
            errorMessage = String(describing: error)
            showingError = true
        }
    }

    @MainActor
    private func loadMoreHistoryIfNeeded() async {
        guard !Task.isCancelled, isTabActive, selectedDayFilter == nil else { return }
        guard controller.calendar == historyCalendar else {
            await reloadSnapshotIfNeeded(force: false, requiresActiveTab: true)
            return
        }
        guard HistoryPaginationRequestPolicy.shouldLoadMore(
                isLoading: isLoadingMoreHistory,
                hasMore: controller.hasMorePages
              ),
              let pageCursor = controller.pageCursor
        else {
            return
        }

        let loadGeneration = pageLoadGeneration.next()
        let calendar = historyCalendar
        isLoadingMoreHistory = true
        defer {
            if pageLoadGeneration.isCurrent(loadGeneration) {
                isLoadingMoreHistory = false
            }
        }

        do {
            let backgroundStore = historyBackgroundStore
            let baseSnapshotRevision = controller.snapshotRevision
            let loaded = try await backgroundStore.performRead("history-overview.snapshot.load-more") { backgroundContext in
                try HistoryOverviewSnapshotLoader.loadPage(
                    modelContext: backgroundContext,
                    after: pageCursor,
                    pageSize: Self.historyPageSize,
                    calendar: calendar
                )
            }
            guard !Task.isCancelled, isTabActive, selectedDayFilter == nil, calendar == historyCalendar,
                  pageLoadGeneration.isCurrent(loadGeneration) else { return }
            controller.applyAppendedPage(loaded, basedOn: baseSnapshotRevision)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, isTabActive, calendar == historyCalendar,
                  pageLoadGeneration.isCurrent(loadGeneration) else { return }
            errorMessage = String(describing: error)
            showingError = true
        }
    }

    @MainActor
    private func loadCalendarMonthIfNeeded(_ request: HistoryCalendarLoadKey) async {
        guard !Task.isCancelled, controller.calendarRevision == request.revision,
              controller.calendar == request.calendar, historyCalendar == request.calendar else { return }
        let generation = calendarLoadGeneration.next()
        isLoadingCalendarMonth = !controller.hasCalendarCounts(for: request.month)
        guard isLoadingCalendarMonth else { return }
        defer {
            if calendarLoadGeneration.isCurrent(generation) { isLoadingCalendarMonth = false }
        }

        do {
            let backgroundStore = historyBackgroundStore
            let counts = try await backgroundStore.performRead("history.calendar-month-counts") { backgroundContext in
                try HistoryOverviewSnapshotLoader.loadWorkoutCountsByDay(
                    modelContext: backgroundContext,
                    month: request.month,
                    calendar: request.calendar
                )
            }
            guard !Task.isCancelled, calendarLoadGeneration.isCurrent(generation),
                  controller.calendarRevision == request.revision, historyCalendar == request.calendar else { return }
            controller.mergeCalendarWorkoutCounts(counts, month: request.month)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, calendarLoadGeneration.isCurrent(generation),
                  controller.calendarRevision == request.revision, historyCalendar == request.calendar else { return }
            errorMessage = String(describing: error)
            showingError = true
        }
    }

    @MainActor
    private func currentHistoryContentUpdatedAt() async -> Date? {
        let backgroundStore = historyBackgroundStore
        return try? await backgroundStore.performRead("history-overview.latest-updated-at") { backgroundContext in
            try WorkoutSessionRepository(modelContext: backgroundContext).latestCompletedSessionUpdatedAt()
        }
    }
}

nonisolated struct HistoryMonthSection: Identifiable, Equatable, Sendable {
    let id: Date
    let title: String
    var cards: [HistorySessionCardData]
}

nonisolated struct HistorySessionCardData: Identifiable, Equatable, Sendable {
    let id: String
    let sessionID: UUID
    let updatedAtStamp: TimeInterval
    let name: String
    let dateText: String
    let durationText: String
    let volumeText: String
    let prsText: String
    let estimatedActiveCaloriesText: String?
    let estimatedActiveCaloriesAccessibilityLabel: String?
    let summaryRows: [HistorySessionSummaryRow]
    var isCardioOnly = false
}

nonisolated struct HistoryOverviewSessionSnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    let updatedAt: Date
    let name: String
    let startedAt: Date
    let endedAt: Date?
    let durationSeconds: Int
    let totalVolume: Double
    let prHitsCount: Int
    let estimatedActiveCaloriesText: String?
    let estimatedActiveCaloriesAccessibilityLabel: String?
    let summaryRows: [HistorySessionSummaryRow]
    var isCardioOnly = false

    var displayDate: Date {
        endedAt ?? startedAt
    }
}

@MainActor
@Observable
final class HistoryOverviewController {
    // SwiftUI can release this state synchronously inside a task-local scope.
    // Avoid the iOS <=26.2 isolated-deinit crash: swiftlang/swift#88036.
    nonisolated deinit { }

    private(set) var snapshotRevision: UInt64 = 0
    private(set) var calendarRevision: UInt64 = 0
    private(set) var calendar: Calendar?
    private(set) var sections: [HistoryMonthSection] = []
    private(set) var newestWorkoutDate: Date?
    private(set) var pageCursor: WorkoutSessionPageCursor?
    private(set) var calendarWorkoutCountsByDay: [Date: Int] = [:]
    @ObservationIgnored private var loadedSessionIDs: Set<UUID> = []
    private var loadedCalendarMonths: Set<Date> = []

    var hasMorePages: Bool { pageCursor != nil }

    func apply(_ loaded: HistoryOverviewLoadedSnapshot) {
        snapshotRevision &+= 1
        calendarRevision &+= 1
        calendar = loaded.page.calendar
        sections = loaded.page.sections
        newestWorkoutDate = loaded.page.newestWorkoutDate
        pageCursor = loaded.page.nextCursor
        loadedSessionIDs = Set(sections.flatMap { $0.cards.map(\.sessionID) })
        calendarWorkoutCountsByDay = loaded.calendarWorkoutCountsByDay
        loadedCalendarMonths = [loaded.calendarMonth]
    }

    @discardableResult
    func applyAppendedPage(_ page: HistoryOverviewPage, basedOn revision: UInt64) -> Bool {
        guard snapshotRevision == revision, page.calendar == calendar else { return false }
        snapshotRevision &+= 1
        pageCursor = page.nextCursor
        for var section in page.sections {
            section.cards = section.cards.filter { loadedSessionIDs.insert($0.sessionID).inserted }
            guard !section.cards.isEmpty else { continue }
            if sections.last?.id == section.id {
                sections[sections.count - 1].cards.append(contentsOf: section.cards)
            } else {
                sections.append(section)
            }
        }
        return true
    }

    func hasCalendarCounts(for month: Date) -> Bool {
        loadedCalendarMonths.contains(month)
    }

    func mergeCalendarWorkoutCounts(_ counts: [Date: Int], month: Date) {
        calendarWorkoutCountsByDay.merge(counts) { _, new in new }
        loadedCalendarMonths.insert(month)
    }
}

nonisolated struct HistoryOverviewLoadedSnapshot: Sendable {
    let page: HistoryOverviewPage
    let calendarWorkoutCountsByDay: [Date: Int]
    let calendarMonth: Date
}

nonisolated struct HistoryOverviewPage: Sendable {
    let sections: [HistoryMonthSection]
    let newestWorkoutDate: Date?
    let nextCursor: WorkoutSessionPageCursor?
    let calendar: Calendar
}

nonisolated enum HistoryOverviewSnapshotLoader {
    nonisolated static func load(
        modelContext: ModelContext,
        selectedDayFilter: Date?,
        pageSize: Int,
        calendar: Calendar = .current
    ) throws -> HistoryOverviewLoadedSnapshot {
        let repository = WorkoutSessionRepository(modelContext: modelContext)
        let caloriePresentationPolicy = caloriePresentationPolicy(modelContext: modelContext)
        let completedSessions: [HistoryOverviewSessionSnapshot]
        let hasMorePages: Bool
        if let selectedDayFilter {
            completedSessions = try snapshots(
                from: repository.completedSessions(onDay: selectedDayFilter, calendar: calendar),
                repository: repository,
                caloriePresentationPolicy: caloriePresentationPolicy
            )
            hasMorePages = false
        } else {
            let page = try repository.completedSessions(after: nil, limit: pageSize + 1)
            completedSessions = try snapshots(
                from: Array(page.prefix(pageSize)),
                repository: repository,
                caloriePresentationPolicy: caloriePresentationPolicy
            )
            hasMorePages = page.count > pageSize
        }
        let page = HistoryOverviewSnapshotBuilder.buildPage(sessions: completedSessions, hasMore: hasMorePages, calendar: calendar)
        let referenceDate = selectedDayFilter ?? page.newestWorkoutDate ?? Date()
        let month = calendar.dateInterval(of: .month, for: referenceDate)?.start ?? referenceDate
        let counts = try repository.completedWorkoutCountsByDay(inMonthContaining: month, calendar: calendar)
        return HistoryOverviewLoadedSnapshot(
            page: page,
            calendarWorkoutCountsByDay: counts,
            calendarMonth: month
        )
    }

    nonisolated static func loadPage(
        modelContext: ModelContext,
        after cursor: WorkoutSessionPageCursor,
        pageSize: Int,
        calendar: Calendar = .current
    ) throws -> HistoryOverviewPage {
        let repository = WorkoutSessionRepository(modelContext: modelContext)
        let caloriePresentationPolicy = caloriePresentationPolicy(modelContext: modelContext)
        let page = try repository.completedSessions(after: cursor, limit: pageSize + 1)
        let pageSessions = try snapshots(
            from: Array(page.prefix(pageSize)),
            repository: repository,
            caloriePresentationPolicy: caloriePresentationPolicy
        )
        return HistoryOverviewSnapshotBuilder.buildPage(sessions: pageSessions, hasMore: page.count > pageSize, calendar: calendar)
    }

    nonisolated static func loadWorkoutCountsByDay(
        modelContext: ModelContext,
        month: Date,
        calendar: Calendar
    ) throws -> [Date: Int] {
        try WorkoutSessionRepository(modelContext: modelContext)
            .completedWorkoutCountsByDay(inMonthContaining: month, calendar: calendar)
    }

    nonisolated private static func snapshots(
        from sessions: [WorkoutSession],
        repository: WorkoutSessionRepository,
        caloriePresentationPolicy: WorkoutCaloriePresentationPolicy
    ) throws -> [HistoryOverviewSessionSnapshot] {
        let sessionIDs = Set(sessions.map(\.id))
        let exercises = try repository.sessionExercises(sessionIDs: sessionIDs)
        let catalogIDs = Set(exercises.map(\.catalogExerciseUUID))
        let addedWeightIDs = try repository.addedWeightExerciseIDs(catalogIDs)
        let assistanceIDs = try repository.assistanceExerciseIDs(catalogIDs)
        let exercisesBySessionID = Dictionary(grouping: exercises, by: \.sessionID)
        let setsBySessionExerciseID = Dictionary(
            grouping: try repository.sessionSets(sessionExerciseIDs: Set(exercises.map(\.id))),
            by: \.sessionExerciseID
        )
        let cardioBlocksBySessionID = Dictionary(
            grouping: try repository.sessionCardioBlocks(sessionIDs: sessionIDs),
            by: \.sessionID
        )
        return sessions.map { session in
            let exercises = exercisesBySessionID[session.id, default: []]
            let cardio = cardioBlocksBySessionID[session.id, default: []]
            let rows = HistorySessionSummaryBuilder.rows(
                for: exercises,
                cardioBlocks: cardio,
                setsBySessionExerciseID: setsBySessionExerciseID,
                addedWeightIDs: addedWeightIDs, assistanceIDs: assistanceIDs
            )
            return HistoryOverviewSessionSnapshot(
                session: session,
                summaryRows: rows,
                calorieMetric: caloriePresentationPolicy.metric(
                    estimatedActiveCalories: session.estimatedActiveCalories,
                    calorieEstimateVersion: session.calorieEstimateVersion
                ),
                isCardioOnly: exercises.isEmpty && !cardio.isEmpty
            )
        }
    }

    nonisolated private static func caloriePresentationPolicy(
        modelContext: ModelContext
    ) -> WorkoutCaloriePresentationPolicy {
        let calorieProfile = try? ProfileRepository(modelContext: modelContext)
            .currentProfile()?
            .calorieProfileSnapshot
        return WorkoutCaloriePresentationPolicy(profile: calorieProfile)
    }
}

nonisolated enum HistoryOverviewSnapshotBuilder {
    static func buildPage(
        sessions: [HistoryOverviewSessionSnapshot],
        hasMore: Bool,
        calendar: Calendar = .current
    ) -> HistoryOverviewPage {
        // Capture the cursor from the fetched page before filtering duplicates on append.
        let nextCursor = hasMore ? sessions.last.map {
            WorkoutSessionPageCursor(completedAt: $0.displayDate, sessionID: $0.id)
        } : nil
        let ordered = sessions.sorted { lhs, rhs in
            lhs.displayDate > rhs.displayDate
        }
        let byMonth = Dictionary(grouping: ordered) { session in
            calendar.dateInterval(of: .month, for: session.displayDate)?.start ?? session.displayDate
        }
        let monthFormat = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).year().month(.wide)
        let cardDateFormat = Date.FormatStyle(date: .abbreviated, time: .shortened, calendar: calendar, timeZone: calendar.timeZone)
        let sections = byMonth.keys.sorted(by: >).map { month in
            HistoryMonthSection(
                id: month,
                title: month.formatted(monthFormat),
                cards: byMonth[month, default: []].map { makeCardData($0, dateFormat: cardDateFormat) }
            )
        }
        return HistoryOverviewPage(sections: sections, newestWorkoutDate: ordered.first?.displayDate, nextCursor: nextCursor, calendar: calendar)
    }

    nonisolated private static func makeCardData(_ session: HistoryOverviewSessionSnapshot, dateFormat: Date.FormatStyle) -> HistorySessionCardData {
        HistorySessionCardData(
            id: session.id.uuidString,
            sessionID: session.id,
            updatedAtStamp: session.updatedAt.timeIntervalSinceReferenceDate,
            name: session.name,
            dateText: session.displayDate.formatted(dateFormat),
            durationText: formattedDuration(session.durationSeconds),
            volumeText: formattedVolume(session.totalVolume),
            prsText: "\(session.prHitsCount) PR\(session.prHitsCount == 1 ? "" : "s")",
            estimatedActiveCaloriesText: session.estimatedActiveCaloriesText,
            estimatedActiveCaloriesAccessibilityLabel: session.estimatedActiveCaloriesAccessibilityLabel,
            summaryRows: session.summaryRows,
            isCardioOnly: session.isCardioOnly
        )
    }

    nonisolated private static func formattedDuration(_ seconds: Int) -> String {
        let mins = max(0, seconds) / 60
        let hours = mins / 60
        let remMins = mins % 60
        if hours > 0 {
            return "\(hours)h \(remMins)m"
        }
        return "\(remMins)m"
    }

    nonisolated private static func formattedVolume(_ volume: Double) -> String {
        if volume == 0 {
            return "0 kg"
        }
        return "\(WGJFormatters.integerString(volume)) kg"
    }
}

extension HistoryOverviewSessionSnapshot {
    nonisolated init(
        session: WorkoutSession,
        summaryRows: [HistorySessionSummaryRow],
        calorieMetric: WorkoutCalorieMetricPresentation?,
        isCardioOnly: Bool
    ) {
        self.init(
            id: session.id,
            updatedAt: session.updatedAt,
            name: session.name,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            durationSeconds: session.durationSeconds,
            totalVolume: session.totalVolume,
            prHitsCount: session.prHitsCount,
            estimatedActiveCaloriesText: calorieMetric?.text,
            estimatedActiveCaloriesAccessibilityLabel: calorieMetric?.accessibilityLabel,
            summaryRows: summaryRows,
            isCardioOnly: isCardioOnly
        )
    }
}

private struct HistorySessionCardView: View, Equatable {
    let card: HistorySessionCardData
    let isPreparingShare: Bool
    let onShare: () -> Void
    let onArchive: () -> Void

    static func == (lhs: HistorySessionCardView, rhs: HistorySessionCardView) -> Bool {
        lhs.card == rhs.card
            && lhs.isPreparingShare == rhs.isPreparingShare
    }

    var body: some View {
        NavigationLink {
            HistoryDetailView(sessionID: card.sessionID)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(WGJTheme.textPrimary)
                            .lineLimit(2)

                        Text(card.dateText)
                            .font(.headline)
                            .foregroundStyle(WGJTheme.textSecondary)
                    }

                    Spacer()

                    WGJActionMenuButton("Workout Actions", usesPlainButtonStyle: false) {
                        Button(action: onShare) {
                            Label(
                                isPreparingShare ? "Preparing Story" : "Share Workout",
                                systemImage: isPreparingShare ? "hourglass" : "square.and.arrow.up"
                            )
                        }
                        .disabled(isPreparingShare)
                        .accessibilityIdentifier("history-session-share-button")

                        Button(action: onArchive) {
                            Label("Hide", systemImage: "archivebox")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.headline)
                    }
                    .buttonStyle(WGJIconButtonStyle(tint: WGJTheme.accentBlue, background: WGJTheme.field))
                    .foregroundStyle(WGJTheme.accentBlue)
                    .accessibilityLabel("Workout Actions")
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        WGJMetricPill(systemImage: "clock.fill", value: card.durationText)
                        if !card.isCardioOnly {
                            WGJMetricPill(systemImage: "scalemass.fill", value: card.volumeText)
                            WGJMetricPill(systemImage: "trophy.fill", value: card.prsText, tint: WGJTheme.accentGold)
                        }
                        estimatedActiveCaloriesMetric
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            WGJMetricPill(systemImage: "clock.fill", value: card.durationText)
                            if !card.isCardioOnly {
                                WGJMetricPill(systemImage: "scalemass.fill", value: card.volumeText)
                            }
                        }
                        HStack(spacing: 16) {
                            if !card.isCardioOnly {
                                WGJMetricPill(systemImage: "trophy.fill", value: card.prsText, tint: WGJTheme.accentGold)
                            }
                            estimatedActiveCaloriesMetric
                        }
                    }
                }

                summarySection
            }
            .padding(14)
            .wgjCardContainer(strong: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("history-session-card")
    }

    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                summaryActivityHeader
                summaryResultHeader
            }

            ForEach(card.summaryRows) { row in
                HStack(alignment: .top, spacing: 10) {
                    summaryExerciseValue(row)
                    summaryBestSetValue(row.bestSet)
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var estimatedActiveCaloriesMetric: some View {
        if let text = card.estimatedActiveCaloriesText,
           let accessibilityLabel = card.estimatedActiveCaloriesAccessibilityLabel {
            WGJMetricPill(
                systemImage: "flame.fill",
                value: text,
                tint: WGJTheme.warning
            )
            .accessibilityLabel(accessibilityLabel)
        }
    }

    private var summaryActivityHeader: some View {
        Text("Activity")
            .font(.headline.weight(.semibold))
            .foregroundStyle(WGJTheme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryResultHeader: some View {
        Text("Result")
            .font(.headline.weight(.semibold))
            .foregroundStyle(WGJTheme.textPrimary)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func summaryExerciseValue(_ row: HistorySessionSummaryRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.exercise)
                .font(.body)
                .foregroundStyle(WGJTheme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if let supportingText = row.supportingText {
                Text(supportingText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(WGJTheme.accentCyan)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summaryBestSetValue(_ value: String) -> some View {
        Text(value)
            .font(.body.weight(.medium))
            .foregroundStyle(WGJTheme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .fixedSize(horizontal: true, vertical: false)
    }

}

nonisolated enum HistorySessionSummaryBuilder {
    nonisolated static func rows(for session: WorkoutSession) -> [HistorySessionSummaryRow] {
        let exercises = (session.exercises ?? []).sorted { $0.sortOrder < $1.sortOrder }
        let strengthRows = exercises.enumerated().map { index, exercise in
            let sets = (exercise.sets ?? []).sorted { $0.sortOrder < $1.sortOrder }
            let setCounts = setCounts(for: sets)
            return HistorySessionSummaryRow(
                id: index,
                exercise: "\(setCounts.working) x \(exercise.exerciseNameSnapshot)",
                supportingText: warmupSummary(count: setCounts.warmup),
                bestSet: WorkoutMetricsService.bestSetText(for: sets)
            )
        }
        let mainCardioRows = cardioRows(
            (session.cardioBlocks ?? [])
                .filter { $0.role == .main }
                .sorted(by: cardioSort),
            startingAt: strengthRows.count
        )
        return strengthRows + mainCardioRows
    }

    nonisolated static func rows(
        for exercises: [WorkoutSessionExercise],
        cardioBlocks: [WorkoutSessionCardioBlock],
        repository: WorkoutSessionRepository
    ) throws -> [HistorySessionSummaryRow] {
        let setsBySessionExerciseID = Dictionary(
            grouping: try repository.sessionSets(sessionExerciseIDs: Set(exercises.map(\.id))),
            by: \.sessionExerciseID
        )
        return rows(
            for: exercises,
            cardioBlocks: cardioBlocks,
            setsBySessionExerciseID: setsBySessionExerciseID,
            addedWeightIDs: try repository.addedWeightExerciseIDs(Set(exercises.map(\.catalogExerciseUUID))),
            assistanceIDs: try repository.assistanceExerciseIDs(Set(exercises.map(\.catalogExerciseUUID)))
        )
    }

    nonisolated static func rows(
        for exercises: [WorkoutSessionExercise],
        cardioBlocks: [WorkoutSessionCardioBlock],
        setsBySessionExerciseID: [UUID: [WorkoutSessionSet]],
        addedWeightIDs: Set<String> = [], assistanceIDs: Set<String> = []
    ) -> [HistorySessionSummaryRow] {
        let strengthRows = exercises.enumerated().map { index, exercise in
            let sets = setsBySessionExerciseID[exercise.id, default: []]
            let setCounts = setCounts(for: sets)
            return HistorySessionSummaryRow(
                id: index,
                exercise: "\(setCounts.working) x \(exercise.exerciseNameSnapshot)",
                supportingText: warmupSummary(count: setCounts.warmup),
                bestSet: WorkoutMetricsService.bestSetText(for: sets, usesAddedWeight: addedWeightIDs.contains(exercise.catalogExerciseUUID), usesAssistance: assistanceIDs.contains(exercise.catalogExerciseUUID))
            )
        }
        let mainCardioRows = cardioRows(
            cardioBlocks
                .filter { $0.role == .main }
                .sorted(by: cardioSort),
            startingAt: strengthRows.count
        )
        return strengthRows + mainCardioRows
    }

    private nonisolated static func setCounts(
        for sets: [WorkoutSessionSet]
    ) -> (working: Int, warmup: Int) {
        let warmupCount = sets.filter(\.isWarmup).count
        return (sets.count - warmupCount, warmupCount)
    }

    private nonisolated static func warmupSummary(count: Int) -> String? {
        count > 0 ? "\(count) warm-up" : nil
    }

    private nonisolated static func cardioRows(
        _ cardioBlocks: [WorkoutSessionCardioBlock],
        startingAt offset: Int
    ) -> [HistorySessionSummaryRow] {
        cardioBlocks.enumerated().map { index, cardio in
            let profile = WorkoutCardioTrackingProfileResolver.resolved(
                storedProfile: cardio.trackingProfile,
                identity: "\(cardio.catalogExerciseUUID) \(cardio.exerciseNameSnapshot)",
                hasDistance: cardio.actualDistanceMeters != nil || cardio.targetDistanceMeters != nil
            )
            let summary = WorkoutCardioResultSummaryFormatter.summary(
                durationSeconds: cardio.actualDurationSeconds,
                distanceMeters: cardio.actualDistanceMeters,
                displayUnit: cardio.preferredDistanceUnit ?? .kilometers,
                profile: profile,
                inclinePercent: cardio.inclinePercent,
                resistanceLevel: cardio.resistanceLevel,
                notes: cardio.cardioNotes
            )
            let result = summary.metrics.prefix(2).map(\.value).joined(separator: " · ")
            return HistorySessionSummaryRow(
                id: offset + index,
                exercise: cardio.exerciseNameSnapshot,
                bestSet: cardio.isCompleted
                    ? (result.isEmpty ? String(localized: "Complete") : result)
                    : String(localized: "Not finished")
            )
        }
    }

    private nonisolated static func cardioSort(
        _ lhs: WorkoutSessionCardioBlock,
        _ rhs: WorkoutSessionCardioBlock
    ) -> Bool {
        if lhs.role.sortOrder == rhs.role.sortOrder {
            return lhs.sortOrder < rhs.sortOrder
        }
        return lhs.role.sortOrder < rhs.role.sortOrder
    }
}

nonisolated struct HistorySessionSummaryRow: Identifiable, Equatable, Sendable {
    let id: Int
    let exercise: String
    let supportingText: String?
    let bestSet: String

    nonisolated init(
        id: Int,
        exercise: String,
        supportingText: String? = nil,
        bestSet: String
    ) {
        self.id = id
        self.exercise = exercise
        self.supportingText = supportingText
        self.bestSet = bestSet
    }
}

private struct HistoryArchivedWorkoutsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appBackgroundStore) private var appBackgroundStore

    @State private var archivedSessions: [ArchivedWorkoutSnapshot] = []
    @State private var pendingDeletion: ArchivedWorkoutDeletionCandidate?
    @State private var errorMessage = ""
    @State private var showingError = false

    private var historyBackgroundStore: AppBackgroundStore {
        appBackgroundStore ?? AppBackgroundStore(container: modelContext.container)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if archivedSessions.isEmpty {
                    WGJEmptyStateCard(
                        title: "No hidden workouts",
                        message: "Hidden workouts appear here and can be restored anytime.",
                        icon: "archivebox"
                    )
                } else {
                    ForEach(archivedSessions, id: \.id) { session in
                        archivedSessionCard(session)
                    }
                }
            }
            .padding(.top, 8)
            .padding(16)
        }
        .wgjScreenBackground()
        .navigationTitle("Hidden Workouts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .confirmationDialog(
            "Delete hidden workout?",
            isPresented: pendingDeletionPresented,
            titleVisibility: .visible
        ) {
            Button("Delete Workout", role: .destructive) {
                guard let pendingDeletion else { return }
                deleteSession(pendingDeletion.id)
            }

            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("This permanently removes the workout from history.")
        }
        .task {
            await loadArchivedSessions()
        }
        .alert("History Error", isPresented: $showingError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    private func archivedSessionCard(_ session: ArchivedWorkoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WGJTheme.textPrimary)
                .lineLimit(2)

            Text((session.endedAt ?? session.startedAt).formatted(date: .abbreviated, time: .shortened))
                .font(.headline)
                .foregroundStyle(WGJTheme.textSecondary)

            HStack(spacing: 12) {
                WGJMetricPill(systemImage: "clock.fill", value: formattedDuration(session.durationSeconds))
                WGJMetricPill(systemImage: "scalemass.fill", value: formattedVolume(session.totalVolume))
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    restoreWorkoutButton(for: session)
                    deleteWorkoutButton(for: session)
                }

                VStack(spacing: 10) {
                    restoreWorkoutButton(for: session)
                    deleteWorkoutButton(for: session)
                }
            }
        }
        .padding(14)
        .wgjCardContainer(strong: true)
        .accessibilityIdentifier("history-hidden-session-card")
    }

    private var pendingDeletionPresented: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    pendingDeletion = nil
                }
            }
        )
    }

    private func restoreWorkoutButton(for session: ArchivedWorkoutSnapshot) -> some View {
        Button {
            restoreSession(session.id)
        } label: {
            Label("Restore Workout", systemImage: "arrow.uturn.backward")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(WGJPrimaryButtonStyle())
        .accessibilityIdentifier("history-hidden-restore-button")
    }

    private func deleteWorkoutButton(for session: ArchivedWorkoutSnapshot) -> some View {
        Button {
            pendingDeletion = ArchivedWorkoutDeletionCandidate(id: session.id)
        } label: {
            Label("Delete Permanently", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(WGJDestructiveButtonStyle())
        .accessibilityIdentifier("history-hidden-delete-button")
    }

    @MainActor
    private func loadArchivedSessions() async {
        do {
            let backgroundStore = historyBackgroundStore
            archivedSessions = try await backgroundStore.performRead("history-hidden.snapshot") { backgroundContext in
                try Self.loadArchivedSnapshots(modelContext: backgroundContext)
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = String(describing: error)
            showingError = true
        }
    }

    private func restoreSession(_ sessionID: UUID) {
        let backgroundStore = historyBackgroundStore
        Task.detached(priority: .utility) {
            do {
                try await backgroundStore.performWrite("history-hidden.restore") { backgroundContext in
                    try WorkoutSessionRepository(modelContext: backgroundContext).restoreArchivedSession(id: sessionID)
                }
                await removeArchivedSession(id: sessionID)
            } catch {
                await showError(error)
            }
        }
    }

    private func deleteSession(_ sessionID: UUID) {
        let backgroundStore = historyBackgroundStore
        Task.detached(priority: .utility) {
            do {
                let activityIDs = try await backgroundStore.performWrite("history-hidden.delete") { backgroundContext in
                    let repository = WorkoutSessionRepository(modelContext: backgroundContext)
                    let identities = Set(try repository.sessionCardioBlocks(sessionID: sessionID).map(\.id))
                    try repository.deleteSession(id: sessionID)
                    return identities
                }
                await removeDeletedArchivedSession(id: sessionID)
                try await CardioRouteStore.shared.delete(sessionID: sessionID, activityIDs: activityIDs)
            } catch {
                await showError(error)
            }
        }
    }

    @MainActor
    private func removeArchivedSession(id sessionID: UUID) {
        archivedSessions.removeAll { $0.id == sessionID }
    }

    @MainActor
    private func removeDeletedArchivedSession(id sessionID: UUID) {
        archivedSessions.removeAll { $0.id == sessionID }
        pendingDeletion = nil
    }

    @MainActor
    private func showError(_ error: Error) {
        errorMessage = String(describing: error)
        showingError = true
    }

    nonisolated private static func loadArchivedSnapshots(
        modelContext: ModelContext
    ) throws -> [ArchivedWorkoutSnapshot] {
        try WorkoutSessionRepository(modelContext: modelContext).archivedSessions().map {
            ArchivedWorkoutSnapshot(
                id: $0.id,
                name: $0.name,
                startedAt: $0.startedAt,
                endedAt: $0.endedAt,
                durationSeconds: $0.durationSeconds,
                totalVolume: $0.totalVolume
            )
        }
    }

    private func formattedDuration(_ seconds: Int) -> String {
        let mins = max(0, seconds) / 60
        let hours = mins / 60
        let remMins = mins % 60
        if hours > 0 {
            return "\(hours)h \(remMins)m"
        }
        return "\(remMins)m"
    }

    private func formattedVolume(_ volume: Double) -> String {
        if volume == 0 {
            return "0 kg"
        }
        return "\(WGJFormatters.integerString(volume)) kg"
    }
}

private struct ArchivedWorkoutSnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let startedAt: Date
    let endedAt: Date?
    let durationSeconds: Int
    let totalVolume: Double
}

private struct ArchivedWorkoutDeletionCandidate: Identifiable {
    let id: UUID
}

private struct HistoryWorkoutCalendarSheet: View {
    @Binding var displayedMonth: Date
    @Binding var selectedDay: Date?

    let workoutCountsByDay: [Date: Int]
    let isLoadingMonth: Bool
    let calendar: Calendar
    let onClose: () -> Void

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let startIndex = max(0, calendar.firstWeekday - 1)
        return Array(symbols[startIndex...]) + Array(symbols[..<startIndex])
    }

    private var monthTitle: String {
        displayedMonth.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).year().month(.wide))
    }

    private var gridDays: [HistoryCalendarDay] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }

        let monthStart = monthInterval.start
        let dayCount = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 0
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingSlots = (firstWeekday - calendar.firstWeekday + 7) % 7

        var days = (0..<leadingSlots).map { index in
            HistoryCalendarDay.placeholder("leading-\(displayedMonth.timeIntervalSinceReferenceDate)-\(index)")
        }

        for offset in 0..<dayCount {
            guard let date = calendar.date(byAdding: .day, value: offset, to: monthStart) else { continue }
            let dayStart = calendar.startOfDay(for: date)
            days.append(
                HistoryCalendarDay(
                    id: "day-\(dayStart.timeIntervalSinceReferenceDate)",
                    date: dayStart,
                    workoutCount: workoutCountsByDay[dayStart, default: 0],
                    isToday: calendar.isDateInToday(dayStart),
                    isSelected: selectedDay.map { calendar.isDate($0, inSameDayAs: dayStart) } ?? false
                )
            )
        }

        let trailingPlaceholderCount = (7 - (days.count % 7)) % 7
        for index in 0..<trailingPlaceholderCount {
            days.append(
                .placeholder("trailing-\(displayedMonth.timeIntervalSinceReferenceDate)-\(index)")
            )
        }

        return days
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button {
                        moveMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityLabel("Previous month")

                    Spacer()

                    VStack(spacing: 2) {
                        Text("Workout Calendar")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WGJTheme.textSecondary)

                        HStack(spacing: 8) {
                            Text(monthTitle)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(WGJTheme.textPrimary)

                            if isLoadingMonth {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }

                    Spacer()

                    Button {
                        moveMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(WGJGhostButtonStyle())
                    .accessibilityLabel("Next month")
                }

                Text("Logged days are highlighted. Darker days have more workouts.")
                    .font(.subheadline)
                    .foregroundStyle(WGJTheme.textSecondary)

                VStack(spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                        ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                            Text(symbol.uppercased())
                                .font(.caption.weight(.bold))
                                .foregroundStyle(WGJTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                        }

                        ForEach(gridDays) { day in
                            calendarDayButton(day)
                        }
                    }
                }
                .padding(14)
                .wgjCardContainer(strong: true)

                HStack {
                    Button("Show All") {
                        selectedDay = nil
                    }
                    .buttonStyle(WGJGhostButtonStyle())

                    Spacer()

                    Button("Done") {
                        onClose()
                    }
                    .buttonStyle(WGJPrimaryButtonStyle())
                }
            }
            .padding(16)
        }
        .wgjSheetSurface()
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") {
                    onClose()
                }
            }
        }
    }

    @ViewBuilder
    private func calendarDayButton(_ day: HistoryCalendarDay) -> some View {
        if let date = day.date {
            Button {
                if let selectedDay, calendar.isDate(selectedDay, inSameDayAs: date) {
                    self.selectedDay = nil
                } else {
                    selectedDay = date
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(dayBackground(for: day))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(dayBorder(for: day), lineWidth: day.isToday ? 1.4 : 1)
                        }

                    VStack(spacing: 0) {
                        Spacer(minLength: 0)

                        Text("\(calendar.component(.day, from: date))")
                            .font(.headline.weight(day.isSelected ? .bold : .semibold))
                            .foregroundStyle(day.isSelected ? WGJTheme.textInverse : WGJTheme.textPrimary)

                        Spacer(minLength: 0)

                        if day.workoutCount > 0 {
                            Capsule(style: .continuous)
                                .fill(day.isSelected ? WGJTheme.textInverse : workoutMarkerColor(for: day))
                                .frame(width: workoutMarkerWidth(for: day), height: 6)
                                .padding(.bottom, 8)
                        } else {
                            Color.clear
                                .frame(height: 14)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel(for: day, date: date))
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
        }
    }

    private func dayBackground(for day: HistoryCalendarDay) -> Color {
        if day.isSelected {
            return WGJTheme.accentBlue.opacity(0.92)
        }
        switch activityLevel(for: day.workoutCount) {
        case 4:
            return WGJTheme.accentBlue.opacity(0.46)
        case 3:
            return WGJTheme.accentBlue.opacity(0.34)
        case 2:
            return WGJTheme.accentBlue.opacity(0.22)
        case 1:
            return WGJTheme.accentBlue.opacity(0.12)
        default:
            return WGJTheme.field.opacity(0.54)
        }
    }

    private func dayBorder(for day: HistoryCalendarDay) -> Color {
        if day.isSelected {
            return Color.white.opacity(0.18)
        }
        if day.isToday {
            return WGJTheme.accentCyan.opacity(0.42)
        }
        switch activityLevel(for: day.workoutCount) {
        case 4:
            return WGJTheme.accentBlue.opacity(0.54)
        case 3:
            return WGJTheme.accentBlue.opacity(0.46)
        case 2:
            return WGJTheme.accentBlue.opacity(0.38)
        case 1:
            return WGJTheme.accentBlue.opacity(0.28)
        default:
            return WGJTheme.outline.opacity(0.68)
        }
    }

    private func moveMonth(by value: Int) {
        guard let moved = calendar.date(byAdding: .month, value: value, to: displayedMonth) else { return }
        displayedMonth = calendar.dateInterval(of: .month, for: moved)?.start ?? moved
    }

    private func activityLevel(for workoutCount: Int) -> Int {
        switch workoutCount {
        case ...0:
            return 0
        case 1:
            return 1
        case 2:
            return 2
        case 3:
            return 3
        default:
            return 4
        }
    }

    private func workoutMarkerColor(for day: HistoryCalendarDay) -> Color {
        switch activityLevel(for: day.workoutCount) {
        case 4:
            return WGJTheme.accentBlue
        case 3:
            return WGJTheme.accentBlue.opacity(0.86)
        case 2:
            return WGJTheme.accentBlue.opacity(0.74)
        default:
            return WGJTheme.accentBlue.opacity(0.62)
        }
    }

    private func workoutMarkerWidth(for day: HistoryCalendarDay) -> CGFloat {
        switch activityLevel(for: day.workoutCount) {
        case 4:
            return 22
        case 3:
            return 18
        case 2:
            return 14
        default:
            return 10
        }
    }

    private func accessibilityLabel(for day: HistoryCalendarDay, date: Date) -> String {
        var parts = [date.formatted(Date.FormatStyle(date: .complete, calendar: calendar, timeZone: calendar.timeZone))]
        if day.workoutCount > 0 {
            parts.append(day.workoutCount == 1 ? "1 workout logged" : "\(day.workoutCount) workouts logged")
        } else {
            parts.append("No workouts logged")
        }
        if day.isToday {
            parts.append("Today")
        }
        if day.isSelected {
            parts.append("Selected")
        }
        return parts.joined(separator: ", ")
    }
}

private struct HistoryCalendarDay: Identifiable {
    let id: String
    let date: Date?
    let workoutCount: Int
    let isToday: Bool
    let isSelected: Bool

    static func placeholder(_ id: String) -> HistoryCalendarDay {
        HistoryCalendarDay(id: id, date: nil, workoutCount: 0, isToday: false, isSelected: false)
    }
}

#Preview {
    NavigationStack {
        HistoryOverviewView()
    }
    .wgjPreviewModelContainer()
}
