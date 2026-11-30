import AppKit
import ApplicationServices
import CoreGraphics
import OSLog

/// Ejecuta la secuencia de Atlas 1.1alt:
/// 1. Guarda la posición actual del ratón.
/// 2. Invoca Mission Control.
/// 3. Sube el puntero al borde superior de la pantalla para desplegar las miniaturas de escritorios.
/// 4. Restaura el ratón a su posición anterior.
@MainActor
final class MissionControlLauncherService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "MissionControlLauncher")
    private let missionControlUrl = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
    private var isRunningSequence = false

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

        // 1. Guardar la posición actual del ratón en coordenadas globales de pantalla (Quartz)
        guard let originalCursorLocation = CGEvent(source: nil)?.location else {
            logger.error("No se pudo leer la posición actual del ratón.")
            return
        }

        let hasAccessibility = ensureAccessibilityPermission()
        if !hasAccessibility {
            logger.warning("Falta permiso de Accesibilidad; los eventos de ratón podrían no expandir la barra de escritorios.")
        }

        let displayBounds = displayBounds(containing: originalCursorLocation)
        let eventSource = CGEventSource(stateID: .hidSystemState)

        // 2. Invocar Mission Control
        let launched = await launchMissionControl(eventSource: eventSource)
        guard launched else {
            logger.error("No se pudo invocar Mission Control.")
            return
        }

        // Esperar a que Mission Control termine su animación de entrada
        try? await Task.sleep(for: .milliseconds(320))

        // 3. Subir el ratón al borde superior del monitor activo para desplegar los escritorios
        let topApproachPoint = CGPoint(x: displayBounds.midX, y: displayBounds.minY + 12)
        let topNearEdgePoint = CGPoint(x: displayBounds.midX, y: displayBounds.minY + 2)
        let topEdgePoint = CGPoint(x: displayBounds.midX, y: displayBounds.minY)

        moveCursor(to: topApproachPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(35))

        moveCursor(to: topNearEdgePoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(35))

        moveCursor(to: topEdgePoint, source: eventSource)

        // Dar tiempo a Mission Control para detectar el puntero arriba y expandir las miniaturas
        try? await Task.sleep(for: .milliseconds(280))

        // 4. Restaurar el ratón a su posición anterior
        moveCursor(to: originalCursorLocation, source: eventSource)
        try? await Task.sleep(for: .milliseconds(50))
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
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
