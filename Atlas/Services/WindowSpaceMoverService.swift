import AppKit
import ApplicationServices
import CoreGraphics
import OSLog

final class WindowSpaceMoverService {
    private let logger = Logger(subsystem: "com.miguel.Atlas", category: "WindowSpaceMover")
    private let windowFocusService: WindowFocusService

    init(windowFocusService: WindowFocusService) {
        self.windowFocusService = windowFocusService
    }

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

    func moveWindow(
        _ windowItem: WindowItem,
        from sourceSpace: SpaceInfo,
        to targetSpace: SpaceInfo,
        allSpaces: [SpaceInfo]
    ) async -> Bool {
        let orderedSpaces = allSpaces.filter { !$0.isFullScreen }
        guard let sourceIndex = orderedSpaces.firstIndex(where: { $0.id == sourceSpace.id }),
              let targetIndex = orderedSpaces.firstIndex(where: { $0.id == targetSpace.id }) else {
            logger.warning("No se pudieron determinar los índices de los Spaces.")
            return false
        }

        let stepDelta = targetIndex - sourceIndex
        print("[Atlas][Mover] sourceIndex=\(sourceIndex) (\(sourceSpace.name)), targetIndex=\(targetIndex) (\(targetSpace.name)), delta=\(stepDelta)")
        guard stepDelta != 0 else { return true }

        guard ensureAccessibilityPermission() else {
            print("[Atlas][Mover] Sin permiso AX dentro de moveWindow.")
            logger.warning("Falta permiso de Accesibilidad para mover ventanas entre Spaces.")
            return false
        }

        let originalCursorLocation = CGEvent(source: nil)?.location

        // 1. Enfocar la ventana (y cambiar a su Space origen si hacía falta)
        print("[Atlas][Mover] Paso 1: enfocando \(windowItem.appName)...")
        windowFocusService.focus(windowItem: windowItem)
        let focusDelayMs: UInt64 = sourceSpace.isCurrent ? 180 : 520
        try? await Task.sleep(for: .milliseconds(focusDelayMs))

        // 2. Calcular punto seguro en la barra de título (evitando los botones rojo/amarillo/verde)
        let grabPoint = titleBarGrabPoint(for: windowItem)
        let dragPoint = CGPoint(x: grabPoint.x + 2, y: grabPoint.y)
        print("[Atlas][Mover] Paso 2: agarrando barra de título en (\(Int(grabPoint.x)), \(Int(grabPoint.y))) (frame: \(windowItem.frame))")

        // 3. Sujetar la barra de título
        postMouseEvent(type: .mouseMoved, at: grabPoint)
        try? await Task.sleep(for: .milliseconds(40))
        postMouseEvent(type: .leftMouseDown, at: grabPoint)
        try? await Task.sleep(for: .milliseconds(90))
        postMouseEvent(type: .leftMouseDragged, at: dragPoint)
        try? await Task.sleep(for: .milliseconds(70))

        // 4. Cambiar de Space con Control + Flecha Izquierda/Derecha (123 / 124)
        let arrowKeyCode: CGKeyCode = stepDelta > 0 ? 124 : 123
        let stepsCount = abs(stepDelta)

        for step in 1...stepsCount {
            print("[Atlas][Mover] Paso 3.\(step)/\(stepsCount): enviando Control + \(stepDelta > 0 ? "→" : "←") (keyCode \(arrowKeyCode))")
            postControlArrowKey(keyCode: arrowKeyCode)
            try? await Task.sleep(for: .milliseconds(480))
        }

        // 5. Soltar la ventana en el Space destino y restaurar el cursor
        print("[Atlas][Mover] Paso 4: soltando ratón y restaurando cursor.")
        postMouseEvent(type: .leftMouseUp, at: dragPoint)
        try? await Task.sleep(for: .milliseconds(120))

        if let originalCursorLocation {
            postMouseEvent(type: .mouseMoved, at: originalCursorLocation)
        }

        logger.info("Secuencia de arrastre completada: \(windowItem.appName, privacy: .public) -> \(targetSpace.name, privacy: .public)")
        return true
    }

    private func titleBarGrabPoint(for windowItem: WindowItem) -> CGPoint {
        let frame = windowItem.frame
        let safeX = min(frame.minX + 95, frame.midX)
        let safeY = frame.minY + 12
        return CGPoint(x: safeX, y: safeY)
    }

    private func postMouseEvent(type: CGEventType, at point: CGPoint) {
        let button: CGMouseButton = .left
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: button
        ) else {
            return
        }
        event.post(tap: .cghidEventTap)
    }

    private func postControlArrowKey(keyCode: CGKeyCode) {
        guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            return
        }
        keyDown.flags = [.maskControl]
        keyUp.flags = [.maskControl]
        keyDown.post(tap: .cghidEventTap)
        usleep(35_000)
        keyUp.post(tap: .cghidEventTap)
    }
}
