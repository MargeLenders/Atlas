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

// MARK: - Procesador multitouch thread-safe (corre en el hilo HID del trackpad)

/// Vive fuera de MainActor porque `MTRegisterContactFrameCallback` se invoca
/// desde un hilo en segundo plano del sistema de entrada (HID).
nonisolated private final class MultitouchGestureProcessor: @unchecked Sendable {
    static let shared = MultitouchGestureProcessor()

    private struct RestingState {
        var fingerCount: Int
        var sinceTime: TimeInterval
        var centroid: CGPoint
        var positions: [CGPoint]
    }

    private struct PendingTipTap {
        var baseFingerCount: Int
        var isLeft: Bool
        var tipDownTime: TimeInterval
    }

    private struct LastTapRecord {
        var fingerCount: Int
        var timestamp: TimeInterval
    }

    // Offsets binarios de `MTTouch` en macOS 64-bit (Apple Silicon / Intel)
    private let touchStrideBytes = 96
    private let stateByteOffset = 20
    private let normalizedPosXByteOffset = 32
    private let normalizedPosYByteOffset = 36

    // Umbrales calibrados para swipes, pinch, taps, doble tap, TipTap y esquinas
    private let minimumSwipeDelta: CGFloat = 0.135
    private let directionalRatio: CGFloat = 1.5
    private let swipeCooldownSeconds: TimeInterval = 0.55

    private let minimumPinchRadiusDelta: CGFloat = 0.065
    private let pinchCooldownSeconds: TimeInterval = 0.65

    private let maxTapDurationSeconds: TimeInterval = 0.30
    private let maxTapCentroidDrift: CGFloat = 0.045
    private let tapCooldownSeconds: TimeInterval = 0.30
    private let doubleTapMaxIntervalSeconds: TimeInterval = 0.34
    private let singleTapDelayWhenDoubleEnabledSeconds: TimeInterval = 0.28

    private let cornerZoneMargin: CGFloat = 0.22
    private let maxCornerTapDurationSeconds: TimeInterval = 0.25
    private let maxCornerTapDrift: CGFloat = 0.035

    private let minRestingSecondsForTipTap: TimeInterval = 0.075
    private let maxRestingDriftForTipTap: CGFloat = 0.035
    private let maxTipTapDurationSeconds: TimeInterval = 0.30
    private let tipTapCooldownSeconds: TimeInterval = 0.22

    private let lock = NSLock()
    private var onGesture: (@Sendable (TrackpadGestureKind) -> Void)?
    private var enabledGestures: Set<TrackpadGestureKind> = []

    // Estado de la sesión actual (mientras haya al menos 1 dedo tocando)
    private var sessionStartTime: TimeInterval = 0
    private var peakFingerCount = 0
    private var tapReferenceCentroid: CGPoint?
    private var maxTapDrift: CGFloat = 0
    private var hasTriggeredInCurrentSession = false

    private var activeSingleFingerCorner: TrackpadCorner?

    private var swipeFingerCount = 0
    private var swipeStartCentroid: CGPoint?
    private var fiveFingerStartRadius: CGFloat?

    private var restingState: RestingState?
    private var pendingTipTap: PendingTipTap?

    private var lastTapRecord: LastTapRecord?
    private var pendingSingleTapWorkItem: DispatchWorkItem?
    private let tapDelayQueue = DispatchQueue(label: "com.jadeOsprey.Atlas.multitouch.tapDelay")

    private var lastTriggerTime: TimeInterval = 0

    func setCallback(_ callback: (@Sendable (TrackpadGestureKind) -> Void)?) {
        lock.lock()
        onGesture = callback
        pendingSingleTapWorkItem?.cancel()
        pendingSingleTapWorkItem = nil
        lastTapRecord = nil
        resetSessionLocked()
        lock.unlock()
    }

    func setEnabledGestures(_ gestures: Set<TrackpadGestureKind>) {
        lock.lock()
        enabledGestures = gestures
        lock.unlock()
    }

    func currentSingleFingerCorner() -> TrackpadCorner? {
        lock.lock()
        let corner = activeSingleFingerCorner
        lock.unlock()
        return corner
    }

    func markPhysicalClickHandled() {
        lock.lock()
        hasTriggeredInCurrentSession = true
        lastTriggerTime = ProcessInfo.processInfo.systemUptime
        lock.unlock()
    }

    func processFrame(touchesPointer: UnsafeRawPointer?, count: Int) {
        var activeContacts: [CGPoint] = []
        if let touchesPointer, count > 0 {
            activeContacts.reserveCapacity(count)
            for index in 0..<count {
                let baseOffset = index * touchStrideBytes
                let state = touchesPointer.load(fromByteOffset: baseOffset + stateByteOffset, as: Int32.self)
                // Estados 4 (makeTouch) y 5 (touching) indican contacto real sobre el trackpad
                if state == 4 || state == 5 {
                    let posX = touchesPointer.load(fromByteOffset: baseOffset + normalizedPosXByteOffset, as: Float.self)
                    let posY = touchesPointer.load(fromByteOffset: baseOffset + normalizedPosYByteOffset, as: Float.self)
                    activeContacts.append(CGPoint(x: CGFloat(posX), y: CGFloat(posY)))
                }
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        var gestureToFire: TrackpadGestureKind?
        var callbackToInvoke: (@Sendable (TrackpadGestureKind) -> Void)?

        lock.lock()
        let activeCount = activeContacts.count

        if activeCount == 0 {
            // Al levantar todos los dedos, evaluamos Tap simple, Doble Tap o Tap en esquina
            gestureToFire = evaluateTapOnReleaseLocked(now: now)
            if gestureToFire != nil {
                callbackToInvoke = onGesture
            }
            resetSessionLocked()
            lock.unlock()

            if let gestureToFire {
                callbackToInvoke?(gestureToFire)
            }
            return
        }

        let centroid = computeCentroid(of: activeContacts)

        // Actualizar esquina activa cuando hay exactamente 1 dedo (para Click/Tap en esquinas)
        if activeCount == 1 {
            activeSingleFingerCorner = cornerForPoint(activeContacts[0])
        } else {
            activeSingleFingerCorner = nil
        }

        if sessionStartTime == 0 {
            sessionStartTime = now
            tapReferenceCentroid = centroid
            maxTapDrift = 0
        }

        if activeCount > peakFingerCount {
            peakFingerCount = activeCount
            tapReferenceCentroid = centroid
            maxTapDrift = 0
        } else if activeCount == peakFingerCount, let ref = tapReferenceCentroid {
            let drift = hypot(centroid.x - ref.x, centroid.y - ref.y)
            if drift > maxTapDrift {
                maxTapDrift = drift
            }
        }

        // 1. Evaluar TipTap (1 o 2 dedos apoyados + toque breve con un dedo extra a izquierda/derecha)
        if let tipTapGesture = evaluateTipTapLocked(
            activeContacts: activeContacts,
            centroid: centroid,
            now: now
        ) {
            gestureToFire = tipTapGesture
            hasTriggeredInCurrentSession = true
            lastTriggerTime = now
            callbackToInvoke = onGesture
        }

        // 2. Evaluar Pinch de 5 dedos (cerrar / abrir)
        if gestureToFire == nil, !hasTriggeredInCurrentSession, activeCount == 5 {
            let avgRadius = computeAverageRadius(of: activeContacts, around: centroid)
            if fiveFingerStartRadius == nil {
                fiveFingerStartRadius = avgRadius
            } else if let startRadius = fiveFingerStartRadius, (now - lastTriggerTime) >= pinchCooldownSeconds {
                let radiusDelta = avgRadius - startRadius
                if radiusDelta <= -minimumPinchRadiusDelta {
                    gestureToFire = .fiveFingerPinchIn
                    hasTriggeredInCurrentSession = true
                    lastTriggerTime = now
                    callbackToInvoke = onGesture
                } else if radiusDelta >= minimumPinchRadiusDelta {
                    gestureToFire = .fiveFingerPinchOut
                    hasTriggeredInCurrentSession = true
                    lastTriggerTime = now
                    callbackToInvoke = onGesture
                }
            }
        } else if activeCount != 5 {
            fiveFingerStartRadius = nil
        }

        // 3. Evaluar Swipes de 3, 4 o 5 dedos
        if gestureToFire == nil, !hasTriggeredInCurrentSession, (activeCount == 3 || activeCount == 4 || activeCount == 5) {
            if swipeFingerCount != activeCount {
                swipeFingerCount = activeCount
                swipeStartCentroid = centroid
            } else if let start = swipeStartCentroid, (now - lastTriggerTime) >= swipeCooldownSeconds {
                let deltaX = centroid.x - start.x
                let deltaY = centroid.y - start.y

                if let swipeGesture = detectSwipeDirection(
                    fingerCount: activeCount,
                    deltaX: deltaX,
                    deltaY: deltaY
                ) {
                    gestureToFire = swipeGesture
                    hasTriggeredInCurrentSession = true
                    lastTriggerTime = now
                    pendingTipTap = nil
                    callbackToInvoke = onGesture
                }
            }
        } else if activeCount < 3 {
            swipeFingerCount = 0
            swipeStartCentroid = nil
        }

        lock.unlock()

        if let gestureToFire {
            callbackToInvoke?(gestureToFire)
        }
    }

    private func evaluateTapOnReleaseLocked(now: TimeInterval) -> TrackpadGestureKind? {
        guard !hasTriggeredInCurrentSession, sessionStartTime > 0 else {
            return nil
        }

        let duration = now - sessionStartTime

        // Caso A: Tap en esquina con 1 dedo
        if peakFingerCount == 1,
           duration <= maxCornerTapDurationSeconds,
           maxTapDrift <= maxCornerTapDrift,
           (now - lastTriggerTime) >= tapCooldownSeconds,
           let tapPoint = tapReferenceCentroid,
           let corner = cornerForPoint(tapPoint) {
            let cornerTapGesture = corner.tapGesture
            if enabledGestures.contains(cornerTapGesture) {
                lastTriggerTime = now
                return cornerTapGesture
            }
            return nil
        }

        // Caso B: Tap simple o Doble Tap de 2, 3, 4 o 5 dedos
        guard (2...5).contains(peakFingerCount),
              duration <= maxTapDurationSeconds,
              maxTapDrift <= maxTapCentroidDrift else {
            return nil
        }

        let singleGesture = singleTapGesture(for: peakFingerCount)
        let doubleGesture = doubleTapGesture(for: peakFingerCount)

        let hasSingleEnabled = singleGesture.map { enabledGestures.contains($0) } ?? false
        let hasDoubleEnabled = doubleGesture.map { enabledGestures.contains($0) } ?? false

        guard hasSingleEnabled || hasDoubleEnabled else {
            return nil
        }

        // ¿Es el segundo toque de un Doble Tap?
        if hasDoubleEnabled,
           let doubleGesture,
           let previous = lastTapRecord,
           previous.fingerCount == peakFingerCount,
           (now - previous.timestamp) <= doubleTapMaxIntervalSeconds {
            pendingSingleTapWorkItem?.cancel()
            pendingSingleTapWorkItem = nil
            lastTapRecord = nil
            lastTriggerTime = now
            return doubleGesture
        }

        // Primer toque detectado
        if hasDoubleEnabled {
            lastTapRecord = LastTapRecord(fingerCount: peakFingerCount, timestamp: now)
            if hasSingleEnabled, let singleGesture {
                scheduleDelayedSingleTapLocked(singleGesture)
            }
            return nil
        }

        // Solo Tap simple habilitado (sin Doble Tap para ese número de dedos) -> disparo inmediato sin latencia
        if hasSingleEnabled, let singleGesture, (now - lastTriggerTime) >= tapCooldownSeconds {
            lastTriggerTime = now
            return singleGesture
        }

        return nil
    }

    private func scheduleDelayedSingleTapLocked(_ gesture: TrackpadGestureKind) {
        pendingSingleTapWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var callback: (@Sendable (TrackpadGestureKind) -> Void)?
            self.lock.lock()
            self.pendingSingleTapWorkItem = nil
            self.lastTapRecord = nil
            self.lastTriggerTime = ProcessInfo.processInfo.systemUptime
            callback = self.onGesture
            self.lock.unlock()
            callback?(gesture)
        }
        pendingSingleTapWorkItem = workItem
        tapDelayQueue.asyncAfter(deadline: .now() + singleTapDelayWhenDoubleEnabledSeconds, execute: workItem)
    }

    private func singleTapGesture(for fingerCount: Int) -> TrackpadGestureKind? {
        switch fingerCount {
        case 3: return .threeFingerTap
        case 4: return .fourFingerTap
        case 5: return .fiveFingerTap
        default: return nil
        }
    }

    private func doubleTapGesture(for fingerCount: Int) -> TrackpadGestureKind? {
        switch fingerCount {
        case 2: return .twoFingerDoubleTap
        case 3: return .threeFingerDoubleTap
        case 4: return .fourFingerDoubleTap
        case 5: return .fiveFingerDoubleTap
        default: return nil
        }
    }

    private func cornerForPoint(_ point: CGPoint) -> TrackpadCorner? {
        let isLeft = point.x <= cornerZoneMargin
        let isRight = point.x >= (1.0 - cornerZoneMargin)
        let isBottom = point.y <= cornerZoneMargin
        let isTop = point.y >= (1.0 - cornerZoneMargin)

        if isTop && isLeft { return .topLeft }
        if isTop && isRight { return .topRight }
        if isBottom && isLeft { return .bottomLeft }
        if isBottom && isRight { return .bottomRight }
        return nil
    }

    private func evaluateTipTapLocked(
        activeContacts: [CGPoint],
        centroid: CGPoint,
        now: TimeInterval
    ) -> TrackpadGestureKind? {
        let count = activeContacts.count

        if let pending = pendingTipTap, (now - pending.tipDownTime) > maxTipTapDurationSeconds {
            pendingTipTap = nil
        }

        // Fase 3: El dedo que tocó se levantó y quedaron los dedos apoyados
        if let pending = pendingTipTap, count == pending.baseFingerCount {
            pendingTipTap = nil
            if (now - pending.tipDownTime) <= maxTipTapDurationSeconds,
               (now - lastTriggerTime) >= tipTapCooldownSeconds {
                restingState = RestingState(
                    fingerCount: count,
                    sinceTime: now - minRestingSecondsForTipTap,
                    centroid: centroid,
                    positions: activeContacts
                )
                if pending.baseFingerCount == 1 {
                    return pending.isLeft ? .tipTapOneFingerLeft : .tipTapOneFingerRight
                } else {
                    return pending.isLeft ? .tipTapTwoFingersLeft : .tipTapTwoFingersRight
                }
            }
            return nil
        }

        // Fase 2: Estando 1 o 2 dedos apoyados firmemente, apoya un dedo extra
        if pendingTipTap == nil,
           let resting = restingState,
           count == resting.fingerCount + 1,
           (now - resting.sinceTime) >= minRestingSecondsForTipTap {
            if let tappingFinger = findNewestContact(in: activeContacts, comparedTo: resting.positions) {
                let isLeft = tappingFinger.x < resting.centroid.x
                pendingTipTap = PendingTipTap(
                    baseFingerCount: resting.fingerCount,
                    isLeft: isLeft,
                    tipDownTime: now
                )
            }
            return nil
        }

        if let resting = restingState, count > resting.fingerCount + 1 {
            pendingTipTap = nil
            return nil
        }

        // Fase 1: Registrar/actualizar 1 o 2 dedos en reposo sobre el trackpad
        if count == 1 || count == 2 {
            if let existing = restingState, existing.fingerCount == count {
                let drift = hypot(centroid.x - existing.centroid.x, centroid.y - existing.centroid.y)
                if drift > maxRestingDriftForTipTap {
                    restingState = RestingState(
                        fingerCount: count,
                        sinceTime: now,
                        centroid: centroid,
                        positions: activeContacts
                    )
                }
            } else {
                restingState = RestingState(
                    fingerCount: count,
                    sinceTime: now,
                    centroid: centroid,
                    positions: activeContacts
                )
            }
        }

        return nil
    }

    private func detectSwipeDirection(
        fingerCount: Int,
        deltaX: CGFloat,
        deltaY: CGFloat
    ) -> TrackpadGestureKind? {
        let absX = abs(deltaX)
        let absY = abs(deltaY)

        if fingerCount == 5 {
            if absX >= minimumSwipeDelta && absX > absY * directionalRatio {
                return deltaX > 0 ? .fiveFingerSwipeRight : .fiveFingerSwipeLeft
            }
            return nil
        }

        if absY >= minimumSwipeDelta && absY > absX * directionalRatio {
            if deltaY > 0 {
                return fingerCount == 4 ? .fourFingerSwipeUp : .threeFingerSwipeUp
            } else {
                return fingerCount == 4 ? .fourFingerSwipeDown : .threeFingerSwipeDown
            }
        }

        if absX >= minimumSwipeDelta && absX > absY * directionalRatio {
            if deltaX > 0 {
                return fingerCount == 4 ? .fourFingerSwipeRight : .threeFingerSwipeRight
            } else {
                return fingerCount == 4 ? .fourFingerSwipeLeft : .threeFingerSwipeLeft
            }
        }

        return nil
    }

    private func findNewestContact(in current: [CGPoint], comparedTo resting: [CGPoint]) -> CGPoint? {
        guard !resting.isEmpty else { return nil }
        return current.max { lhs, rhs in
            minDistance(from: lhs, to: resting) < minDistance(from: rhs, to: resting)
        }
    }

    private func minDistance(from point: CGPoint, to targets: [CGPoint]) -> CGFloat {
        targets.map { hypot(point.x - $0.x, point.y - $0.y) }.min() ?? 0
    }

    private func computeCentroid(of points: [CGPoint]) -> CGPoint {
        var sumX: CGFloat = 0
        var sumY: CGFloat = 0
        for point in points {
            sumX += point.x
            sumY += point.y
        }
        let divisor = CGFloat(max(points.count, 1))
        return CGPoint(x: sumX / divisor, y: sumY / divisor)
    }

    private func computeAverageRadius(of points: [CGPoint], around centroid: CGPoint) -> CGFloat {
        guard !points.isEmpty else { return 0 }
        var total: CGFloat = 0
        for point in points {
            total += hypot(point.x - centroid.x, point.y - centroid.y)
        }
        return total / CGFloat(points.count)
    }

    private func resetSessionLocked() {
        sessionStartTime = 0
        peakFingerCount = 0
        tapReferenceCentroid = nil
        maxTapDrift = 0
        hasTriggeredInCurrentSession = false
        activeSingleFingerCorner = nil
        swipeFingerCount = 0
        swipeStartCentroid = nil
        fiveFingerStartRadius = nil
        restingState = nil
        pendingTipTap = nil
    }
}

private let multitouchContactCallback: MTContactCallbackFunction = { _, touchesPointer, count, _, _ in
    MultitouchGestureProcessor.shared.processFrame(
        touchesPointer: touchesPointer,
        count: Int(count)
    )
    return 0
}

// MARK: - Monitor multitouch global del trackpad

/// Detecta gestos globales en el trackpad (swipes 3/4/5 dedos, pinch 5 dedos, taps, doble tap,
/// TipTap y esquinas) usando `MultitouchSupport.framework` cargado dinámicamente.
/// Si el framework o algún símbolo no existe, falla de forma segura sin crashear.
final class MultitouchFourFingerSwipeMonitor: TrackpadGestureMonitoring {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "TrackpadMonitor")
    private let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var retainedDeviceList: CFArray?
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
        MultitouchGestureProcessor.shared.setCallback(nil)
        for device in activeDevices {
            unregisterCallback?(device, multitouchContactCallback)
            deviceStop?(device)
        }
        activeDevices.removeAll()
        retainedDeviceList = nil
        if let handle = frameworkHandle {
            dlclose(handle)
        }
    }

    func updateEnabledGestures(_ gestures: Set<TrackpadGestureKind>) {
        MultitouchGestureProcessor.shared.setEnabledGestures(gestures)
    }

    func currentSingleFingerCorner() -> TrackpadCorner? {
        MultitouchGestureProcessor.shared.currentSingleFingerCorner()
    }

    func markPhysicalClickHandled() {
        MultitouchGestureProcessor.shared.markPhysicalClickHandled()
    }

    func startMonitoring(onGesture: @escaping @Sendable (TrackpadGestureKind) -> Void) -> Bool {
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

        MultitouchGestureProcessor.shared.setCallback(onGesture)

        var startedDevices: [MTDeviceRef] = []
        for index in 0..<deviceCount {
            guard let rawPointer = CFArrayGetValueAtIndex(cfArray, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: rawPointer)
            registerCallback(device, multitouchContactCallback)
            deviceStart(device, 0)
            startedDevices.append(device)
        }

        retainedDeviceList = startedDevices.isEmpty ? nil : cfArray
        activeDevices = startedDevices
        isMonitoring = !startedDevices.isEmpty
        logger.info("Monitor multitouch iniciado en \(startedDevices.count) trackpad(s).")
        return isMonitoring
    }

    func stopMonitoring() {
        MultitouchGestureProcessor.shared.setCallback(nil)

        guard !activeDevices.isEmpty else {
            retainedDeviceList = nil
            isMonitoring = false
            return
        }

        for device in activeDevices {
            unregisterCallback?(device, multitouchContactCallback)
            deviceStop?(device)
        }

        activeDevices.removeAll()
        retainedDeviceList = nil
        isMonitoring = false
        logger.info("Monitor multitouch detenido.")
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
