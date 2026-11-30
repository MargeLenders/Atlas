import AppKit
import ApplicationServices
import CoreGraphics
import OSLog

final class WindowSpaceMoverService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "WindowSpaceMover")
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
        guard stepDelta != 0 else { return true }

        guard ensureAccessibilityPermission() else {
            logger.warning("Falta permiso de Control de dispositivos / Accesibilidad para mover ventanas.")
            return false
        }

        let eventSource = CGEventSource(stateID: .hidSystemState)
        let originalCursorLocation = CGEvent(source: nil)?.location

        // 1. Enfocar la ventana (y cambiar a su Space origen si hacía falta)
        windowFocusService.focus(windowItem: windowItem)
        let focusDelayMs: UInt64 = sourceSpace.isCurrent ? 180 : 480
        try? await Task.sleep(for: .milliseconds(focusDelayMs))

        // 2. Calcular punto seguro en la barra de título (justo a la derecha de los semáforos)
        let grabPoint = titleBarGrabPoint(for: windowItem)
        let midDragPoint = CGPoint(x: grabPoint.x + 6, y: grabPoint.y + 2)
        let activeDragPoint = CGPoint(x: grabPoint.x + 14, y: grabPoint.y + 4)

        // 3. Sujetar la barra de título y superar el umbral de arrastre del WindowServer
        CGWarpMouseCursorPosition(grabPoint)
        postMouseEvent(type: .mouseMoved, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(35))

        postMouseEvent(type: .leftMouseDown, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(70))

        CGWarpMouseCursorPosition(midDragPoint)
        postMouseEvent(type: .leftMouseDragged, at: midDragPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(35))

        CGWarpMouseCursorPosition(activeDragPoint)
        postMouseEvent(type: .leftMouseDragged, at: activeDragPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(75))

        // 4. Salto directo al Escritorio N si está habilitado en macOS; si no, pasos con Control + Flechas
        let targetDesktopNumber = targetIndex + 1
        if let directShortcut = directDesktopShortcut(forDesktopNumber: targetDesktopNumber) {
            postHotkey(
                keyCode: directShortcut.keyCode,
                flags: directShortcut.flags,
                source: eventSource
            )
            try? await Task.sleep(for: .milliseconds(450))
        } else {
            let arrowKeyCode: CGKeyCode = stepDelta > 0 ? 124 : 123
            let stepsCount = abs(stepDelta)
            let arrowFlags: CGEventFlags = [.maskControl, .maskNumericPad, .maskSecondaryFn]

            for _ in 0..<stepsCount {
                postHotkey(keyCode: arrowKeyCode, flags: arrowFlags, source: eventSource)
                try? await Task.sleep(for: .milliseconds(380))
            }
        }

        // 5. Devolver la ventana a su posición exacta, soltar ratón y restaurar el cursor
        CGWarpMouseCursorPosition(grabPoint)
        postMouseEvent(type: .leftMouseDragged, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(35))

        postMouseEvent(type: .leftMouseUp, at: grabPoint, source: eventSource)
        try? await Task.sleep(for: .milliseconds(120))

        if let originalCursorLocation {
            CGWarpMouseCursorPosition(originalCursorLocation)
            postMouseEvent(type: .mouseMoved, at: originalCursorLocation, source: eventSource)
        }

        logger.info("Ventana movida: \(windowItem.appName, privacy: .public) -> \(targetSpace.name, privacy: .public)")
        return true
    }

    private func directDesktopShortcut(forDesktopNumber desktopNumber: Int) -> (keyCode: CGKeyCode, flags: CGEventFlags)? {
        guard (1...9).contains(desktopNumber) else { return nil }
        let symbolicKey = String(117 + desktopNumber) // 118 = Desktop 1 ... 126 = Desktop 9

        guard let hotkeysRoot = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys"),
              let entry = hotkeysRoot[symbolicKey] as? [String: Any],
              let isEnabled = entry["enabled"] as? Bool,
              isEnabled,
              let valueDict = entry["value"] as? [String: Any],
              let parameters = valueDict["parameters"] as? [Int],
              parameters.count >= 3 else {
            return nil
        }

        let keyCode = CGKeyCode(parameters[1])
        let flags = CGEventFlags(rawValue: UInt64(parameters[2]))
        return (keyCode, flags)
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

    private func postHotkey(keyCode: CGKeyCode, flags: CGEventFlags, source: CGEventSource?) {
        let usesControl = flags.contains(.maskControl)
        let controlKeyCode: CGKeyCode = 59

        if usesControl {
            let controlDown = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: true)
            controlDown?.flags = [.maskControl]
            controlDown?.post(tap: .cghidEventTap)
            usleep(20_000)
        }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = flags

        keyDown?.post(tap: .cghidEventTap)
        usleep(35_000)
        keyUp?.post(tap: .cghidEventTap)

        if usesControl {
            usleep(20_000)
            let controlUp = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: false)
            controlUp?.flags = []
            controlUp?.post(tap: .cghidEventTap)
        }
    }
}
