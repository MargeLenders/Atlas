import AppKit
import OSLog

final class WindowFocusService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "WindowFocus")
    private let windowFocuser: any WindowFocusing

    init(windowFocuser: any WindowFocusing = AccessibilityWindowFocuser()) {
        self.windowFocuser = windowFocuser
    }

    func focus(windowItem: WindowItem) {
        guard let runningApp = NSRunningApplication(processIdentifier: windowItem.processId) else {
            logger.warning("No se encontró la app para el proceso \(windowItem.processId, privacy: .public).")
            return
        }

        if runningApp.isHidden {
            runningApp.unhide()
        }

        let raisedBeforeActivate = windowFocuser.raiseWindow(
            windowId: windowItem.id,
            processId: windowItem.processId
        )

        runningApp.activate()

        if raisedBeforeActivate {
            _ = windowFocuser.raiseWindow(
                windowId: windowItem.id,
                processId: windowItem.processId
            )
        }
    }
}
