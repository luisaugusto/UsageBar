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
        #expect(usage.generalWindows.allSatisfy { $0.resetsAt > Date().addingTimeInterval(-60) })
        #expect(usage.displayedRemainingFraction != nil)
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
        #expect(!usage.generalWindows.isEmpty)
        #expect(usage.generalWindows.allSatisfy { $0.resetsAt > Date().addingTimeInterval(-60) })
        #expect(usage.displayedRemainingFraction != nil)
    }
}
