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

        let eventSource = CGEventSource(stateID: .hidSystemState)
        let originalCursorLocation = CGEvent(source: nil)?.location

        // 1. Enfocar la ventana (y cambiar a su Space origen si hacía falta)
        print("[Atlas][Mover] Paso 1: enfocando \(windowItem.appName)...")
        windowFocusService.focus(windowItem: windowItem)
        let focusDelayMs: UInt64 = sourceSpace.isCurrent ? 220 : 600
        try? await Task.sleep(for: .milliseconds(focusDelayMs))

        // 2. Calcular punto seguro en la barra de título (justo a la derecha de los semáforos)
        let grabPoint = titleBarGrabPoint(for: windowItem)
        let midDragPoint = CGPoint(x: grabPoint.x + 6, y: grabPoint.y + 2)
        let activeDragPoint = CGPoint(x: grabPoint.x + 14, y: grabPoint.y + 4)
        print("[Atlas][Mover] Paso 2: agarrando barra de título en (\(Int(grabPoint.x)), \(Int(grabPoint.y))) (frame: \(windowItem.frame))")

        // 3. Sujetar la barra de título y superar el umbral de arrastre del WindowServer
        CGWarpMouseCursorPosition(grabPoint)
        postMouseEvent(type: .mouseMoved, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(45))

        postMouseEvent(type: .leftMouseDown, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(80))

        CGWarpMouseCursorPosition(midDragPoint)
        postMouseEvent(type: .leftMouseDragged, at: midDragPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(45))

        CGWarpMouseCursorPosition(activeDragPoint)
        postMouseEvent(type: .leftMouseDragged, at: activeDragPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(90))

        // 4. Cambiar de Space con Control + Flecha Izquierda/Derecha (123 / 124)
        let arrowKeyCode: CGKeyCode = stepDelta > 0 ? 124 : 123
        let stepsCount = abs(stepDelta)

        for step in 1...stepsCount {
            print("[Atlas][Mover] Paso 3.\(step)/\(stepsCount): enviando Control + \(stepDelta > 0 ? "→" : "←") (keyCode \(arrowKeyCode))")
            postControlArrowKey(keyCode: arrowKeyCode, source: eventSource)
            try? await Task.sleep(for: .milliseconds(550))
        }

        // 5. Devolver la ventana a su posición exacta, soltar ratón y restaurar el cursor
        print("[Atlas][Mover] Paso 4: soltando ratón y restaurando cursor.")
        CGWarpMouseCursorPosition(grabPoint)
        postMouseEvent(type: .leftMouseDragged, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(40))

        postMouseEvent(type: .leftMouseUp, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(150))

        if let originalCursorLocation {
            CGWarpMouseCursorPosition(originalCursorLocation)
            postMouseEvent(type: .mouseMoved, at: originalCursorLocation, source: eventSource)
        }

        logger.info("Secuencia de arrastre completada: \(windowItem.appName, privacy: .public) -> \(targetSpace.name, privacy: .public)")
        return true
    }

    private func titleBarGrabPoint(for windowItem: WindowItem) -> CGPoint {
        let frame = windowItem.frame
        let safeX = min(frame.minX + 82, frame.midX)
        let safeY = frame.minY + 10
        return CGPoint(x: safeX, y: safeY)
    }

    private func postMouseEvent(type: CGEventType, at point: CGPoint, source: CGEventSource?) {
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            return
        }
        event.post(tap: .cghidEventTap)
    }

    private func postControlArrowKey(keyCode: CGKeyCode, source: CGEventSource?) {
        let controlKeyCode: CGKeyCode = 59
        let arrowFlags: CGEventFlags = [.maskControl, .maskNumericPad, .maskSecondaryFn]

        let controlDown = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: true)
        controlDown?.flags = [.maskControl]

        let arrowDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        arrowDown?.flags = arrowFlags

        let arrowUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        arrowUp?.flags = arrowFlags

        let controlUp = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: false)
        controlUp?.flags = []

        controlDown?.post(tap: .cghidEventTap)
        usleep(25_000)
        arrowDown?.post(tap: .cghidEventTap)
        usleep(40_000)
        arrowUp?.post(tap: .cghidEventTap)
        usleep(25_000)
        controlUp?.post(tap: .cghidEventTap)
    }
}
