import Foundation
import Testing
@testable import UsageBarCore

@Suite("Usage domain")
struct UsageDomainTests {
    private let reset = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Provider persistence identifiers remain stable")
    func providerIdentifiers() {
        #expect(ProviderID.chatGPT.rawValue == "chatGPT")
        #expect(ProviderID.claude.rawValue == "claude")
    }

    @Test("Remaining usage inverts utilization")
    func remainingInvertsUsage() {
        let window = UsageWindow(
            id: "5h",
            label: "5-hour",
            scope: .general,
            usedFraction: 0.35,
            resetsAt: reset
        )
        #expect(abs(window.remainingFraction - 0.65) < 0.0001)
    }

    @Test("Remaining usage clamps provider overshoot")
    func remainingClamps() {
        let over = UsageWindow(id: "over", label: "Over", scope: .general,
                               usedFraction: 1.07, resetsAt: reset)
        let under = UsageWindow(id: "under", label: "Under", scope: .general,
                                usedFraction: -0.10, resetsAt: reset)
        #expect(over.remainingFraction == 0)
        #expect(under.remainingFraction == 1)
    }

    @Test("Provider bar uses the tightest general window")
    func providerUsesTightestGeneralWindow() {
        let usage = ProviderUsage(
            provider: .chatGPT,
            windows: [
                UsageWindow(id: "daily", label: "Daily", scope: .general,
                            usedFraction: 0.40, resetsAt: reset),
                UsageWindow(id: "7d", label: "Weekly", scope: .general,
                            usedFraction: 0.80, resetsAt: reset.addingTimeInterval(86_400)),
            ],
            creditState: .available(balance: 100),
            generalLimitReached: false,
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(abs((usage.displayedRemainingFraction ?? -1) - 0.20) < 0.0001)
        #expect(usage.limitingGeneralWindow?.id == "7d")
    }

    @Test("ChatGPT bar represents the five-hour session instead of weekly headroom")
    func chatGPTBarUsesFiveHourWindow() {
        let usage = ProviderUsage(
            provider: .chatGPT,
            windows: [
                UsageWindow(id: "openai-primary", label: "5-hour", scope: .general,
                            usedFraction: 0.20, resetsAt: reset),
                UsageWindow(id: "openai-secondary", label: "Weekly", scope: .general,
                            usedFraction: 0.70, resetsAt: reset.addingTimeInterval(86_400)),
            ],
            creditState: .available(balance: nil),
            generalLimitReached: false,
            fetchedAt: reset
        )

        #expect(abs((usage.displayedRemainingFraction ?? -1) - 0.80) < 0.0001)
        #expect(usage.displayedWindow?.id == "openai-primary")
        #expect(usage.limitingGeneralWindow?.id == "openai-secondary")
    }

    @Test("Model-only exhaustion does not empty the general bar")
    func ignoresModelOnlyLimitForProviderBar() {
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "5h", label: "5-hour", scope: .general,
                            usedFraction: 0.30, resetsAt: reset),
                UsageWindow(id: "opus", label: "Opus weekly", scope: .model("Opus"),
                            usedFraction: 1.0, resetsAt: reset),
            ],
            creditState: .available(balance: nil),
            generalLimitReached: false,
            fetchedAt: reset
        )
        #expect(usage.displayedRemainingFraction == 0.70)
    }

    @Test("Claude bar represents the five-hour session instead of weekly headroom")
    func claudeBarUsesFiveHourSession() {
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "claude-five-hour", label: "5-hour", scope: .general,
                            usedFraction: 0.20, resetsAt: reset),
                UsageWindow(id: "claude-seven-day", label: "Weekly", scope: .general,
                            usedFraction: 0.70, resetsAt: reset.addingTimeInterval(86_400)),
            ],
            creditState: .available(balance: nil),
            generalLimitReached: false,
            fetchedAt: reset
        )

        #expect(abs((usage.displayedRemainingFraction ?? -1) - 0.80) < 0.0001)
        #expect(usage.displayedWindow?.id == "claude-five-hour")
        #expect(usage.limitingGeneralWindow?.id == "claude-seven-day")
    }

    @Test("Nil reset sorts deterministically before a dated reset")
    func nilResetOrdering() {
        let usage = ProviderUsage(
            provider: .claude,
            windows: [
                UsageWindow(id: "dated", label: "Weekly", scope: .general,
                            usedFraction: 0.20, resetsAt: reset),
                UsageWindow(id: "undated", label: "5-hour", scope: .general,
                            usedFraction: 0.20, resetsAt: nil),
            ],
            creditState: .unavailable,
            generalLimitReached: false,
            fetchedAt: reset
        )

        #expect(usage.sortedWindows.map(\.id) == ["undated", "dated"])
        #expect(usage.limitingGeneralWindow?.id == "undated")
    }

    @Test("Missing general windows produces an unknown bar")
    func missingGeneralUsageIsUnknown() {
        let usage = ProviderUsage(
            provider: .claude,
            windows: [],
            creditState: .unknown,
            generalLimitReached: false,
            fetchedAt: reset
        )
        #expect(usage.displayedRemainingFraction == nil)
    }
}
