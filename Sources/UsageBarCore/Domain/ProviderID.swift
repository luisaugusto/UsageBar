import Foundation

public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case chatGPT
    case claude

    public var displayName: String {
        switch self {
        case .chatGPT: "ChatGPT"
        case .claude: "Claude"
        }
    }
}
