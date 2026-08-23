import AppKit
import SwiftUI
import UsageBarCore

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let store: UsageStore
    private let onRefresh: () -> Void

    init(
        store: UsageStore,
        notifications: LimitNotificationController,
        loginItem: LoginItemController,
        onRefresh: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.store = store
        self.onRefresh = onRefresh
        self.statusItem = NSStatusBar.system.statusItem(withLength: 30)
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 340, height: 460)
        popover.contentViewController = NSHostingController(
            rootView: UsagePopoverView(
                store: store,
                notifications: notifications,
                loginItem: loginItem,
                onRefresh: onRefresh,
                onQuit: onQuit
            )
        )

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.imagePosition = .imageOnly
        }
        updateImage()
    }

    func updateImage() {
        let chatGPT = store.states[.chatGPT]?.usage?.displayedRemainingFraction
        let claude = store.states[.claude]?.usage?.displayedRemainingFraction
        let stale = store.states.values.contains(where: \.isStale)
        statusItem.button?.image = StatusBarImageRenderer.render(
            chatGPT: chatGPT,
            claude: claude,
            stale: stale
        )
        statusItem.button?.setAccessibilityLabel(
            StatusBarImageRenderer.accessibilityLabel(chatGPT: chatGPT, claude: claude)
        )
        statusItem.button?.toolTip = "UsageBar — click for usage and reset times"
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            onRefresh()
        }
    }
}
