import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import OSLog

/// Implementación aislada que identifica y eleva una ventana exacta por su CGWindowID
/// usando Accessibility (AXUIElement) + el símbolo privado `_AXUIElementGetWindow`.
/// Si el símbolo o el permiso de Accesibilidad no están disponibles, devuelve `false` sin crashear.
final class AccessibilityWindowFocuser: WindowFocusing, @unchecked Sendable {
    private typealias AxUiElementGetWindowFunction = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "PrivateAPI.WindowFocus")
    private let appServicesHandle: UnsafeMutableRawPointer?
    private let axUiElementGetWindowFn: AxUiElementGetWindowFunction?

    init() {
        let frameworkPath = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        let handle = dlopen(frameworkPath, RTLD_LAZY)
        self.appServicesHandle = handle

        guard let handle else {
            logger.error("No se pudo abrir ApplicationServices.framework para enfoque exacto de ventana.")
            self.axUiElementGetWindowFn = nil
            return
        }

        if let pointer = dlsym(handle, "_AXUIElementGetWindow") {
            self.axUiElementGetWindowFn = unsafeBitCast(pointer, to: AxUiElementGetWindowFunction.self)
        } else {
            logger.warning("Símbolo privado _AXUIElementGetWindow no encontrado; se usará enfoque por app.")
            self.axUiElementGetWindowFn = nil
        }
    }

    deinit {
        if let appServicesHandle {
            dlclose(appServicesHandle)
        }
    }

    func raiseWindow(windowId: CGWindowID, processId: pid_t) -> Bool {
        guard AXIsProcessTrusted() else {
            logger.info("Atlas no tiene permiso de Accesibilidad; se usará enfoque por app.")
            return false
        }

        guard let axUiElementGetWindowFn else {
            return false
        }

        let appElement = AXUIElementCreateApplication(processId)
        AXUIElementSetMessagingTimeout(appElement, 0.5)
        var windowsValue: CFTypeRef?
        let copyResult = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue)

        guard copyResult == .success, let axWindows = windowsValue as? [AXUIElement] else {
            return false
        }

        for axWindow in axWindows {
            var matchedWindowId: CGWindowID = 0
            let idResult = axUiElementGetWindowFn(axWindow, &matchedWindowId)
            guard idResult == .success, matchedWindowId == windowId else {
                continue
            }

            var minimizedValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(axWindow, kAXMinimizedAttribute as CFString, &minimizedValue) == .success,
               let isMinimized = minimizedValue as? Bool,
               isMinimized {
                AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }

            AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            let raiseResult = AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
            return raiseResult == .success
        }

        return false
    }
}
