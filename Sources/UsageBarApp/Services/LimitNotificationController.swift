import Foundation
import Observation
import UserNotifications
import UsageBarCore

@MainActor
@Observable
final class LimitNotificationController {
    private let center: UNUserNotificationCenter
    private let detector: LimitTransitionDetector
    private let defaults: UserDefaults
    private let enabledKey = "UsageBar.notifications.enabled"

    private(set) var isEnabled: Bool

    init(
        center: UNUserNotificationCenter = .current(),
        detector: LimitTransitionDetector = LimitTransitionDetector(),
        defaults: UserDefaults = .standard
    ) {
        self.center = center
        self.detector = detector
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: enabledKey)
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                isEnabled = granted
                defaults.set(granted, forKey: enabledKey)
            } catch {
                isEnabled = false
                defaults.set(false, forKey: enabledKey)
            }
        } else {
            isEnabled = false
            defaults.set(false, forKey: enabledKey)
        }
    }

    func evaluateAndNotify(states: [ProviderID: ProviderState]) async {
        guard isEnabled else { return }
        for provider in ProviderID.allCases {
            guard let usage = states[provider]?.usage else { continue }
            var remainingEvents = usage.generalWindows.count
            while remainingEvents > 0,
                  let event = detector.evaluate(usage) {
                guard await deliver(event) else { break }
                detector.markDelivered(event)
                remainingEvents -= 1
            }
        }
    }

    private func deliver(_ event: LimitEvent) async -> Bool {
        let content = UNMutableNotificationContent()
        let window = event.windowLabel.map { " \($0)" } ?? ""
        content.title = "\(event.provider.displayName)\(window) usage limit reached"
        let resetText = event.resetsAt.map {
            " until it resets \($0.formatted(date: .omitted, time: .shortened))"
        } ?? ""
        switch event.consequence {
        case .willUseCredits:
            content.body = "Included usage is exhausted. Further usage will use credits\(resetText)."
        case .blockedOrFallback:
            content.body = "Included usage is exhausted. Usage may be blocked or use a fallback\(resetText)."
        case .unknown:
            content.body = "Included usage is exhausted\(resetText). Check the provider before continuing."
        }
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: event.notificationIdentifier,
            content: content,
            trigger: nil
        )
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }
}
