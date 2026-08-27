import Foundation

public struct ProviderUsage: Equatable, Sendable {
    public enum CreditState: Equatable, Sendable {
        case unavailable
        case available(balance: Double?)
        case active(balance: Double?)
        case unknown
    }

    public let provider: ProviderID
    public let windows: [UsageWindow]
    public let creditState: CreditState
    public let generalLimitReached: Bool
    public let fetchedAt: Date

    public init(
        provider: ProviderID,
        windows: [UsageWindow],
        creditState: CreditState,
        generalLimitReached: Bool,
        fetchedAt: Date
    ) {
        self.provider = provider
        self.windows = windows
        self.creditState = creditState
        self.generalLimitReached = generalLimitReached
        self.fetchedAt = fetchedAt
    }

    public var generalWindows: [UsageWindow] {
        windows.filter { $0.scope == .general }
    }

    public var modelWindows: [UsageWindow] {
        windows.filter {
            if case .model = $0.scope { return true }
            return false
        }
    }

    public var limitingGeneralWindow: UsageWindow? {
        generalWindows.min { lhs, rhs in
            if lhs.remainingFraction == rhs.remainingFraction {
                return resetSortsBefore(lhs.resetsAt, rhs.resetsAt)
            }
            return lhs.remainingFraction < rhs.remainingFraction
        }
    }

    public var reachedGeneralWindow: UsageWindow? {
        generalWindows
            .filter { $0.remainingFraction == 0 }
            .min { resetSortsBefore($0.resetsAt, $1.resetsAt) }
    }

    public var displayedWindow: UsageWindow? {
        if provider == .claude,
           let fiveHour = generalWindows.first(where: {
               $0.id == "claude-five-hour" || $0.label == "5-hour"
           }) {
            return fiveHour
        }
        if provider == .chatGPT,
           let fiveHour = generalWindows.first(where: {
               $0.id == "openai-primary" || $0.label == "5-hour"
           }) {
            return fiveHour
        }
        return limitingGeneralWindow
    }

    public var displayedRemainingFraction: Double? {
        displayedWindow?.remainingFraction
    }

    public var sortedWindows: [UsageWindow] {
        windows.sorted { lhs, rhs in
            let lhsRank = lhs.scope == .general ? 0 : 1
            let rhsRank = rhs.scope == .general ? 0 : 1
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            if lhs.resetsAt != rhs.resetsAt {
                return resetSortsBefore(lhs.resetsAt, rhs.resetsAt)
            }
            return lhs.label.localizedStandardCompare(rhs.label) == .orderedAscending
        }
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
