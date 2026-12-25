import AppKit
import ApplicationServices
import CoreGraphics
import OSLog

/// Ejecuta la apertura de Mission Control con la barra de Spaces desplegada:
/// 1. Si Mission Control ya está abierto, lo cierra directamente sin mover el cursor.
/// 2. Si está cerrado, guarda la posición del cursor, lo coloca en el borde superior del monitor activo,
///    invoca Mission Control al instante y devuelve el cursor a su posición original.
@MainActor
final class MissionControlLauncherService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "MissionControlLauncher")
    private let missionControlUrl = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
    private let coreDock: any CoreDockControlling
    private var isRunningSequence = false

    init(coreDock: any CoreDockControlling = CoreDockBridge()) {
        self.coreDock = coreDock
    }

    var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    func ensureAccessibilityPermission() -> Bool {
        if AXIsProcessTrusted() {
            return true
        }
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        return false
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func runSequence() async {
        guard !isRunningSequence else {
            logger.debug("Secuencia ya en curso; ignorando disparo simultáneo.")
            return
        }
        isRunningSequence = true
        defer { isRunningSequence = false }

        let eventSource = CGEventSource(stateID: .hidSystemState)

        // Si Mission Control ya está abierto, cerrarlo sin mover el cursor.
        if await isMissionControlActive() {
            logger.debug("Mission Control ya activo; cerrando directamente.")
            await invokeMissionControlFast(eventSource: eventSource)
            return
        }

        let hasAccessibility = ensureAccessibilityPermission()
        if !hasAccessibility {
            logger.warning("Falta permiso de Accesibilidad; los eventos de ratón podrían no expandir la barra de escritorios.")
        }

        guard let originalCursorLocation = CGEvent(source: nil)?.location else {
            logger.error("No se pudo leer la posición actual del ratón.")
            await invokeMissionControlFast(eventSource: eventSource)
            return
        }

        let displayBounds = displayBounds(containing: originalCursorLocation)
        let topEdgePoint = CGPoint(
            x: displayBounds.minX + min(100, displayBounds.width / 2),
            y: displayBounds.minY
        )

        // 1. Posicionar el cursor en el borde superior justo antes de invocar Mission Control.
        moveCursor(to: topEdgePoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(15))

        // 2. Invocar Mission Control instantáneamente.
        await invokeMissionControlFast(eventSource: eventSource)

        // 3. Devolver el cursor a su posición original.
        try? await Task.sleep(for: .milliseconds(45))
        moveCursor(to: originalCursorLocation, source: eventSource)
    }

    // MARK: - Helpers de Mission Control y Dock

    private func invokeMissionControlFast(eventSource: CGEventSource?) async {
        if coreDock.triggerMissionControl() {
            return
        }
        _ = await launchMissionControl(eventSource: eventSource)
    }

    private func isMissionControlActive() async -> Bool {
        guard AXIsProcessTrusted(),
              let dockPid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else {
            return false
        }

        return await Task.detached(priority: .userInitiated) {
            Self.checkMissionControlActiveSynchronously(dockProcessId: dockPid)
        }.value
    }

    nonisolated private static func checkMissionControlActiveSynchronously(dockProcessId: pid_t) -> Bool {
        let dockElement = AXUIElementCreateApplication(dockProcessId)
        AXUIElementSetMessagingTimeout(dockElement, 0.4)
        var childrenRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenRef)
        guard error == .success, let children = childrenRef as? [AXUIElement] else {
            return false
        }

        for child in children {
            var identifierRef: CFTypeRef?
            let idError = AXUIElementCopyAttributeValue(child, kAXIdentifierAttribute as CFString, &identifierRef)
            if idError == .success, let identifier = identifierRef as? String, identifier == "mc" {
                return true
            }
        }
        return false
    }

    private func launchMissionControl(eventSource: CGEventSource?) async -> Bool {
        if FileManager.default.fileExists(atPath: missionControlUrl.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            do {
                _ = try await NSWorkspace.shared.openApplication(
                    at: missionControlUrl,
                    configuration: configuration
                )
                return true
            } catch {
                logger.warning("Falló abrir Mission Control.app, usando atajo Control+Arriba: \(error.localizedDescription)")
            }
        }

        // Respaldo: enviar Control + Flecha Arriba (keyCode 126)
        postControlUpArrow(source: eventSource)
        return true
    }

    // MARK: - Helpers de cursor y teclado

    private func displayBounds(containing point: CGPoint) -> CGRect {
        var displayId: CGDirectDisplayID = CGMainDisplayID()
        var displayCount: UInt32 = 0
        let result = CGGetDisplaysWithPoint(point, 1, &displayId, &displayCount)
        if result == .success, displayCount > 0 {
            return CGDisplayBounds(displayId)
        }
        return CGDisplayBounds(CGMainDisplayID())
    }

    private func moveCursor(to point: CGPoint, source: CGEventSource?) {
        CGWarpMouseCursorPosition(point)
        if let moveEvent = CGEvent(
            mouseEventSource: source,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ) {
            moveEvent.post(tap: .cghidEventTap)
        }
    }

    private func postControlUpArrow(source: CGEventSource?) {
        let upArrowKeyCode: CGKeyCode = 126
        let flags: CGEventFlags = [.maskControl, .maskNumericPad, .maskSecondaryFn]

        guard let keyDown = CGEvent(
            keyboardEventSource: source,
            virtualKey: upArrowKeyCode,
            keyDown: true
        ),
        let keyUp = CGEvent(
            keyboardEventSource: source,
            virtualKey: upArrowKeyCode,
            keyDown: false
        ) else {
            return
        }

        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        keyUp.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
