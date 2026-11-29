import AppKit
import SwiftUI

final class OverlayWindowController {
    private let permissionService: ScreenCapturePermissionService
    private let windowDiscoveryService: WindowDiscoveryService
    private let windowFocusService: WindowFocusService
    private var overlayWindows: [OverlayWindow] = []

    init(
        permissionService: ScreenCapturePermissionService,
        windowDiscoveryService: WindowDiscoveryService,
        windowFocusService: WindowFocusService
    ) {
        self.permissionService = permissionService
        self.windowDiscoveryService = windowDiscoveryService
        self.windowFocusService = windowFocusService
    }

    func showOverlay() {
        closeOverlayWindows()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let isPrimaryScreen = (screen == primaryScreen)
            let window = makeOverlayWindow(for: screen, isPrimaryScreen: isPrimaryScreen)
            overlayWindows.append(window)
            window.orderFrontRegardless()
        }

        NSApp.activate()

        if let primaryWindow = overlayWindows.first(where: { $0.screen == primaryScreen }) ?? overlayWindows.first {
            primaryWindow.makeKeyAndOrderFront(nil)
        }
    }

    func updateWindowLevels() {
        let targetLevel: NSWindow.Level = permissionService.hasPermission ? .screenSaver : .normal
        for window in overlayWindows {
            window.level = targetLevel
        }
    }

    func selectWindow(_ windowItem: WindowItem) {
        hideOverlayWindows()
        windowFocusService.focus(windowItem: windowItem)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.closeOverlayWindows()
            NSApp.terminate(nil)
        }
    }

    func dismissOverlay() {
        closeOverlayWindows()
        NSApp.terminate(nil)
    }

    private func makeOverlayWindow(for screen: NSScreen, isPrimaryScreen: Bool) -> OverlayWindow {
        let localBounds = NSRect(origin: .zero, size: screen.frame.size)
        let window = OverlayWindow(
            contentRect: localBounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = permissionService.hasPermission ? .screenSaver : .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.onEscapePressed = { [weak self] in
            self?.dismissOverlay()
        }

        let rootView = OverlayView(
            showsContent: isPrimaryScreen,
            permissionService: permissionService,
            windowDiscoveryService: windowDiscoveryService,
            onSelectWindow: { [weak self] windowItem in
                self?.selectWindow(windowItem)
            },
            onDismiss: { [weak self] in
                self?.dismissOverlay()
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = localBounds
        hostingView.autoresizingMask = [.width, .height]

        window.contentView = hostingView
        window.setFrame(screen.frame, display: true)

        return window
    }

    private func hideOverlayWindows() {
        for window in overlayWindows {
            window.orderOut(nil)
        }
    }

    private func closeOverlayWindows() {
        for window in overlayWindows {
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
    }
}

private final class OverlayWindow: NSWindow {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        let escapeKeyCode: UInt16 = 53
        if event.keyCode == escapeKeyCode {
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}
