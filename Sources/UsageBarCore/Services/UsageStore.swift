import Foundation
import Observation

public struct ProviderState: Equatable, Sendable {
    public var usage: ProviderUsage?
    public var errorMessage: String?
    public var isRefreshing: Bool
    public var isStale: Bool

    public init(
        usage: ProviderUsage? = nil,
        errorMessage: String? = nil,
        isRefreshing: Bool = false,
        isStale: Bool = false
    ) {
        self.usage = usage
        self.errorMessage = errorMessage
        self.isRefreshing = isRefreshing
        self.isStale = isStale
    }
}

@MainActor
@Observable
public final class UsageStore {
    public private(set) var states: [ProviderID: ProviderState]

    public init() {
        self.states = Dictionary(uniqueKeysWithValues: ProviderID.allCases.map {
            ($0, ProviderState())
        })
    }

    public var isRefreshing: Bool {
        states.values.contains(where: \.isRefreshing)
    }

    public func begin(_ provider: ProviderID) {
        var state = states[provider] ?? ProviderState()
        state.isRefreshing = true
        states[provider] = state
    }

    public func succeed(_ usage: ProviderUsage) {
        states[usage.provider] = ProviderState(
            usage: usage,
            errorMessage: nil,
            isRefreshing: false,
            isStale: false
        )
    }

    public func fail(_ provider: ProviderID, message: String) {
        var state = states[provider] ?? ProviderState()
        state.errorMessage = message
        state.isRefreshing = false
        state.isStale = state.usage != nil
        states[provider] = state
    }
}
