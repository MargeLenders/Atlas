import CoreFoundation
import Darwin
import Foundation
import OSLog

// MARK: - Tipos C de MultitouchSupport.framework

private typealias MTDeviceRef = UnsafeMutableRawPointer

/// Callback C de `MTRegisterContactFrameCallback`.
/// Recibe un puntero crudo al arreglo de `MTTouch` (96 bytes cada uno en macOS 64-bit).
private typealias MTContactCallbackFunction = @convention(c) (
    MTDeviceRef?,
    UnsafeRawPointer?,
    Int32,
    Double,
    Int32
) -> Int32

private typealias MTDeviceCreateListFunction = @convention(c) () -> Unmanaged<CFArray>?
private typealias MTRegisterContactFrameCallbackFunction = @convention(c) (
    MTDeviceRef,
    MTContactCallbackFunction
) -> Void
private typealias MTUnregisterContactFrameCallbackFunction = @convention(c) (
    MTDeviceRef,
    MTContactCallbackFunction
) -> Void
private typealias MTDeviceStartFunction = @convention(c) (MTDeviceRef, Int32) -> Void
private typealias MTDeviceStopFunction = @convention(c) (MTDeviceRef) -> Void

// MARK: - Procesador thread-safe (corre en el hilo HID del trackpad)

/// Vive fuera de MainActor porque `MTRegisterContactFrameCallback` se invoca
/// desde un hilo en segundo plano del sistema de entrada (HID).
nonisolated private final class FourFingerSwipeProcessor: @unchecked Sendable {
    static let shared = FourFingerSwipeProcessor()

    // Offsets binarios de `MTTouch` en macOS 64-bit (Apple Silicon / Intel)
    private let touchStrideBytes = 96
    private let stateByteOffset = 20
    private let normalizedPosXByteOffset = 32
    private let normalizedPosYByteOffset = 36

    // Umbrales calibrados para un swipe natural hacia arriba con 4 dedos
    private let requiredFingerCount = 4
    private let minimumUpwardDeltaY: CGFloat = 0.14
    private let verticalToHorizontalRatio: CGFloat = 1.5
    private let triggerCooldownSeconds: TimeInterval = 0.9

    private let lock = NSLock()
    private var onFourFingerSwipeUp: (@Sendable () -> Void)?
    private var gestureStartCentroid: CGPoint?
    private var hasTriggeredInCurrentGesture = false
    private var lastTriggerTime: TimeInterval = 0

    func setCallback(_ callback: (@Sendable () -> Void)?) {
        lock.lock()
        onFourFingerSwipeUp = callback
        gestureStartCentroid = nil
        hasTriggeredInCurrentGesture = false
        lock.unlock()
    }

    func processFrame(touchesPointer: UnsafeRawPointer?, count: Int) {
        guard let touchesPointer, count > 0 else {
            resetTracking()
            return
        }

        var sumX: CGFloat = 0
        var sumY: CGFloat = 0
        var activeFingerCount = 0

        for index in 0..<count {
            let baseOffset = index * touchStrideBytes
            let state = touchesPointer.load(fromByteOffset: baseOffset + stateByteOffset, as: Int32.self)

            // Estados 4 (makeTouch) y 5 (touching) indican contacto real sobre el trackpad
            if state == 4 || state == 5 {
                let posX = touchesPointer.load(fromByteOffset: baseOffset + normalizedPosXByteOffset, as: Float.self)
                let posY = touchesPointer.load(fromByteOffset: baseOffset + normalizedPosYByteOffset, as: Float.self)
                sumX += CGFloat(posX)
                sumY += CGFloat(posY)
                activeFingerCount += 1
            }
        }

        if activeFingerCount < 3 {
            resetTracking()
            return
        }

        guard activeFingerCount == requiredFingerCount else {
            return
        }

        let currentCentroid = CGPoint(
            x: sumX / CGFloat(activeFingerCount),
            y: sumY / CGFloat(activeFingerCount)
        )

        var callbackToFire: (@Sendable () -> Void)?

        lock.lock()
        if gestureStartCentroid == nil {
            gestureStartCentroid = currentCentroid
            hasTriggeredInCurrentGesture = false
        } else if !hasTriggeredInCurrentGesture, let startCentroid = gestureStartCentroid {
            let deltaX = currentCentroid.x - startCentroid.x
            let deltaY = currentCentroid.y - startCentroid.y
            let now = ProcessInfo.processInfo.systemUptime

            let isUpwardEnough = deltaY >= minimumUpwardDeltaY
            let isPredominantlyVertical = abs(deltaY) > abs(deltaX) * verticalToHorizontalRatio
            let isPastCooldown = (now - lastTriggerTime) >= triggerCooldownSeconds

            if isUpwardEnough && isPredominantlyVertical && isPastCooldown {
                hasTriggeredInCurrentGesture = true
                lastTriggerTime = now
                callbackToFire = onFourFingerSwipeUp
            }
        }
        lock.unlock()

        callbackToFire?()
    }

    private func resetTracking() {
        lock.lock()
        gestureStartCentroid = nil
        hasTriggeredInCurrentGesture = false
        lock.unlock()
    }
}

private let multitouchContactCallback: MTContactCallbackFunction = { _, touchesPointer, count, _, _ in
    FourFingerSwipeProcessor.shared.processFrame(
        touchesPointer: touchesPointer,
        count: Int(count)
    )
    return 0
}

// MARK: - Monitor de swipe de 4 dedos hacia arriba

/// Detecta gestos globales de 4 dedos hacia arriba en el trackpad usando
/// `MultitouchSupport.framework` cargado dinámicamente.
/// Si el framework o algún símbolo no existe, falla de forma segura sin crashear.
final class MultitouchFourFingerSwipeMonitor: TrackpadGestureMonitoring {
    private let logger = Logger(subsystem: "com.miguel.Atlas", category: "TrackpadMonitor")
    private let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var activeDevices: [MTDeviceRef] = []

    private var deviceCreateList: MTDeviceCreateListFunction?
    private var registerCallback: MTRegisterContactFrameCallbackFunction?
    private var unregisterCallback: MTUnregisterContactFrameCallbackFunction?
    private var deviceStart: MTDeviceStartFunction?
    private var deviceStop: MTDeviceStopFunction?

    private(set) var isMonitoring = false
    private(set) var isAvailable = false

    init() {
        loadMultitouchFramework()
    }

    deinit {
        if let handle = frameworkHandle {
            dlclose(handle)
        }
    }

    func startMonitoring(onFourFingerSwipeUp: @escaping @Sendable () -> Void) -> Bool {
        guard isAvailable,
              let deviceCreateList,
              let registerCallback,
              let deviceStart else {
            logger.error("MultitouchSupport.framework no está disponible en este sistema.")
            return false
        }

        stopMonitoring()

        guard let cfArray = deviceCreateList()?.takeRetainedValue() else {
            logger.warning("No se encontraron trackpads multitouch activos.")
            return false
        }

        let deviceCount = CFArrayGetCount(cfArray)
        guard deviceCount > 0 else {
            logger.warning("Lista de dispositivos multitouch vacía.")
            return false
        }

        FourFingerSwipeProcessor.shared.setCallback(onFourFingerSwipeUp)

        var startedDevices: [MTDeviceRef] = []
        for index in 0..<deviceCount {
            guard let rawPointer = CFArrayGetValueAtIndex(cfArray, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: rawPointer)
            registerCallback(device, multitouchContactCallback)
            deviceStart(device, 0)
            startedDevices.append(device)
        }

        activeDevices = startedDevices
        isMonitoring = !startedDevices.isEmpty
        logger.info("Monitor de 4 dedos iniciado en \(startedDevices.count) trackpad(s).")
        return isMonitoring
    }

    func stopMonitoring() {
        FourFingerSwipeProcessor.shared.setCallback(nil)

        guard !activeDevices.isEmpty else {
            isMonitoring = false
            return
        }

        for device in activeDevices {
            unregisterCallback?(device, multitouchContactCallback)
            deviceStop?(device)
        }

        activeDevices.removeAll()
        isMonitoring = false
        logger.info("Monitor de 4 dedos detenido.")
    }

    private func loadMultitouchFramework() {
        guard let handle = dlopen(frameworkPath, RTLD_NOW) else {
            logger.error("No se pudo abrir MultitouchSupport.framework.")
            isAvailable = false
            return
        }

        guard let createListSym = dlsym(handle, "MTDeviceCreateList"),
              let registerSym = dlsym(handle, "MTRegisterContactFrameCallback"),
              let unregisterSym = dlsym(handle, "MTUnregisterContactFrameCallback"),
              let startSym = dlsym(handle, "MTDeviceStart"),
              let stopSym = dlsym(handle, "MTDeviceStop") else {
            logger.error("Faltan símbolos esperados en MultitouchSupport.framework.")
            dlclose(handle)
            isAvailable = false
            return
        }

        frameworkHandle = handle
        deviceCreateList = unsafeBitCast(createListSym, to: MTDeviceCreateListFunction.self)
        registerCallback = unsafeBitCast(registerSym, to: MTRegisterContactFrameCallbackFunction.self)
        unregisterCallback = unsafeBitCast(unregisterSym, to: MTUnregisterContactFrameCallbackFunction.self)
        deviceStart = unsafeBitCast(startSym, to: MTDeviceStartFunction.self)
        deviceStop = unsafeBitCast(stopSym, to: MTDeviceStopFunction.self)
        isAvailable = true
    }
}
