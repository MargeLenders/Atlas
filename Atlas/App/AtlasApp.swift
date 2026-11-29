import AppKit
import SwiftUI

@main
struct AtlasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permissionService = ScreenCapturePermissionService()
    private let windowDiscoveryService = WindowDiscoveryService()
    private let windowFocusService = WindowFocusService()
    private lazy var windowSpaceMoverService = WindowSpaceMoverService(
        windowFocusService: windowFocusService
    )
    private lazy var overlayWindowController = OverlayWindowController(
        permissionService: permissionService,
        windowDiscoveryService: windowDiscoveryService,
        windowFocusService: windowFocusService,
        windowSpaceMoverService: windowSpaceMoverService
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        permissionService.refreshPermissionStatus()
        overlayWindowController.showOverlay()
        loadWindowsIfPermitted()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        permissionService.refreshPermissionStatus()
        overlayWindowController.updateWindowLevels()
        loadWindowsIfPermitted()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func loadWindowsIfPermitted() {
        guard permissionService.hasPermission else { return }
        Task {
            await windowDiscoveryService.loadWindows()
        }
    }
}
