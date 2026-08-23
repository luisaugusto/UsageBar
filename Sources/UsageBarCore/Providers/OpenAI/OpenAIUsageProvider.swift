import Foundation

public struct OpenAIUsageProvider: UsageProvider {
    public let id: ProviderID = .chatGPT

    private let credentialsProvider: @Sendable () throws -> OpenAICredentials
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date

    public init(
        credentials: OpenAICredentials,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.credentialsProvider = { credentials }
        self.transport = transport
        self.now = now
    }

    public init(
        credentialLoader: OpenAICredentialLoader,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.credentialsProvider = { try credentialLoader.load() }
        self.transport = transport
        self.now = now
    }

    public func fetchUsage(reason: RefreshReason) async throws -> ProviderUsage {
        let credentials = try credentialsProvider()
        let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("UsageBar/1.0", forHTTPHeaderField: "User-Agent")
        if let accountID = credentials.accountID, !accountID.isEmpty {
            request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch let error as UsageProviderError {
            throw error
        } catch {
            throw UsageProviderError.transport("ChatGPT usage refresh failed: \(error.localizedDescription)")
        }

        guard response.url?.scheme == "https", response.url?.host == "chatgpt.com" else {
            throw UsageProviderError.invalidResponse
        }
        switch response.statusCode {
        case 200: break
        case 401, 403: throw UsageProviderError.authentication(provider: .chatGPT)
        case 429:
            throw UsageProviderError.rateLimited(
                provider: .chatGPT,
                retryAfter: retryAfter(from: response)
            )
        default:
            throw UsageProviderError.server(provider: .chatGPT, statusCode: response.statusCode)
        }

        return try parse(data)
    }

    private func parse(_ data: Data) throws -> ProviderUsage {
        let root = try ProviderJSON.object(from: data)
        guard let rateLimit = ProviderJSON.dictionary(root["rate_limit"]) else {
            throw UsageProviderError.invalidResponse
        }

        var windows: [UsageWindow] = []
        if let primary = ProviderJSON.dictionary(rateLimit["primary_window"]),
           let window = makeWindow(primary, id: "openai-primary", scope: .general) {
            windows.append(window)
        }
        if let secondary = ProviderJSON.dictionary(rateLimit["secondary_window"]),
           let window = makeWindow(secondary, id: "openai-secondary", scope: .general) {
            windows.append(window)
        }

        for (index, item) in ProviderJSON.array(root["additional_rate_limits"]).enumerated() {
            let name = ProviderJSON.string(item["limit_name"])
                ?? ProviderJSON.string(item["metered_feature"])
                ?? "Model limit \(index + 1)"
            guard let nestedRate = ProviderJSON.dictionary(item["rate_limit"]) else { continue }
            for (slot, key) in ["primary", "secondary"].enumerated() {
                guard let payload = ProviderJSON.dictionary(nestedRate["\(key)_window"]),
                      let window = makeWindow(
                        payload,
                        id: "openai-model-\(index)-\(slot)",
                        scope: .model(name),
                        forcedLabel: name
                      )
                else { continue }
                windows.append(window)
            }
        }

        guard windows.contains(where: { $0.scope == .general }) else {
            throw UsageProviderError.invalidResponse
        }

        let reachedFlag = ProviderJSON.bool(rateLimit["limit_reached"]) ?? false
        let generalLimitReached = reachedFlag || windows.contains {
            $0.scope == .general && $0.remainingFraction == 0
        }
        let allowed = ProviderJSON.bool(rateLimit["allowed"]) ?? !generalLimitReached
        let credits = ProviderJSON.dictionary(root["credits"])
        let hasCredits = ProviderJSON.bool(credits?["has_credits"])
        let unlimited = ProviderJSON.bool(credits?["unlimited"]) ?? false
        let balance = ProviderJSON.double(credits?["balance"])

        let creditState: ProviderUsage.CreditState
        if (hasCredits == true || unlimited), generalLimitReached, allowed {
            creditState = .active(balance: balance)
        } else if hasCredits == true || unlimited {
            creditState = .available(balance: balance)
        } else if hasCredits == false {
            creditState = .unavailable
        } else {
            creditState = .unknown
        }

        return ProviderUsage(
            provider: .chatGPT,
            windows: windows,
            creditState: creditState,
            generalLimitReached: generalLimitReached,
            fetchedAt: now()
        )
    }

    private func makeWindow(
        _ payload: [String: Any],
        id: String,
        scope: UsageWindow.Scope,
        forcedLabel: String? = nil
    ) -> UsageWindow? {
        guard let usedPercent = ProviderJSON.double(payload["used_percent"]),
              let reset = resetDate(payload)
        else { return nil }

        let duration = ProviderJSON.double(payload["limit_window_seconds"])
        return UsageWindow(
            id: id,
            label: forcedLabel ?? windowLabel(duration: duration),
            scope: scope,
            usedFraction: usedPercent / 100,
            resetsAt: reset
        )
    }

    private func resetDate(_ payload: [String: Any]) -> Date? {
        if var epoch = ProviderJSON.double(payload["reset_at"]) {
            if epoch > 10_000_000_000 { epoch /= 1_000 }
            return Date(timeIntervalSince1970: epoch)
        }
        if let delay = ProviderJSON.double(payload["reset_after_seconds"]) {
            return now().addingTimeInterval(delay)
        }
        return nil
    }

    private func windowLabel(duration: Double?) -> String {
        guard let duration else { return "Usage window" }
        if (14_400...21_600).contains(duration) { return "5-hour" }
        if (518_400...691_200).contains(duration) { return "Weekly" }
        if duration < 86_400 { return "\(max(1, Int(duration / 3_600)))‑hour" }
        return "\(max(1, Int(duration / 86_400)))‑day"
    }

    private func retryAfter(from response: HTTPURLResponse) -> TimeInterval? {
        response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
    }
}
