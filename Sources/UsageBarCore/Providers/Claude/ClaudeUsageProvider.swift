import Foundation

public actor ClaudeUsageProvider: UsageProvider {
    public nonisolated let id: ProviderID = .claude

    private let credentialsProvider: @Sendable (RefreshReason) throws -> ClaudeCredentials
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private let claudeVersion: String
    private var cachedCredentials: ClaudeCredentials?

    public init(
        credentials: ClaudeCredentials,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        now: @escaping @Sendable () -> Date = Date.init,
        claudeVersion: String = "unknown"
    ) {
        self.credentialsProvider = { _ in credentials }
        self.transport = transport
        self.now = now
        self.claudeVersion = claudeVersion
        self.cachedCredentials = credentials
    }

    public init(
        credentialLoader: ClaudeCredentialLoader,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        now: @escaping @Sendable () -> Date = Date.init,
        claudeVersion: String = "unknown"
    ) {
        self.credentialsProvider = { reason in
            try credentialLoader.load(userInitiated: reason != .background)
        }
        self.transport = transport
        self.now = now
        self.claudeVersion = claudeVersion
        self.cachedCredentials = nil
    }

    public func fetchUsage(reason: RefreshReason) async throws -> ProviderUsage {
        let credentials: ClaudeCredentials
        if let cachedCredentials,
           cachedCredentials.expiresAt.map({ $0 > now() }) ?? true {
            credentials = cachedCredentials
        } else {
            credentials = try credentialsProvider(reason)
            cachedCredentials = credentials
        }
        let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("claude-code/\(claudeVersion) UsageBar/1.0", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch let error as UsageProviderError {
            throw error
        } catch {
            throw UsageProviderError.transport("Claude usage refresh failed: \(error.localizedDescription)")
        }

        guard response.url?.scheme == "https", response.url?.host == "api.anthropic.com" else {
            throw UsageProviderError.invalidResponse
        }
        switch response.statusCode {
        case 200: break
        case 401, 403:
            cachedCredentials = nil
            throw UsageProviderError.authentication(provider: .claude)
        case 429:
            throw UsageProviderError.rateLimited(
                provider: .claude,
                retryAfter: retryAfter(from: response)
            )
        default:
            throw UsageProviderError.server(provider: .claude, statusCode: response.statusCode)
        }

        return try parse(data)
    }

    private func parse(_ data: Data) throws -> ProviderUsage {
        let root = try ProviderJSON.object(from: data)
        var windows: [UsageWindow] = []

        appendWindow(
            root["five_hour"],
            id: "claude-five-hour",
            label: "5-hour",
            scope: .general,
            allowsMissingReset: true,
            to: &windows
        )
        appendWindow(root["seven_day"], id: "claude-seven-day", label: "Weekly", scope: .general, to: &windows)
        appendWindow(root["seven_day_opus"], id: "claude-opus-weekly", label: "Opus weekly", scope: .model("Opus"), to: &windows)
        appendWindow(root["seven_day_sonnet"], id: "claude-sonnet-weekly", label: "Sonnet weekly", scope: .model("Sonnet"), to: &windows)

        for (index, limit) in ProviderJSON.array(root["limits"]).enumerated() {
            if ProviderJSON.string(limit["kind"]) == "weekly_scoped",
               let utilization = ProviderJSON.double(limit["percent"]),
               let resetsAt = parseDate(limit["resets_at"]),
               let scope = ProviderJSON.dictionary(limit["scope"]),
               let modelScope = ProviderJSON.dictionary(scope["model"]),
               let model = ProviderJSON.string(modelScope["display_name"])
                    ?? ProviderJSON.string(modelScope["model"]),
               !windows.contains(where: { $0.label == "\(model) weekly" }) {
                windows.append(
                    UsageWindow(
                        id: "claude-scoped-\(index)",
                        label: "\(model) weekly",
                        scope: .model(model),
                        usedFraction: utilization / 100,
                        resetsAt: resetsAt
                    )
                )
                continue
            }

            // Retain compatibility with the older nested shape.
            guard let scoped = ProviderJSON.dictionary(limit["weekly_scoped"]) else { continue }
            let model = ProviderJSON.string(scoped["display_name"])
                ?? ProviderJSON.string(scoped["model"])
                ?? "Model \(index + 1)"
            appendWindow(
                scoped,
                id: "claude-scoped-\(index)",
                label: "\(model) weekly",
                scope: .model(model),
                to: &windows
            )
        }

        guard windows.contains(where: { $0.scope == .general }) else {
            throw UsageProviderError.invalidResponse
        }

        let generalLimitReached = windows.contains {
            $0.scope == .general && $0.remainingFraction == 0
        }
        let extra = ProviderJSON.dictionary(root["extra_usage"])
        let enabled = ProviderJSON.bool(extra?["is_enabled"])
        let limit = ProviderJSON.double(extra?["monthly_limit"])
        let used = ProviderJSON.double(extra?["used_credits"])
        let balance: Double? = {
            guard let limit, let used else { return nil }
            return max(0, limit - used)
        }()

        let creditState: ProviderUsage.CreditState
        if enabled == true, generalLimitReached {
            creditState = .active(balance: balance)
        } else if enabled == true {
            creditState = .available(balance: balance)
        } else if enabled == false {
            creditState = .unavailable
        } else {
            creditState = .unknown
        }

        return ProviderUsage(
            provider: .claude,
            windows: windows,
            creditState: creditState,
            generalLimitReached: generalLimitReached,
            fetchedAt: now()
        )
    }

    private func appendWindow(
        _ value: Any?,
        id: String,
        label: String,
        scope: UsageWindow.Scope,
        allowsMissingReset: Bool = false,
        to windows: inout [UsageWindow]
    ) {
        guard let payload = ProviderJSON.dictionary(value),
              let utilization = ProviderJSON.double(payload["utilization"])
        else { return }
        let resetValue = payload["resets_at"]
        let resetsAt = parseDate(resetValue)
        let isMissingReset = resetValue == nil || resetValue is NSNull
        guard resetsAt != nil || (allowsMissingReset && utilization == 0 && isMissingReset) else { return }
        windows.append(
            UsageWindow(
                id: id,
                label: label,
                scope: scope,
                usedFraction: utilization / 100,
                resetsAt: resetsAt
            )
        )
    }

    private func parseDate(_ value: Any?) -> Date? {
        guard let string = ProviderJSON.string(value) else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }

    private func retryAfter(from response: HTTPURLResponse) -> TimeInterval? {
        response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
    }
}
