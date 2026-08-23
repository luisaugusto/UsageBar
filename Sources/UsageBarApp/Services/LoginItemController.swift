import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItemController {
    private(set) var isEnabled: Bool
    private(set) var errorMessage: String?

    init() {
        self.isEnabled = SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            isEnabled = enabled
            errorMessage = nil
        } catch {
            isEnabled = SMAppService.mainApp.status == .enabled
            errorMessage = "Launch at Login could not be changed: \(error.localizedDescription)"
        }
    }
}
