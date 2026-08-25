import Foundation
import Testing
@testable import UsageBarCore

@Suite("Limit transition detector", .serialized)
@MainActor
struct LimitTransitionDetectorTests {
    @Test("Healthy to exhausted emits once per reset cycle")
    func emitsOncePerCycle() {
        let defaults = makeDefaults()
        let detector = LimitTransitionDetector(defaults: defaults)
        #expect(detector.evaluate(healthy(.chatGPT)) == nil)

        let first = detector.evaluate(exhausted(.chatGPT, reset: 1_900_000_000, credits: .active(balance: 10)))
        #expect(first?.kind == .justReached)
        #expect(first?.consequence == .willUseCredits)
        guard let first else {
            Issue.record("Expected an exhaustion event")
            return
        }
        detector.markDelivered(first)
        #expect(detector.evaluate(exhausted(.chatGPT, reset: 1_900_000_000, credits: .active(balance: 9))) == nil)
    }

    @Test("A failed delivery remains eligible for retry")
    func failedDeliveryRetries() {
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let usage = exhausted(.chatGPT, reset: 1_900_000_000, credits: .active(balance: 10))
        #expect(detector.evaluate(usage) != nil)
        #expect(detector.evaluate(usage) != nil)
    }

    @Test("Already exhausted on first observation is described as current")
    func firstObservationIsCurrent() {
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let event = detector.evaluate(exhausted(.claude, reset: 1_900_000_000, credits: .unavailable))
        #expect(event?.kind == .currentlyReached)
        #expect(event?.consequence == .blockedOrFallback)
    }

    @Test("A new reset cycle re-arms delivery")
    func resetRearms() {
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let first = detector.evaluate(exhausted(.chatGPT, reset: 1_900_000_000, credits: .active(balance: nil)))
        guard let first else {
            Issue.record("Expected an exhaustion event")
            return
        }
        detector.markDelivered(first)
        #expect(detector.evaluate(exhausted(.chatGPT, reset: 1_900_003_600, credits: .active(balance: nil))) != nil)
    }

    @Test("Model-only exhaustion emits no general event")
    func ignoresModelOnlyExhaustion() {
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "general", label: "5-hour", scope: .general,
                            usedFraction: 0.2, resetsAt: Date(timeIntervalSince1970: 1_900_000_000)),
                UsageWindow(id: "opus", label: "Opus", scope: .model("Opus"),
                            usedFraction: 1, resetsAt: Date(timeIntervalSince1970: 1_900_000_000)),
            ],
            creditState: .available(balance: nil),
            generalLimitReached: false,
            fetchedAt: Date()
        )
        #expect(LimitTransitionDetector(defaults: makeDefaults()).evaluate(usage) == nil)
    }

    @Test("Claude five-hour exhaustion alerts even while weekly usage remains")
    func claudeFiveHourExhaustionAlerts() {
        let fiveHourReset = Date(timeIntervalSince1970: 1_900_000_000)
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 1, resetsAt: fiveHourReset),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 0.25, resetsAt: fiveHourReset.addingTimeInterval(86_400)),
            ],
            creditState: .active(balance: 3_500),
            generalLimitReached: true,
            fetchedAt: Date()
        )

        let event = LimitTransitionDetector(defaults: makeDefaults()).evaluate(usage)
        #expect(event?.windowLabel == "5-hour")
        #expect(event?.resetsAt == fiveHourReset)
        #expect(event?.consequence == .willUseCredits)
    }

    @Test("Claude weekly exhaustion retains its own alert path")
    func claudeWeeklyExhaustionAlerts() {
        let weeklyReset = Date(timeIntervalSince1970: 1_900_086_400)
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 0.25, resetsAt: weeklyReset.addingTimeInterval(-82_800)),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 1, resetsAt: weeklyReset),
            ],
            creditState: .active(balance: 3_500),
            generalLimitReached: true,
            fetchedAt: Date()
        )

        let event = LimitTransitionDetector(defaults: makeDefaults()).evaluate(usage)
        #expect(event?.windowLabel == "Weekly")
        #expect(event?.resetsAt == weeklyReset)
        #expect(event?.consequence == .willUseCredits)
    }

    @Test("Five-hour delivery does not suppress a later weekly alert")
    func claudeWindowsDeduplicateIndependently() {
        let sharedReset = Date(timeIntervalSince1970: 1_900_086_400)
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let fiveHourOnly = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 1, resetsAt: sharedReset),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 0.25, resetsAt: sharedReset),
            ],
            creditState: .active(balance: 3_500),
            generalLimitReached: true,
            fetchedAt: Date()
        )
        guard let fiveHourEvent = detector.evaluate(fiveHourOnly) else {
            Issue.record("Expected five-hour alert")
            return
        }
        detector.markDelivered(fiveHourEvent)

        let bothReached = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 1, resetsAt: sharedReset),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 1, resetsAt: sharedReset),
            ],
            creditState: .active(balance: 3_500),
            generalLimitReached: true,
            fetchedAt: Date()
        )

        let weeklyEvent = detector.evaluate(bothReached)
        #expect(weeklyEvent?.windowLabel == "Weekly")
        #expect(weeklyEvent?.notificationIdentifier != fiveHourEvent.notificationIdentifier)
    }

    @Test("Both exhausted Claude windows can drain in one refresh")
    func drainsBothClaudeWindows() {
        let reset = Date(timeIntervalSince1970: 1_900_086_400)
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 1, resetsAt: reset.addingTimeInterval(-82_800)),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 1, resetsAt: reset),
            ],
            creditState: .active(balance: 3_500),
            generalLimitReached: true,
            fetchedAt: Date()
        )
        var labels: [String] = []
        while let event = detector.evaluate(usage) {
            labels.append(event.windowLabel ?? "unknown")
            detector.markDelivered(event)
        }

        #expect(labels == ["5-hour", "Weekly"])
    }

    @Test("Nil-reset and dated windows drain and deduplicate independently")
    func nilResetAndDatedWindowsDeduplicateIndependently() {
        let reset = Date(timeIntervalSince1970: 1_900_086_400)
        let detector = LimitTransitionDetector(defaults: makeDefaults())
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "dated", label: "Weekly", scope: .general,
                            usedFraction: 1, resetsAt: reset),
                UsageWindow(id: "undated", label: "5-hour", scope: .general,
                            usedFraction: 1, resetsAt: nil),
            ],
            creditState: .unavailable,
            generalLimitReached: true,
            fetchedAt: Date()
        )

        guard let undatedEvent = detector.evaluate(usage) else {
            Issue.record("Expected undated-window alert")
            return
        }
        #expect(undatedEvent.windowID == "undated")
        #expect(undatedEvent.resetsAt == nil)
        detector.markDelivered(undatedEvent)

        guard let datedEvent = detector.evaluate(usage) else {
            Issue.record("Expected dated-window alert")
            return
        }
        #expect(datedEvent.windowID == "dated")
        #expect(datedEvent.resetsAt == reset)
        #expect(datedEvent.notificationIdentifier != undatedEvent.notificationIdentifier)
        detector.markDelivered(datedEvent)

        #expect(detector.evaluate(usage) == nil)
    }

    private func healthy(_ provider: ProviderID) -> ProviderUsage {
        makeUsage(provider, used: 0.5, reset: 1_900_000_000, credits: .available(balance: nil))
    }

    private func exhausted(
        _ provider: ProviderID,
        reset: TimeInterval,
        credits: ProviderUsage.CreditState
    ) -> ProviderUsage {
        makeUsage(provider, used: 1, reset: reset, credits: credits)
    }

    private func makeUsage(
        _ provider: ProviderID,
        used: Double,
        reset: TimeInterval,
        credits: ProviderUsage.CreditState
    ) -> ProviderUsage {
        ProviderUsage(
            provider: provider,
            windows: [
                UsageWindow(id: "general", label: "5-hour", scope: .general,
                            usedFraction: used, resetsAt: Date(timeIntervalSince1970: reset))
            ],
            creditState: credits,
            generalLimitReached: used >= 1,
            fetchedAt: Date()
        )
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "UsageBarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }
}
