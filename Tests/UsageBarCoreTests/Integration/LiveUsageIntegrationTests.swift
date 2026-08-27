import Foundation
import Testing
@testable import UsageBarCore

@Suite("Live usage integration", .serialized)
struct LiveUsageIntegrationTests {
    @Test("Reads live ChatGPT agentic usage")
    func liveOpenAI() async throws {
        guard ProcessInfo.processInfo.environment["RUN_LIVE_USAGE_TESTS"] == "1" else {
            return
        }
        let provider = OpenAIUsageProvider(credentialLoader: OpenAICredentialLoader())
        let usage = try await provider.fetchUsage(reason: .userInitiated)
        #expect(!usage.generalWindows.isEmpty)
        #expect(usage.generalWindows.allSatisfy {
            guard let resetsAt = $0.resetsAt else { return false }
            return resetsAt > Date().addingTimeInterval(-60)
        })
        #expect(usage.displayedRemainingFraction != nil)
        if usage.generalWindows.contains(where: { $0.id == "openai-primary" }) {
            #expect(usage.displayedWindow?.id == "openai-primary")
        }
    }

    @Test("Reads live Claude subscription usage")
    func liveClaude() async throws {
        guard ProcessInfo.processInfo.environment["RUN_LIVE_USAGE_TESTS"] == "1" else {
            return
        }
        let provider = ClaudeUsageProvider(
            credentialLoader: ClaudeCredentialLoader(),
            claudeVersion: "unknown"
        )
        let usage = try await provider.fetchUsage(reason: .userInitiated)
        let resetThreshold = Date().addingTimeInterval(-60)
        #expect(!usage.generalWindows.isEmpty)
        #expect(usage.generalWindows.allSatisfy { window in
            guard let resetsAt = window.resetsAt else {
                return window.id == "claude-five-hour" && window.usedFraction == 0
            }
            return resetsAt > resetThreshold
        })
        #expect(usage.generalWindows.contains { window in
            window.id == "claude-seven-day"
                && window.resetsAt.map { $0 > resetThreshold } == true
        })
        #expect(usage.displayedWindow?.id == "claude-five-hour")
        #expect(usage.displayedRemainingFraction != nil)
    }
}
