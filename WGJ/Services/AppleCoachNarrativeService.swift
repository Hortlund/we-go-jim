import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

actor AppleCoachNarrativeService {
    nonisolated static let recapRefreshMaxAge: TimeInterval = 60 * 60

    nonisolated struct RecapGenerationInput: Equatable, Sendable {
        let snapshot: WeeklyCoachInsightSnapshot
    }

    nonisolated struct FollowUpGenerationInput: Equatable, Sendable {
        let kind: CoachFollowUpKind
        let snapshot: WeeklyCoachInsightSnapshot
    }

    typealias RecapGenerator = @Sendable (RecapGenerationInput) async throws -> CoachNarrativeSummary?
    typealias FollowUpGenerator = @Sendable (FollowUpGenerationInput) async throws -> CoachNarrativeSummary?

    private let cache: any CoachNarrativeCaching
    private let availabilityProvider: @Sendable () -> Bool
    private let recapGenerator: RecapGenerator
    private let followUpGenerator: FollowUpGenerator
    private struct SharedResolution: Sendable {
        let summary: CoachNarrativeSummary
    }

    private final class SharedResolutionAwaitState: @unchecked Sendable {
        private enum Completion {
            case success(SharedResolution)
            case failure(Error)
        }

        private let lock = NSLock()
        private var continuation: CheckedContinuation<SharedResolution, Error>?
        private var pendingCompletion: Completion?
        private var cancelled = false

        var wasCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func setContinuation(_ continuation: CheckedContinuation<SharedResolution, Error>) {
            let completion: Completion?
            lock.lock()
            if let pendingCompletion {
                completion = pendingCompletion
                self.pendingCompletion = nil
            } else {
                completion = nil
                self.continuation = continuation
            }
            lock.unlock()

            if let completion {
                resume(continuation, with: completion)
            }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
            complete(.failure(CancellationError()))
        }

        func resume(returning resolution: SharedResolution) {
            complete(.success(resolution))
        }

        func resume(throwing error: Error) {
            complete(.failure(error))
        }

        private func complete(_ completion: Completion) {
            let continuation: CheckedContinuation<SharedResolution, Error>?
            lock.lock()
            if let currentContinuation = self.continuation {
                continuation = currentContinuation
                self.continuation = nil
            } else if pendingCompletion == nil {
                pendingCompletion = completion
                continuation = nil
            } else {
                continuation = nil
            }
            lock.unlock()

            if let continuation {
                resume(continuation, with: completion)
            }
        }

        private func resume(
            _ continuation: CheckedContinuation<SharedResolution, Error>,
            with completion: Completion
        ) {
            switch completion {
            case let .success(resolution):
                continuation.resume(returning: resolution)
            case let .failure(error):
                continuation.resume(throwing: error)
            }
        }
    }

    private struct SharedRequest {
        let id: UUID
        let task: Task<SharedResolution, Error>
    }

    private var inFlightRequests: [String: SharedRequest] = [:]
    private var inFlightWaiters: [UUID: Set<UUID>] = [:]

    init(
        cache: any CoachNarrativeCaching,
        availabilityProvider: (@Sendable () -> Bool)? = nil,
        recapGenerator: RecapGenerator? = nil,
        followUpGenerator: FollowUpGenerator? = nil
    ) {
        self.cache = cache
        self.availabilityProvider = availabilityProvider ?? AppleCoachNarrativeService.foundationModelsAvailable
        self.recapGenerator = recapGenerator ?? AppleCoachNarrativeService.defaultRecapGenerator
        self.followUpGenerator = followUpGenerator ?? AppleCoachNarrativeService.defaultFollowUpGenerator
    }

    func recap(for snapshot: WeeklyCoachInsightSnapshot) async throws -> CoachNarrativeSummary {
        try await resolveRecap(for: snapshot, forceRefresh: false)
    }

    func refreshRecapIfNeeded(
        for snapshot: WeeklyCoachInsightSnapshot,
        now: Date = .now,
        maxAge: TimeInterval = AppleCoachNarrativeService.recapRefreshMaxAge
    ) async throws -> CoachNarrativeSummary {
        try Task.checkCancellation()
        guard snapshot.fallbackSummary.isEmpty else { return Self.measuredRecap(for: snapshot) }
        let shouldRefresh = try await cache.needsRecapRefresh(
            weekStart: snapshot.period.start,
            revisionKey: snapshot.revisionKey,
            now: now,
            maxAge: maxAge
        )
        return try await resolveRecap(for: snapshot, forceRefresh: shouldRefresh)
    }

    private func resolveRecap(
        for snapshot: WeeklyCoachInsightSnapshot,
        forceRefresh: Bool
    ) async throws -> CoachNarrativeSummary {
        guard snapshot.fallbackSummary.isEmpty else { return Self.measuredRecap(for: snapshot) }
        let cacheKey = CachedCoachNarrative.makeCacheKey(
            weekStart: snapshot.period.start,
            revisionKey: snapshot.revisionKey
        )
        let fallbackSummary = Self.measuredRecap(for: snapshot)
        let availabilityProvider = self.availabilityProvider
        let cached = try await cache.recap(
            weekStart: snapshot.period.start,
            revisionKey: snapshot.revisionKey
        )
        if !forceRefresh, let cached, cached.availabilityMode != .fallback {
            return cached
        }

        return try await resolveSummary(
            cacheKey: cacheKey,
            cachedFallback: cached,
            fallback: fallbackSummary,
            generate: { [recapGenerator, availabilityProvider] in
                try await Self.generatedSummary(
                    using: recapGenerator,
                    input: RecapGenerationInput(snapshot: snapshot),
                    isAvailable: availabilityProvider,
                    fallback: fallbackSummary
                )
            },
            persist: { [cache] summary in
                try await cache.saveRecap(
                    summary,
                    weekStart: snapshot.period.start,
                    revisionKey: snapshot.revisionKey
                )
            }
        )
    }

    func followUp(
        for kind: CoachFollowUpKind,
        snapshot: WeeklyCoachInsightSnapshot
    ) async throws -> CoachNarrativeSummary {
        let cacheKey = CachedCoachFollowUpNarrative.makeCacheKey(
            weekStart: snapshot.period.start,
            revisionKey: snapshot.revisionKey,
            followUpKind: kind
        )
        let fallbackSummary = fallbackFollowUp(for: kind, snapshot: snapshot)
        let availabilityProvider = self.availabilityProvider
        let cached = try await cache.followUp(
            kind: kind,
            weekStart: snapshot.period.start,
            revisionKey: snapshot.revisionKey
        )
        if let cached, cached.availabilityMode != .fallback {
            return cached
        }

        return try await resolveSummary(
            cacheKey: cacheKey,
            cachedFallback: cached,
            fallback: fallbackSummary,
            generate: { [followUpGenerator, availabilityProvider] in
                try await Self.generatedSummary(
                    using: followUpGenerator,
                    input: FollowUpGenerationInput(kind: kind, snapshot: snapshot),
                    isAvailable: availabilityProvider,
                    fallback: fallbackSummary
                )
            },
            persist: { [cache] summary in
                try await cache.saveFollowUp(
                    summary,
                    kind: kind,
                    weekStart: snapshot.period.start,
                    revisionKey: snapshot.revisionKey
                )
            }
        )
    }

    private func awaitResolvedSummary(
        from request: SharedRequest,
        cacheKey: String
    ) async throws -> CoachNarrativeSummary {
        let resolution = try await awaitSharedTask(request, cacheKey: cacheKey)
        try Task.checkCancellation()
        return resolution.summary
    }

    private func resolveSummary(
        cacheKey: String,
        cachedFallback: CoachNarrativeSummary?,
        fallback: @autoclosure @escaping () -> CoachNarrativeSummary,
        generate: @escaping @Sendable () async throws -> CoachNarrativeSummary?,
        persist: @escaping @Sendable (CoachNarrativeSummary) async throws -> Void
    ) async throws -> CoachNarrativeSummary {
        if let task = inFlightRequests[cacheKey] {
            return try await awaitResolvedSummary(
                from: task,
                cacheKey: cacheKey
            )
        }

        guard availabilityProvider() else {
            if let cachedFallback {
                return cachedFallback
            }

            let fallbackSummary = fallback()
            try await persist(fallbackSummary)
            return fallbackSummary
        }

        let requestID = UUID()
        let task = Task<SharedResolution, Error> {
            defer {
                if inFlightRequests[cacheKey]?.id == requestID {
                    inFlightRequests[cacheKey] = nil
                }
                inFlightWaiters[requestID] = nil
            }

            do {
                if let generated = try await generate() {
                    try await ensureSharedRequestStillObserved(requestID: requestID)
                    try await persist(generated)
                    return SharedResolution(summary: generated)
                }
            } catch let cancellation as CancellationError {
                throw cancellation
            }

            try await ensureSharedRequestStillObserved(requestID: requestID)

            if let cachedFallback {
                return SharedResolution(summary: cachedFallback)
            }

            let fallbackSummary = fallback()
            try await persist(fallbackSummary)
            return SharedResolution(summary: fallbackSummary)
        }
        let request = SharedRequest(id: requestID, task: task)
        inFlightRequests[cacheKey] = request
        return try await awaitResolvedSummary(
            from: request,
            cacheKey: cacheKey
        )
    }

    private func ensureSharedRequestStillObserved(requestID: UUID) async throws {
        try Task.checkCancellation()
        await Task.yield()
        try Task.checkCancellation()

        guard inFlightWaiters[requestID]?.isEmpty == false else {
            throw CancellationError()
        }
    }

    private func awaitSharedTask(
        _ request: SharedRequest,
        cacheKey: String
    ) async throws -> SharedResolution {
        let waiterID = UUID()
        inFlightWaiters[request.id, default: []].insert(waiterID)
        let awaitState = SharedResolutionAwaitState()
        let valueTask = Task {
            do {
                awaitState.resume(returning: try await request.task.value)
            } catch {
                awaitState.resume(throwing: error)
            }
        }

        return try await withTaskCancellationHandler {
            defer {
                valueTask.cancel()
                releaseWaiter(
                    waiterID,
                    for: cacheKey,
                    requestID: request.id,
                    cancelTaskIfUnobserved: awaitState.wasCancelled
                )
            }
            return try await withCheckedThrowingContinuation { continuation in
                awaitState.setContinuation(continuation)
            }
        } onCancel: {
            awaitState.cancel()
        }
    }

    private func releaseWaiter(
        _ waiterID: UUID,
        for cacheKey: String,
        requestID: UUID,
        cancelTaskIfUnobserved: Bool
    ) {
        guard var waiters = inFlightWaiters[requestID] else {
            return
        }

        let removed = waiters.remove(waiterID) != nil
        if waiters.isEmpty {
            inFlightWaiters[requestID] = nil
            if removed, cancelTaskIfUnobserved,
               let request = inFlightRequests[cacheKey], request.id == requestID {
                inFlightRequests[cacheKey] = nil
                request.task.cancel()
            }
            return
        }

        inFlightWaiters[requestID] = waiters
    }

    private static nonisolated func generatedSummary<Input>(
        using generator: @escaping @Sendable (Input) async throws -> CoachNarrativeSummary?,
        input: Input,
        isAvailable: @escaping @Sendable () -> Bool,
        fallback: CoachNarrativeSummary
    ) async throws -> CoachNarrativeSummary? {
        guard isAvailable() else {
            return nil
        }

        let summary: CoachNarrativeSummary?
        do {
            summary = try await generator(input)
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {
            return nil
        }

        guard let summary else {
            return nil
        }

        return normalized(summary, fallback: fallback)
    }

    private static nonisolated func normalized(
        _ summary: CoachNarrativeSummary,
        fallback: CoachNarrativeSummary
    ) -> CoachNarrativeSummary {
        let trimmedHeadline = summary.headline.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = summary.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHeadline.isEmpty, trimmedHeadline.count <= 72,
              !trimmedBody.isEmpty, trimmedBody.count <= 280 else { return fallback }

        return CoachNarrativeSummary(
            headline: trimmedHeadline,
            body: trimmedBody,
            availabilityMode: summary.availabilityMode
        )
    }

    nonisolated static func measuredRecap(for snapshot: WeeklyCoachInsightSnapshot) -> CoachNarrativeSummary {
        observations(for: snapshot).first
            ?? CoachNarrativeSummary(
                headline: "Training recap",
                body: snapshot.fallbackSummary,
                availabilityMode: .fallback
            )
    }

    private func fallbackFollowUp(
        for kind: CoachFollowUpKind,
        snapshot: WeeklyCoachInsightSnapshot
    ) -> CoachNarrativeSummary {
        Self.observations(for: snapshot, kind: kind).first
            ?? CoachNarrativeSummary(
                headline: "Training recap",
                body: snapshot.fallbackSummary.isEmpty ? "No matching comparison stood out." : snapshot.fallbackSummary,
                availabilityMode: .fallback
            )
    }

    private static nonisolated func observations(
        for snapshot: WeeklyCoachInsightSnapshot,
        kind: CoachFollowUpKind? = nil
    ) -> [CoachNarrativeSummary] {
        guard snapshot.fallbackSummary.isEmpty,
              let averageWorkoutCount = snapshot.baselineAverageWorkoutCount else { return [] }
        func observation(_ headline: String, _ body: String) -> CoachNarrativeSummary {
            CoachNarrativeSummary(headline: headline, body: body, availabilityMode: .fallback)
        }

        let rising = snapshot.topRisingSignals.map { observation("More work per session", $0.summary) }
        let lighter = snapshot.topWatchSignals.map { observation("Less work per session", $0.summary) }
        let volume = snapshot.totalVolumeDelta.map { change in
            let amount = (abs(change) / 100).formatted(.percent.precision(.fractionLength(0...1)))
            if change > 0 { return observation("Lifting volume", "You logged \(amount) more lifting volume than usual.") }
            if change < 0 { return observation("Lifting volume", "You logged \(amount) less lifting volume than usual.") }
            return observation("Lifting volume", "Your lifting volume matched your usual amount.")
        }
        let count = snapshot.completedWorkoutCount
        let usual = averageWorkoutCount.formatted(.number.precision(.fractionLength(0...1)))
        let frequency = observation(
            "Training frequency",
            count == 1
                ? "You logged one strength workout. Your baseline averages \(usual) per 7-day period."
                : "You logged \(count) strength workouts. Your baseline averages \(usual) per 7-day period."
        )

        switch kind {
        case .whatImproved:
            return rising + ((snapshot.totalVolumeDelta ?? 0) > 0 ? [volume].compactMap { $0 } : [])
        case .whyFlat:
            return lighter + ((snapshot.totalVolumeDelta ?? 0) < 0 ? [volume].compactMap { $0 } : [])
        case .whatChanged:
            return [frequency] + [volume].compactMap { $0 } + rising.prefix(1) + lighter.prefix(1)
        case nil:
            return rising + [volume].compactMap { $0 } + [frequency] + lighter
        }
    }

    private static nonisolated func defaultRecapGenerator(
        _ input: RecapGenerationInput
    ) async throws -> CoachNarrativeSummary? {
        try await chooseObservation(
            question: "Which observation is most useful in a short training recap?",
            options: observations(for: input.snapshot)
        )
    }

    private static nonisolated func defaultFollowUpGenerator(
        _ input: FollowUpGenerationInput
    ) async throws -> CoachNarrativeSummary? {
        let question: String
        switch input.kind {
        case .whatImproved: question = "Where did I log more work?"
        case .whyFlat: question = "Where did I log less work?"
        case .whatChanged: question = "What changed compared with my usual training?"
        }
        return try await chooseObservation(question: question, options: observations(for: input.snapshot, kind: input.kind))
    }

    private static nonisolated func foundationModelsAvailable() -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            return foundationModelsAvailability()
        }
        #endif

        return false
    }

    private static nonisolated func chooseObservation(
        question: String,
        options: [CoachNarrativeSummary]
    ) async throws -> CoachNarrativeSummary? {
        guard options.count > 1 else { return nil }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            guard foundationModelsAvailability() else { return nil }
            try Task.checkCancellation()
            let candidates = options.enumerated().map { index, option in "\(index). \(option.body)" }.joined(separator: "\n")
            let session = LanguageModelSession(
                model: SystemLanguageModel.default,
                instructions: "Choose one supplied observation that answers the question. Return its zero-based index. Prefer a specific exercise comparison for a recap when one clearly stands out. Exercise comparisons measure logged work, and cannot establish a change in strength."
            )
            let response = try await session.respond(
                to: "\(question)\n\(candidates)",
                generating: GeneratedCoachSelection.self
            )
            guard options.indices.contains(response.content.index) else { return nil }
            let selected = options[response.content.index]
            return CoachNarrativeSummary(headline: selected.headline, body: selected.body, availabilityMode: .generated)
        }
        #endif

        return nil
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    private static nonisolated func foundationModelsAvailability() -> Bool {
        let model = SystemLanguageModel.default
        return model.availability == .available && model.isAvailable
    }

    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    @Generable
    struct GeneratedCoachSelection {
        let index: Int
    }
    #endif
}
