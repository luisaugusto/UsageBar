import Foundation

@MainActor
public final class UsageRefreshCoordinator {
    private enum Outcome: Sendable {
        case success(ProviderUsage)
        case failure(ProviderID, String, TimeInterval?)
    }

    private let providers: [any UsageProvider]
    private let store: UsageStore
    private let now: @Sendable () -> Date
    private var refreshInFlight = false
    private var pendingReason: RefreshReason?
    private var retryDeadlines: [ProviderID: Date] = [:]

    public init(
        providers: [any UsageProvider],
        store: UsageStore,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.providers = providers
        self.store = store
        self.now = now
    }

    public func refresh(reason: RefreshReason) async {
        guard !refreshInFlight else {
            pendingReason = higherPriority(pendingReason, reason)
            return
        }
        refreshInFlight = true
        var nextReason: RefreshReason? = reason

        while let currentReason = nextReason {
            pendingReason = nil
            await performRefresh(reason: currentReason)
            nextReason = pendingReason
        }

        refreshInFlight = false
    }

    private func performRefresh(reason: RefreshReason) async {
        let currentTime = now()
        let eligibleProviders = providers.filter { provider in
            guard let deadline = retryDeadlines[provider.id] else { return true }
            return currentTime >= deadline
        }
        guard !eligibleProviders.isEmpty else { return }

        for provider in eligibleProviders {
            store.begin(provider.id)
        }

        await withTaskGroup(of: Outcome.self) { group in
            for provider in eligibleProviders {
                group.addTask {
                    do {
                        return .success(try await provider.fetchUsage(reason: reason))
                    } catch let error as UsageProviderError {
                        let retryDelay: TimeInterval? = if case .rateLimited(_, let declared) = error {
                            max(1, declared ?? 300)
                        } else {
                            nil
                        }
                        return .failure(provider.id, error.localizedDescription, retryDelay)
                    } catch {
                        return .failure(provider.id, error.localizedDescription, nil)
                    }
                }
            }

            for await outcome in group {
                switch outcome {
                case .success(let usage):
                    retryDeadlines.removeValue(forKey: usage.provider)
                    store.succeed(usage)
                case .failure(let provider, let message, let retryDelay):
                    if let retryDelay {
                        retryDeadlines[provider] = now().addingTimeInterval(retryDelay)
                    }
                    store.fail(provider, message: message)
                }
            }
        }
    }

    private func higherPriority(
        _ existing: RefreshReason?,
        _ candidate: RefreshReason
    ) -> RefreshReason {
        guard let existing else { return candidate }
        return priority(candidate) > priority(existing) ? candidate : existing
    }

    private func priority(_ reason: RefreshReason) -> Int {
        switch reason {
        case .background: 0
        case .startup: 1
        case .userInitiated: 2
        }
    }
}
