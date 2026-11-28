import AppKit
import CoreGraphics
import Observation

@Observable
final class ScreenCapturePermissionService {
    private(set) var hasPermission: Bool

    init() {
        self.hasPermission = CGPreflightScreenCaptureAccess()
    }

    func refreshPermissionStatus() {
        hasPermission = CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestPermission() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        hasPermission = granted || CGPreflightScreenCaptureAccess()
        return hasPermission
    }

    func openSystemSettings() {
        guard let settingsUrl = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else {
            return
        }
        NSWorkspace.shared.open(settingsUrl)
    }
}
