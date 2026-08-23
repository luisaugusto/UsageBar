import Foundation
import Testing
@testable import UsageBarCore

@Suite("Credential loading")
struct CredentialLoadingTests {
    @Test("Codex home overrides the default credential path")
    func codexHomeOverride() throws {
        let root = try makeTemporaryDirectory()
        let override = root.appending(path: "custom-codex")
        try FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
        try Data("""
        {"tokens":{"access_token":"openai-live-token","account_id":"acct-123"}}
        """.utf8).write(to: override.appending(path: "auth.json"))

        let loader = OpenAICredentialLoader(
            environment: ["CODEX_HOME": override.path],
            homeDirectory: root
        )
        let credentials = try loader.load()
        #expect(credentials.accessToken == "openai-live-token")
        #expect(credentials.accountID == "acct-123")
    }

    @Test("API key-only Codex auth is rejected")
    func codexRequiresOAuth() throws {
        let root = try makeTemporaryDirectory()
        let codex = root.appending(path: ".codex")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        try Data("{\"OPENAI_API_KEY\":\"secret-api-key\"}".utf8)
            .write(to: codex.appending(path: "auth.json"))

        let loader = OpenAICredentialLoader(environment: [:], homeDirectory: root)
        #expect(throws: CredentialError.self) { try loader.load() }
        do {
            _ = try loader.load()
            Issue.record("Expected OAuth credentials error")
        } catch {
            #expect(!error.localizedDescription.contains("secret-api-key"))
        }
    }

    @Test("Claude config directory override is decoded")
    func claudeConfigOverride() throws {
        let root = try makeTemporaryDirectory()
        let override = root.appending(path: "custom-claude")
        try FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
        try Data("""
        {"claudeAiOauth":{"accessToken":"claude-live-token","expiresAt":1900000000000,"scopes":["user:inference","user:profile"]}}
        """.utf8).write(to: override.appending(path: ".credentials.json"))

        let loader = ClaudeCredentialLoader(
            environment: ["CLAUDE_CONFIG_DIR": override.path],
            homeDirectory: root,
            keychainEnabled: false
        )
        let credentials = try loader.load(userInitiated: false)
        #expect(credentials.accessToken == "claude-live-token")
        #expect(credentials.scopes.contains("user:profile"))
    }

    @Test("Expired Claude file falls back to Keychain only after user action")
    func claudeExpiredFileFallsBackToKeychain() throws {
        let root = try makeTemporaryDirectory()
        let claude = root.appending(path: ".claude")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try Data("""
        {"claudeAiOauth":{"accessToken":"expired-file-token","expiresAt":1700000000000,"scopes":["user:profile"]}}
        """.utf8).write(to: claude.appending(path: ".credentials.json"))
        let keychainData = Data("""
        {"claudeAiOauth":{"accessToken":"fresh-keychain-token","expiresAt":1900000000000,"scopes":["user:profile"]}}
        """.utf8)
        let loader = ClaudeCredentialLoader(
            environment: [:],
            homeDirectory: root,
            keychainEnabled: true,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            keychainDataProvider: { keychainData }
        )

        #expect(throws: CredentialError.self) {
            try loader.load(userInitiated: false)
        }
        let credentials = try loader.load(userInitiated: true)
        #expect(credentials.accessToken == "fresh-keychain-token")
    }

    @Test("Expired Claude access token does not claim the login is invalid")
    func claudeExpiredAccessTokenNeedsSessionRefresh() throws {
        let root = try makeTemporaryDirectory()
        let claude = root.appending(path: ".claude")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try Data("""
        {"claudeAiOauth":{"accessToken":"expired-token","refreshToken":"refresh-token","expiresAt":1700000000000}}
        """.utf8).write(to: claude.appending(path: ".credentials.json"))
        let loader = ClaudeCredentialLoader(
            environment: [:],
            homeDirectory: root,
            keychainEnabled: false,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        do {
            _ = try loader.load(userInitiated: false)
            Issue.record("Expected an expired-access-token error")
        } catch {
            #expect(error.localizedDescription.contains("Use Claude Code once"))
            #expect(!error.localizedDescription.localizedCaseInsensitiveContains("re-authenticate"))
            #expect(!error.localizedDescription.contains("/login"))
            #expect(!error.localizedDescription.contains("expired-token"))
            #expect(!error.localizedDescription.contains("refresh-token"))
        }
    }

    @Test("Claude usage requires user profile scope when scopes are present")
    func claudeRequiresProfileScope() throws {
        let root = try makeTemporaryDirectory()
        let claude = root.appending(path: ".claude")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try Data("""
        {"claudeAiOauth":{"accessToken":"claude-secret-token","scopes":["user:inference"]}}
        """.utf8).write(to: claude.appending(path: ".credentials.json"))

        let loader = ClaudeCredentialLoader(environment: [:], homeDirectory: root, keychainEnabled: false)
        #expect(throws: CredentialError.self) { try loader.load(userInitiated: false) }
        do {
            _ = try loader.load(userInitiated: false)
            Issue.record("Expected missing-scope error")
        } catch {
            #expect(!error.localizedDescription.contains("claude-secret-token"))
        }
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "UsageBarTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
