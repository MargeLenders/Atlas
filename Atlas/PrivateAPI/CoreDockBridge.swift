import CoreFoundation
import Darwin
import Foundation
import OSLog

/// Puente dinámico a `CoreDockSendNotification` dentro de `ApplicationServices.framework`.
/// Se carga en tiempo de ejecución con `dlopen`/`dlsym`; si falla, `isAvailable` es `false`
/// y Atlas usa el respaldo oficial (`Mission Control.app`).
nonisolated final class CoreDockBridge: CoreDockControlling, @unchecked Sendable {
    private typealias CoreDockSendNotificationFn = @convention(c) (CFString) -> Int32

    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "CoreDockBridge")
    private let frameworkHandle: UnsafeMutableRawPointer?
    private let sendNotificationFn: CoreDockSendNotificationFn?

    var isAvailable: Bool {
        sendNotificationFn != nil
    }

    init() {
        let frameworkPath = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(frameworkPath, RTLD_LAZY) else {
            logger.warning("No se pudo abrir ApplicationServices para CoreDock.")
            self.frameworkHandle = nil
            self.sendNotificationFn = nil
            return
        }

        guard let symbol = dlsym(handle, "CoreDockSendNotification") else {
            logger.warning("No se encontró el símbolo CoreDockSendNotification.")
            dlclose(handle)
            self.frameworkHandle = nil
            self.sendNotificationFn = nil
            return
        }

        self.frameworkHandle = handle
        self.sendNotificationFn = unsafeBitCast(symbol, to: CoreDockSendNotificationFn.self)
    }

    deinit {
        if let frameworkHandle {
            dlclose(frameworkHandle)
        }
    }

    @discardableResult
    func triggerMissionControl() -> Bool {
        guard let sendNotificationFn else {
            return false
        }
        let status = sendNotificationFn("com.apple.expose.awake" as CFString)
        if status != 0 {
            logger.warning("CoreDockSendNotification devolvió código \(status); se usará el respaldo oficial.")
            return false
        }
        return true
    }
}
