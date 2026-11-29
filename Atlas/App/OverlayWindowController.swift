import AppKit
import SwiftUI

final class OverlayWindowController {
    private let permissionService: ScreenCapturePermissionService
    private let windowDiscoveryService: WindowDiscoveryService
    private let windowFocusService: WindowFocusService
    private let windowSpaceMoverService: WindowSpaceMoverService
    private var overlayWindows: [OverlayWindow] = []
    private var isMovingWindow = false

    init(
        permissionService: ScreenCapturePermissionService,
        windowDiscoveryService: WindowDiscoveryService,
        windowFocusService: WindowFocusService,
        windowSpaceMoverService: WindowSpaceMoverService
    ) {
        self.permissionService = permissionService
        self.windowDiscoveryService = windowDiscoveryService
        self.windowFocusService = windowFocusService
        self.windowSpaceMoverService = windowSpaceMoverService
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
        guard !isMovingWindow else { return }
        hideOverlayWindows()
        windowFocusService.focus(windowItem: windowItem)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.closeOverlayWindows()
            NSApp.terminate(nil)
        }
    }

    func moveWindow(_ windowItem: WindowItem, toSpace targetSpace: SpaceInfo) {
        print("[Atlas][Mover] Inicio moveWindow: \(windowItem.appName) (id: \(windowItem.id)) -> \(targetSpace.name) (id: \(targetSpace.id))")
        guard !isMovingWindow else {
            print("[Atlas][Mover] Abortado: ya hay un movimiento en curso.")
            return
        }
        guard windowItem.spaceId != targetSpace.id else {
            print("[Atlas][Mover] Abortado: ya está en \(targetSpace.name).")
            return
        }

        // 1. Intento silencioso primero (por si el sistema permite SkyLight directo)
        if windowDiscoveryService.moveWindow(windowId: windowItem.id, toSpace: targetSpace) {
            print("[Atlas][Mover] Movida silenciosamente vía SkyLight.")
            return
        }

        // 2. Plan B compatible con SIP: sujetar barra de título + Control + Flechas
        guard let sourceSpaceId = windowItem.spaceId,
              let sourceSpace = windowDiscoveryService.spaces.first(where: { $0.id == sourceSpaceId }) else {
            print("[Atlas][Mover] Abortado: no se encontró sourceSpace para \(String(describing: windowItem.spaceId)).")
            return
        }

        let hasAccessibility = windowSpaceMoverService.ensureAccessibilityPermission()
        print("[Atlas][Mover] AXIsProcessTrusted = \(hasAccessibility)")
        if !hasAccessibility {
            print("[Atlas][Mover] Falta permiso en 'Control de dispositivos y acceso a los datos'.")
            for window in overlayWindows {
                window.level = .normal
            }
            windowDiscoveryService.showStatusBanner("Activa Atlas en Control de dispositivos y acceso a los datos")
            windowSpaceMoverService.openAccessibilitySettings()
            return
        }

        isMovingWindow = true
        hideOverlayWindows()

        Task { [weak self] in
            guard let self else { return }
            let moved = await self.windowSpaceMoverService.moveWindow(
                windowItem,
                from: sourceSpace,
                to: targetSpace,
                allSpaces: self.windowDiscoveryService.spaces
            )

            self.isMovingWindow = false
            self.showOverlay()
            await self.windowDiscoveryService.loadWindows()

            let updatedSpace = self.windowDiscoveryService.windows.first(where: { $0.id == windowItem.id })?.spaceLabel ?? "desconocido"
            print("[Atlas][Mover] Resultado final: moved=\(moved), Space actual de ventana=\(updatedSpace)")

            if moved {
                self.windowDiscoveryService.showStatusBanner("Ventana ahora en \(updatedSpace)")
            }
        }
    }

    func dismissOverlay() {
        guard !isMovingWindow else { return }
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
            onMoveWindow: { [weak self] windowItem, targetSpace in
                self?.moveWindow(windowItem, toSpace: targetSpace)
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
