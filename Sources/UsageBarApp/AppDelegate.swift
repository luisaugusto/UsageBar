import AppKit
import UsageBarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private var coordinator: UsageRefreshCoordinator?
    private var statusController: StatusItemController?
    private var notificationController: LimitNotificationController?
    private var pollTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let providers: [any UsageProvider] = [
            OpenAIUsageProvider(credentialLoader: OpenAICredentialLoader()),
            ClaudeUsageProvider(
                credentialLoader: ClaudeCredentialLoader(),
                claudeVersion: Self.detectClaudeVersion()
            ),
        ]
        let coordinator = UsageRefreshCoordinator(providers: providers, store: store)
        let notifications = LimitNotificationController()
        let loginItem = LoginItemController()

        self.coordinator = coordinator
        self.notificationController = notifications
        self.statusController = StatusItemController(
            store: store,
            notifications: notifications,
            loginItem: loginItem,
            onRefresh: { [weak self] in self?.startRefresh(reason: .userInitiated) },
            onQuit: { NSApp.terminate(nil) }
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        startRefresh(reason: .startup)
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(300))
                } catch {
                    return
                }
                await self?.refresh(reason: .background)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTask?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func workspaceDidWake() {
        startRefresh(reason: .background)
    }

    private func startRefresh(reason: RefreshReason) {
        Task { @MainActor [weak self] in
            await self?.refresh(reason: reason)
        }
    }

    private func refresh(reason: RefreshReason) async {
        guard let coordinator else { return }
        await coordinator.refresh(reason: reason)
        statusController?.updateImage()
        if let notificationController {
            await notificationController.evaluateAndNotify(states: store.states)
        }
    }

    private static func detectClaudeVersion() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appending(path: ".local/bin/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        guard let executable = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) else { return "unknown" }

        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["--version"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return "unknown" }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: " ").first.map(String.init) ?? "unknown"
        } catch {
            return "unknown"
        }
    }
}
