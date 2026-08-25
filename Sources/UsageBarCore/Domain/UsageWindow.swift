import Foundation

public struct UsageWindow: Equatable, Sendable, Identifiable {
    public enum Scope: Equatable, Sendable {
        case general
        case model(String)
    }

    public let id: String
    public let label: String
    public let scope: Scope
    public let usedFraction: Double
    public let resetsAt: Date?

    public init(
        id: String,
        label: String,
        scope: Scope,
        usedFraction: Double,
        resetsAt: Date?
    ) {
        self.id = id
        self.label = label
        self.scope = scope
        self.usedFraction = usedFraction
        self.resetsAt = resetsAt
    }

    public var remainingFraction: Double {
        min(1, max(0, 1 - usedFraction))
    }
}
