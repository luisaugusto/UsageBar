import Foundation
import Testing
@testable import UsageBarCore

@Suite("Claude usage provider")
struct ClaudeUsageProviderTests {
    @Test("Maps general, model, and extra usage")
    func mapsUsage() async throws {
        let data = try fixture("claude-usage", extension: "json")
        let provider = ClaudeUsageProvider(
            credentials: .init(accessToken: "token", scopes: ["user:profile"]),
            transport: StubTransport(statusCode: 200, data: data),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            claudeVersion: "2.1.0"
        )

        let usage = try await provider.fetchUsage(reason: .background)
        #expect(usage.provider == .claude)
        #expect(usage.generalWindows.count == 2)
        #expect(usage.modelWindows.count == 2)
        #expect(usage.modelWindows.contains { $0.label == "Sonnet 5 weekly" })
        #expect(usage.limitingGeneralWindow?.label == "5-hour")
        #expect(abs((usage.displayedRemainingFraction ?? -1) - 0.575) < 0.0001)
        #expect(usage.creditState == .available(balance: 88))
    }

    @Test("General exhaustion activates enabled extra usage")
    func mapsActiveExtraUsage() async throws {
        let data = try fixture("claude-limit-reached", extension: "json")
        let provider = ClaudeUsageProvider(
            credentials: .init(accessToken: "token", scopes: ["user:profile"]),
            transport: StubTransport(statusCode: 200, data: data),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            claudeVersion: "2.1.0"
        )

        let usage = try await provider.fetchUsage(reason: .background)
        #expect(usage.generalLimitReached)
        #expect(usage.creditState == .active(balance: 75))
        #expect(usage.displayedRemainingFraction == 0)
    }

    @Test("User-approved Keychain credentials are cached for background refreshes")
    func cachesKeychainCredential() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "UsageBarClaudeCache-\(UUID().uuidString)")
        let claude = root.appending(path: ".claude")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try Data("""
        {"claudeAiOauth":{"accessToken":"expired","expiresAt":1700000000000,"scopes":["user:profile"]}}
        """.utf8).write(to: claude.appending(path: ".credentials.json"))
        let counter = KeychainReadCounter(data: Data("""
        {"claudeAiOauth":{"accessToken":"fresh","expiresAt":1900000000000,"scopes":["user:profile"]}}
        """.utf8))
        let loader = ClaudeCredentialLoader(
            environment: [:],
            homeDirectory: root,
            keychainEnabled: true,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            keychainDataProvider: { counter.read() }
        )
        let fixtureData = try fixture("claude-usage", extension: "json")
        let provider = ClaudeUsageProvider(
            credentialLoader: loader,
            transport: StubTransport(statusCode: 200, data: fixtureData),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            claudeVersion: "2.1.0"
        )

        _ = try await provider.fetchUsage(reason: .startup)
        _ = try await provider.fetchUsage(reason: .background)
        #expect(counter.readCount == 1)
    }

    @Test("Rate limiting preserves Retry-After")
    func mapsRateLimit() async {
        let provider = ClaudeUsageProvider(
            credentials: .init(accessToken: "token", scopes: ["user:profile"]),
            transport: StubTransport(statusCode: 429, headers: ["Retry-After": "600"], data: Data()),
            now: Date.init,
            claudeVersion: "2.1.0"
        )
        do {
            _ = try await provider.fetchUsage(reason: .background)
            Issue.record("Expected rate-limit error")
        } catch let error as UsageProviderError {
            #expect(error.retryAfter == 600)
        } catch {
            Issue.record("Wrong error type: \(error)")
        }
    }

    @Test("Rejected Claude token recommends refreshing the existing session first")
    func mapsAuthenticationFailure() async {
        let provider = ClaudeUsageProvider(
            credentials: .init(accessToken: "do-not-leak", scopes: []),
            transport: StubTransport(statusCode: 401, data: Data()),
            now: Date.init,
            claudeVersion: "2.1.0"
        )

        do {
            _ = try await provider.fetchUsage(reason: .background)
            Issue.record("Expected authentication error")
        } catch {
            #expect(error.localizedDescription.contains("Use Claude Code once"))
            #expect(!error.localizedDescription.contains("/login"))
            #expect(!error.localizedDescription.contains("do-not-leak"))
        }
    }
}
