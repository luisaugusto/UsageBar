import Foundation

public enum RefreshReason: Equatable, Sendable {
    case startup
    case background
    case userInitiated
}

public protocol UsageProvider: Sendable {
    var id: ProviderID { get }
    func fetchUsage(reason: RefreshReason) async throws -> ProviderUsage
}

public enum UsageProviderError: Error, LocalizedError, Equatable, Sendable {
    case authentication(provider: ProviderID)
    case rateLimited(provider: ProviderID, retryAfter: TimeInterval?)
    case invalidResponse
    case server(provider: ProviderID, statusCode: Int)
    case transport(String)

    public var retryAfter: TimeInterval? {
        if case .rateLimited(_, let value) = self { return value }
        return nil
    }

    public var errorDescription: String? {
        switch self {
        case .authentication(.chatGPT):
            return "ChatGPT authentication expired. Run `codex login`, then refresh."
        case .authentication(.claude):
            return "Claude rejected the current access token. Use Claude Code once to refresh the existing session, then refresh UsageBar. If Claude Code reports that the login expired, sign in there."
        case .rateLimited(let provider, let retryAfter):
            if let retryAfter {
                let minutes = max(1, Int(ceil(retryAfter / 60)))
                return "\(provider.displayName) temporarily rate limited. Retrying in \(minutes) minutes."
            }
            return "\(provider.displayName) temporarily rate limited."
        case .invalidResponse:
            return "The provider returned usage data in an unsupported format."
        case .server(let provider, let statusCode):
            return "\(provider.displayName) usage request failed with HTTP \(statusCode)."
        case .transport(let message):
            return message
        }
    }
}
