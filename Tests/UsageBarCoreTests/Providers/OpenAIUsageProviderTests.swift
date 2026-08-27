import Foundation
import Testing
@testable import UsageBarCore

@Suite("OpenAI usage provider")
struct OpenAIUsageProviderTests {
    @Test("Maps quota windows and credits")
    func mapsUsage() async throws {
        let data = try fixture("openai-usage", extension: "json")
        let transport = StubTransport(statusCode: 200, data: data)
        let provider = OpenAIUsageProvider(
            credentials: .init(accessToken: "token", accountID: "acct"),
            transport: transport,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let usage = try await provider.fetchUsage(reason: .background)
        #expect(usage.provider == .chatGPT)
        #expect(usage.generalWindows.count == 2)
        #expect(usage.modelWindows.count == 1)
        #expect(usage.limitingGeneralWindow?.label == "Weekly")
        #expect(usage.displayedWindow?.id == "openai-primary")
        #expect(abs((usage.displayedRemainingFraction ?? -1) - 0.65) < 0.0001)
        #expect(usage.creditState == .available(balance: 100))
    }

    @Test("Maps reached included usage to active credits when continuation is allowed")
    func mapsActiveCredits() async throws {
        let data = try fixture("openai-limit-reached", extension: "json")
        let provider = OpenAIUsageProvider(
            credentials: .init(accessToken: "token", accountID: "acct"),
            transport: StubTransport(statusCode: 200, data: data),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let usage = try await provider.fetchUsage(reason: .background)
        #expect(usage.generalLimitReached)
        #expect(usage.creditState == .active(balance: 80))
        #expect(usage.displayedWindow?.id == "openai-primary")
        #expect(usage.displayedRemainingFraction == 0)
    }

    @Test("Maps unauthorized responses to re-login guidance")
    func mapsUnauthorized() async {
        let provider = OpenAIUsageProvider(
            credentials: .init(accessToken: "do-not-leak", accountID: nil),
            transport: StubTransport(statusCode: 401, data: Data("token expired".utf8)),
            now: Date.init
        )

        do {
            _ = try await provider.fetchUsage(reason: .background)
            Issue.record("Expected authentication error")
        } catch {
            #expect(error.localizedDescription.contains("codex login"))
            #expect(!error.localizedDescription.contains("do-not-leak"))
            #expect(!error.localizedDescription.contains("token expired"))
        }
    }
}
