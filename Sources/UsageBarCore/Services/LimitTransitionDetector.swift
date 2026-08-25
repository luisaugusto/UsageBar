import Foundation

public struct LimitEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case justReached
        case currentlyReached
    }

    public enum Consequence: Equatable, Sendable {
        case willUseCredits
        case blockedOrFallback
        case unknown
    }

    public let provider: ProviderID
    public let kind: Kind
    public let consequence: Consequence
    public let windowID: String?
    public let windowLabel: String?
    public let resetsAt: Date?

    public init(
        provider: ProviderID,
        kind: Kind,
        consequence: Consequence,
        windowID: String? = nil,
        windowLabel: String? = nil,
        resetsAt: Date?
    ) {
        self.provider = provider
        self.kind = kind
        self.consequence = consequence
        self.windowID = windowID
        self.windowLabel = windowLabel
        self.resetsAt = resetsAt
    }

    public var notificationIdentifier: String {
        let cycle = resetsAt.map { String(Int64($0.timeIntervalSince1970)) } ?? "unknown"
        return "UsageBar.\(provider.rawValue).\(windowID ?? "general").\(cycle)"
    }
}

@MainActor
public final class LimitTransitionDetector {
    private let defaults: UserDefaults
    private let namespace = "UsageBar.limit"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func evaluate(_ usage: ProviderUsage) -> LimitEvent? {
        let observedKey = "\(namespace).observed.\(usage.provider.rawValue)"
        let hadObservation = defaults.object(forKey: observedKey) != nil
        let previouslyReached = defaults.bool(forKey: observedKey)
        let reachedWindows = usage.generalWindows
            .filter { $0.remainingFraction == 0 }
            .sorted { lhs, rhs in
                if lhs.resetsAt != rhs.resetsAt {
                    return resetSortsBefore(lhs.resetsAt, rhs.resetsAt)
                }
                return lhs.id < rhs.id
            }
        let candidates: [UsageWindow] = if reachedWindows.isEmpty,
                                           usage.generalLimitReached,
                                           let fallback = usage.limitingGeneralWindow {
            [fallback]
        } else {
            reachedWindows
        }

        guard usage.generalLimitReached || !candidates.isEmpty else {
            defaults.set(false, forKey: observedKey)
            for window in usage.generalWindows {
                defaults.removeObject(forKey: deliveredKey(provider: usage.provider, windowID: window.id))
            }
            defaults.removeObject(forKey: deliveredKey(provider: usage.provider, windowID: nil))
            return nil
        }

        guard let eventWindow = candidates.first(where: { window in
            defaults.string(forKey: deliveredKey(provider: usage.provider, windowID: window.id))
                != cycle(for: window.resetsAt)
        }) else {
            defaults.set(true, forKey: observedKey)
            return nil
        }

        let kind: LimitEvent.Kind = hadObservation && !previouslyReached
            ? .justReached
            : hadObservation ? .justReached : .currentlyReached
        let consequence: LimitEvent.Consequence
        switch usage.creditState {
        case .active:
            consequence = .willUseCredits
        case .unavailable:
            consequence = .blockedOrFallback
        case .available, .unknown:
            consequence = .unknown
        }

        defaults.set(true, forKey: observedKey)
        return LimitEvent(
            provider: usage.provider,
            kind: kind,
            consequence: consequence,
            windowID: eventWindow.id,
            windowLabel: eventWindow.label,
            resetsAt: eventWindow.resetsAt
        )
    }

    public func markDelivered(_ event: LimitEvent) {
        let key = deliveredKey(provider: event.provider, windowID: event.windowID)
        defaults.set(cycle(for: event.resetsAt), forKey: key)
    }

    private func deliveredKey(provider: ProviderID, windowID: String?) -> String {
        "\(namespace).delivered.\(provider.rawValue).\(windowID ?? "general")"
    }

    private func cycle(for reset: Date?) -> String {
        reset.map { String(Int64($0.timeIntervalSince1970)) } ?? "unknown"
    }

    private func resetSortsBefore(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (.none, .some): true
        case (.some, .none): false
        case (.none, .none): false
        case (.some(let lhs), .some(let rhs)): lhs < rhs
        }
    }
}
