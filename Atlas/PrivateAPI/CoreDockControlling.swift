import Foundation

/// Protocolo que aísla el envío de notificaciones directas al Dock (p. ej. Mission Control).
/// La implementación concreta vive en `PrivateAPI/` para que la app nunca crashee
/// si Apple cambia o retira el símbolo privado en una versión futura de macOS.
protocol CoreDockControlling: Sendable {
    var isAvailable: Bool { get }
    @discardableResult
    func triggerMissionControl() -> Bool
}
