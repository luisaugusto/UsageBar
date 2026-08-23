import Foundation
import Security

public struct ClaudeCredentials: Equatable, Sendable {
    public let accessToken: String
    public let scopes: [String]
    public let expiresAt: Date?

    public init(accessToken: String, scopes: [String], expiresAt: Date? = nil) {
        self.accessToken = accessToken
        self.scopes = scopes
        self.expiresAt = expiresAt
    }
}

public struct ClaudeCredentialLoader: Sendable {
    private let environment: [String: String]
    private let homeDirectory: URL
    private let keychainEnabled: Bool
    private let now: @Sendable () -> Date
    private let keychainDataProvider: @Sendable () -> Data?

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        keychainEnabled: Bool = true,
        now: @escaping @Sendable () -> Date = Date.init,
        keychainDataProvider: (@Sendable () -> Data?)? = nil
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.keychainEnabled = keychainEnabled
        self.now = now
        self.keychainDataProvider = keychainDataProvider ?? Self.readKeychainData
    }

    public func load(userInitiated: Bool) throws -> ClaudeCredentials {
        let credentialsURL: URL
        if let configured = environment["CLAUDE_CONFIG_DIR"], !configured.isEmpty {
            credentialsURL = URL(fileURLWithPath: configured).appending(path: ".credentials.json")
        } else {
            credentialsURL = homeDirectory.appending(path: ".claude/.credentials.json")
        }

        var credentialError: CredentialError?
        if let data = try? Data(contentsOf: credentialsURL) {
            do {
                return try decode(data)
            } catch let error as CredentialError {
                credentialError = error
            } catch {
                credentialError = .unreadable(provider: .claude)
            }
        }

        if keychainEnabled, userInitiated, let data = keychainDataProvider() {
            do {
                return try decode(data)
            } catch let error as CredentialError {
                credentialError = error
            } catch {
                credentialError = .unreadable(provider: .claude)
            }
        }

        if let credentialError {
            throw credentialError
        }
        if FileManager.default.fileExists(atPath: credentialsURL.path) {
            throw CredentialError.unreadable(provider: .claude)
        }
        throw CredentialError.notFound(provider: .claude)
    }

    private func decode(_ data: Data) throws -> ClaudeCredentials {
        let root = try ProviderJSON.object(from: data)
        guard let oauth = ProviderJSON.dictionary(root["claudeAiOauth"]),
              let accessToken = ProviderJSON.string(oauth["accessToken"]),
              !accessToken.isEmpty
        else {
            throw CredentialError.oauthRequired(provider: .claude)
        }
        let scopes = oauth["scopes"] as? [String] ?? []
        if !scopes.isEmpty, !scopes.contains("user:profile") {
            throw CredentialError.missingProfileScope
        }
        var expiresAt: Date?
        if var expiry = ProviderJSON.double(oauth["expiresAt"]) {
            if expiry > 10_000_000_000 { expiry /= 1_000 }
            let expiryDate = Date(timeIntervalSince1970: expiry)
            guard expiryDate > now() else {
                if let refreshToken = ProviderJSON.string(oauth["refreshToken"]),
                   !refreshToken.isEmpty {
                    throw CredentialError.sessionRefreshRequired(provider: .claude)
                }
                throw CredentialError.unreadable(provider: .claude)
            }
            expiresAt = expiryDate
        }
        return ClaudeCredentials(accessToken: accessToken, scopes: scopes, expiresAt: expiresAt)
    }

    private static func readKeychainData() -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "Claude Code-credentials",
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else {
            return nil
        }
        return item as? Data
    }
}
