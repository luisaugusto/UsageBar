import Foundation
import Testing
@testable import UsageBarCore

@Suite("Usage refresh coordinator", .serialized)
@MainActor
struct UsageRefreshCoordinatorTests {
    @Test("Provider failures do not discard other successes")
    func independentProviderResults() async {
        let store = UsageStore()
        let openAI = FakeUsageProvider(id: .chatGPT, usage: sampleUsage(.chatGPT, remaining: 0.6))
        let claude = FakeUsageProvider(id: .claude, error: .authentication(provider: .claude))
        let coordinator = UsageRefreshCoordinator(providers: [openAI, claude], store: store)

        await coordinator.refresh(reason: .background)

        #expect(store.states[.chatGPT]?.usage?.displayedRemainingFraction == 0.6)
        #expect(store.states[.chatGPT]?.errorMessage == nil)
        #expect(store.states[.claude]?.usage == nil)
        #expect(store.states[.claude]?.errorMessage?.contains("Use Claude Code once") == true)
    }

    @Test("A failed refresh retains stale-good data")
    func retainsStaleGoodData() async {
        let store = UsageStore()
        let success = UsageRefreshCoordinator(
            providers: [FakeUsageProvider(id: .chatGPT, usage: sampleUsage(.chatGPT, remaining: 0.4))],
            store: store
        )
        await success.refresh(reason: .background)

        let failure = UsageRefreshCoordinator(
            providers: [FakeUsageProvider(id: .chatGPT, error: .server(provider: .chatGPT, statusCode: 500))],
            store: store
        )
        await failure.refresh(reason: .background)

        #expect(store.states[.chatGPT]?.usage?.displayedRemainingFraction == 0.4)
        #expect(store.states[.chatGPT]?.isStale == true)
        #expect(store.states[.chatGPT]?.errorMessage?.contains("HTTP 500") == true)
    }

    @Test("Retry-After suppresses provider polling until the deadline")
    func honorsRetryAfter() async {
        let store = UsageStore()
        let clock = TestClock(date: Date(timeIntervalSince1970: 1_800_000_000))
        let calls = CallCounter()
        let provider = FakeUsageProvider(
            id: .claude,
            error: .rateLimited(provider: .claude, retryAfter: 600),
            calls: calls
        )
        let coordinator = UsageRefreshCoordinator(
            providers: [provider],
            store: store,
            now: { clock.now }
        )

        await coordinator.refresh(reason: .background)
        await coordinator.refresh(reason: .userInitiated)
        #expect(calls.value == 1)

        clock.advance(by: 600)
        await coordinator.refresh(reason: .background)
        #expect(calls.value == 2)
    }

    @Test("User refresh requested during a background poll runs next")
    func queuesUserRefreshDuringBackgroundPoll() async {
        let store = UsageStore()
        let recorder = RefreshReasonRecorder()
        let usage = sampleUsage(.claude, remaining: 0.75)
        let provider = DelayedUsageProvider(id: .claude, usage: usage, recorder: recorder)
        let coordinator = UsageRefreshCoordinator(providers: [provider], store: store)

        let background = Task { @MainActor in
            await coordinator.refresh(reason: .background)
        }
        try? await Task.sleep(for: .milliseconds(10))
        await coordinator.refresh(reason: .userInitiated)
        await background.value

        #expect(await recorder.values == [.background, .userInitiated])
    }

    private func sampleUsage(_ id: ProviderID, remaining: Double) -> ProviderUsage {
        ProviderUsage(
            provider: id,
            windows: [
                UsageWindow(
                    id: "general",
                    label: "5-hour",
                    scope: .general,
                    usedFraction: 1 - remaining,
                    resetsAt: Date(timeIntervalSince1970: 1_900_000_000)
                )
            ],
            creditState: .available(balance: nil),
            generalLimitReached: remaining == 0,
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }
}

private struct FakeUsageProvider: UsageProvider {
    let id: ProviderID
    var usage: ProviderUsage?
    var error: UsageProviderError?
    var calls: CallCounter?

    init(
        id: ProviderID,
        usage: ProviderUsage? = nil,
        error: UsageProviderError? = nil,
        calls: CallCounter? = nil
    ) {
        self.id = id
        self.usage = usage
        self.error = error
        self.calls = calls
    }

    func fetchUsage(reason: RefreshReason) async throws -> ProviderUsage {
        calls?.increment()
        if let error { throw error }
        guard let usage else { throw UsageProviderError.invalidResponse }
        return usage
    }
}

private struct DelayedUsageProvider: UsageProvider {
    let id: ProviderID
    let usage: ProviderUsage
    let recorder: RefreshReasonRecorder

    func fetchUsage(reason: RefreshReason) async throws -> ProviderUsage {
        await recorder.record(reason)
        try await Task.sleep(for: .milliseconds(50))
        return usage
    }
}

private actor RefreshReasonRecorder {
    private var recorded: [RefreshReason] = []

    func record(_ reason: RefreshReason) {
        recorded.append(reason)
    }

    var values: [RefreshReason] {
        recorded
    }
}

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.withLock { count += 1 }
    }

    var value: Int {
        lock.withLock { count }
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(date: Date) {
        self.date = date
    }

    var now: Date {
        lock.withLock { date }
    }

    func advance(by interval: TimeInterval) {
        lock.withLock { date = date.addingTimeInterval(interval) }
    }
}
