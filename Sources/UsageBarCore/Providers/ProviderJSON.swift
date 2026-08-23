import Foundation

public enum CredentialError: Error, LocalizedError, Equatable, Sendable {
    case notFound(provider: ProviderID)
    case oauthRequired(provider: ProviderID)
    case missingProfileScope
    case sessionRefreshRequired(provider: ProviderID)
    case unreadable(provider: ProviderID)

    public var errorDescription: String? {
        switch self {
        case .notFound(.chatGPT):
            "No Codex login found. Run `codex login`."
        case .notFound(.claude):
            "No Claude subscription login found. Run `claude /login`."
        case .oauthRequired(.chatGPT):
            "Codex is using API-key authentication. Run `codex login` with your ChatGPT subscription."
        case .oauthRequired(.claude):
            "Claude subscription OAuth credentials are required. Run `claude /login`."
        case .missingProfileScope:
            "Claude login lacks usage permission. Run `claude /login` and choose the Claude subscription login."
        case .sessionRefreshRequired(.claude):
            "Claude’s access token expired, but the existing login can still be refreshed. Use Claude Code once to refresh the session, then refresh UsageBar."
        case .sessionRefreshRequired(let provider):
            "\(provider.displayName) access token expired. Refresh the provider session, then refresh UsageBar."
        case .unreadable(let provider):
            "\(provider.displayName) credentials could not be read. Re-authenticate with the provider CLI."
        }
    }
}

enum ProviderJSON {
    static func object(from data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageProviderError.invalidResponse
        }
        return object
    }

    static func dictionary(_ value: Any?) -> [String: Any]? {
        value as? [String: Any]
    }

    static func array(_ value: Any?) -> [[String: Any]] {
        value as? [[String: Any]] ?? []
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let string as String: Double(string)
        default: nil
        }
    }

    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let value as Bool: value
        case let number as NSNumber: number.boolValue
        case let string as String: Bool(string)
        default: nil
        }
    }

    static func string(_ value: Any?) -> String? {
        value as? String
    }
}
