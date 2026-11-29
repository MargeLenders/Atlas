import Foundation

/// Protocolo que aísla la detección de gestos globales del trackpad.
/// La implementación concreta vive en `PrivateAPI/` para que cualquier cambio
/// en frameworks privados de macOS se resuelva en un solo lugar.
protocol TrackpadGestureMonitoring: AnyObject {
    var isMonitoring: Bool { get }
    var isAvailable: Bool { get }

    func startMonitoring(onFourFingerSwipeUp: @escaping @Sendable () -> Void) -> Bool
    func stopMonitoring()
}
