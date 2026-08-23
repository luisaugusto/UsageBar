import Foundation

public struct OpenAICredentials: Equatable, Sendable {
    public let accessToken: String
    public let accountID: String?

    public init(accessToken: String, accountID: String?) {
        self.accessToken = accessToken
        self.accountID = accountID
    }
}

public struct OpenAICredentialLoader: Sendable {
    private let environment: [String: String]
    private let homeDirectory: URL

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
    }

    public func load() throws -> OpenAICredentials {
        let authURL: URL
        if let configured = environment["CODEX_HOME"], !configured.isEmpty {
            authURL = URL(fileURLWithPath: configured).appending(path: "auth.json")
        } else {
            authURL = homeDirectory.appending(path: ".codex/auth.json")
        }

        guard FileManager.default.fileExists(atPath: authURL.path) else {
            throw CredentialError.notFound(provider: .chatGPT)
        }
        guard let data = try? Data(contentsOf: authURL),
              let root = try? ProviderJSON.object(from: data)
        else {
            throw CredentialError.unreadable(provider: .chatGPT)
        }

        guard let tokens = ProviderJSON.dictionary(root["tokens"]),
              let accessToken = ProviderJSON.string(tokens["access_token"]),
              !accessToken.isEmpty
        else {
            if let apiKey = ProviderJSON.string(root["OPENAI_API_KEY"]), !apiKey.isEmpty {
                throw CredentialError.oauthRequired(provider: .chatGPT)
            }
            throw CredentialError.notFound(provider: .chatGPT)
        }

        return OpenAICredentials(
            accessToken: accessToken,
            accountID: ProviderJSON.string(tokens["account_id"])
        )
    }
}
