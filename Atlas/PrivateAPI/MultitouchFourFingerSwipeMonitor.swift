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
    private let doubleTapMaxIntervalSeconds: TimeInterval = 0.32
    private let singleTapDelayWhenDoubleEnabledSeconds: TimeInterval = 0.33

    private let cornerZoneMargin: CGFloat = 0.22
    private let maxCornerTapDurationSeconds: TimeInterval = 0.25
    private let maxCornerTapDrift: CGFloat = 0.035

    private let minRestingSecondsForTipTap: TimeInterval = 0.075
    private let maxRestingDriftForTipTap: CGFloat = 0.035
    private let maxTipTapDurationSeconds: TimeInterval = 0.30
    private let tipTapCooldownSeconds: TimeInterval = 0.22

    private struct DeviceSessionState {
        var sessionStartTime: TimeInterval = 0
        var peakFingerCount = 0
        var tapReferenceCentroid: CGPoint?
        var maxTapDrift: CGFloat = 0
        var hasTriggeredInCurrentSession = false

        var activeSingleFingerCorner: TrackpadCorner?

        var swipeFingerCount = 0
        var swipeStartCentroid: CGPoint?
        var fiveFingerStartRadius: CGFloat?

        var restingState: RestingState?
        var pendingTipTap: PendingTipTap?

        var lastTapRecord: LastTapRecord?
        var pendingSingleTapWorkItem: DispatchWorkItem?
        var pendingSingleTapToken: UUID?

        var lastTriggerTime: TimeInterval = 0

        mutating func resetSession() {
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

        mutating func cancelPendingSingleTap() {
            pendingSingleTapWorkItem?.cancel()
            pendingSingleTapWorkItem = nil
            pendingSingleTapToken = nil
        }
    }

    private let lock = NSLock()
    private var onGesture: (@Sendable (TrackpadGestureKind) -> Void)?
    private var enabledGestures: Set<TrackpadGestureKind> = []
    private var deviceStates: [UInt: DeviceSessionState] = [:]
    private let tapDelayQueue = DispatchQueue(label: "com.jadeOsprey.Atlas.multitouch.tapDelay")

    func setCallback(_ callback: (@Sendable (TrackpadGestureKind) -> Void)?) {
        lock.lock()
        onGesture = callback
        for key in deviceStates.keys {
            deviceStates[key]?.cancelPendingSingleTap()
        }
        deviceStates.removeAll()
        lock.unlock()
    }

    func setEnabledGestures(_ gestures: Set<TrackpadGestureKind>) {
        lock.lock()
        enabledGestures = gestures
        lock.unlock()
    }

    func currentSingleFingerCorner() -> TrackpadCorner? {
        lock.lock()
        let corner = deviceStates.values.compactMap(\.activeSingleFingerCorner).first
        lock.unlock()
        return corner
    }

    func markPhysicalClickHandled() {
        lock.lock()
        let now = ProcessInfo.processInfo.systemUptime
        for key in deviceStates.keys where deviceStates[key]?.activeSingleFingerCorner != nil {
            deviceStates[key]?.hasTriggeredInCurrentSession = true
            deviceStates[key]?.lastTriggerTime = now
            deviceStates[key]?.cancelPendingSingleTap()
        }
        lock.unlock()
    }

    func processFrame(device: MTDeviceRef?, touchesPointer: UnsafeRawPointer?, count: Int) {
        var activeContacts: [CGPoint] = []
        if let touchesPointer, count > 0 {
            activeContacts.reserveCapacity(count)
            for index in 0..<count {
                let baseOffset = index * touchStrideBytes
                let state = touchesPointer.loadUnaligned(fromByteOffset: baseOffset + stateByteOffset, as: Int32.self)
                // Estados 4 (makeTouch) y 5 (touching) indican contacto real sobre el trackpad
                if state == 4 || state == 5 {
                    let posX = touchesPointer.loadUnaligned(fromByteOffset: baseOffset + normalizedPosXByteOffset, as: Float.self)
                    let posY = touchesPointer.loadUnaligned(fromByteOffset: baseOffset + normalizedPosYByteOffset, as: Float.self)
                    activeContacts.append(CGPoint(x: CGFloat(posX), y: CGFloat(posY)))
                }
            }
        }

        let deviceKey = device.map { UInt(bitPattern: $0) } ?? 0
        let now = ProcessInfo.processInfo.systemUptime
        var gestureToFire: TrackpadGestureKind?
        var callbackToInvoke: (@Sendable (TrackpadGestureKind) -> Void)?

        lock.lock()
        var session = deviceStates[deviceKey] ?? DeviceSessionState()
        let activeCount = activeContacts.count

        if activeCount == 0 {
            // Al levantar todos los dedos, evaluamos Tap simple, Doble Tap o Tap en esquina
            gestureToFire = evaluateTapOnReleaseLocked(
                session: &session,
                deviceKey: deviceKey,
                now: now
            )
            if gestureToFire != nil {
                callbackToInvoke = onGesture
            }
            session.resetSession()
            deviceStates[deviceKey] = session
            lock.unlock()

            if let gestureToFire {
                callbackToInvoke?(gestureToFire)
            }
            return
        }

        let centroid = computeCentroid(of: activeContacts)

        // Actualizar esquina activa cuando hay exactamente 1 dedo (para Click/Tap en esquinas)
        if activeCount == 1 {
            session.activeSingleFingerCorner = cornerForPoint(activeContacts[0])
        } else {
            session.activeSingleFingerCorner = nil
        }

        if session.sessionStartTime == 0 {
            session.sessionStartTime = now
            session.tapReferenceCentroid = centroid
            session.maxTapDrift = 0
        }

        if activeCount > session.peakFingerCount {
            session.peakFingerCount = activeCount
            session.tapReferenceCentroid = centroid
            session.maxTapDrift = 0
        } else if activeCount == session.peakFingerCount, let ref = session.tapReferenceCentroid {
            let drift = hypot(centroid.x - ref.x, centroid.y - ref.y)
            if drift > session.maxTapDrift {
                session.maxTapDrift = drift
            }
        }

        // 1. Evaluar TipTap (1 o 2 dedos apoyados + toque breve con un dedo extra a izquierda/derecha)
        if let tipTapGesture = evaluateTipTapLocked(
            session: &session,
            activeContacts: activeContacts,
            centroid: centroid,
            now: now
        ) {
            gestureToFire = tipTapGesture
            session.hasTriggeredInCurrentSession = true
            session.lastTriggerTime = now
            session.cancelPendingSingleTap()
            callbackToInvoke = onGesture
        }

        // 2. Evaluar Pinch de 5 dedos (cerrar / abrir) solo si alguno está habilitado
        let wantsPinchIn = enabledGestures.contains(.fiveFingerPinchIn)
        let wantsPinchOut = enabledGestures.contains(.fiveFingerPinchOut)
        if gestureToFire == nil,
           !session.hasTriggeredInCurrentSession,
           activeCount == 5,
           (wantsPinchIn || wantsPinchOut) {
            let avgRadius = computeAverageRadius(of: activeContacts, around: centroid)
            if session.fiveFingerStartRadius == nil {
                session.fiveFingerStartRadius = avgRadius
            } else if let startRadius = session.fiveFingerStartRadius,
                      (now - session.lastTriggerTime) >= pinchCooldownSeconds {
                let radiusDelta = avgRadius - startRadius
                if wantsPinchIn && radiusDelta <= -minimumPinchRadiusDelta {
                    gestureToFire = .fiveFingerPinchIn
                    session.hasTriggeredInCurrentSession = true
                    session.lastTriggerTime = now
                    session.cancelPendingSingleTap()
                    callbackToInvoke = onGesture
                } else if wantsPinchOut && radiusDelta >= minimumPinchRadiusDelta {
                    gestureToFire = .fiveFingerPinchOut
                    session.hasTriggeredInCurrentSession = true
                    session.lastTriggerTime = now
                    session.cancelPendingSingleTap()
                    callbackToInvoke = onGesture
                }
            }
        } else if activeCount != 5 {
            session.fiveFingerStartRadius = nil
        }

        // 3. Evaluar Swipes de 3, 4 o 5 dedos solo si el gesto resultante está habilitado
        if gestureToFire == nil,
           !session.hasTriggeredInCurrentSession,
           (activeCount == 3 || activeCount == 4 || activeCount == 5) {
            if session.swipeFingerCount != activeCount {
                session.swipeFingerCount = activeCount
                session.swipeStartCentroid = centroid
            } else if let start = session.swipeStartCentroid,
                      (now - session.lastTriggerTime) >= swipeCooldownSeconds {
                let deltaX = centroid.x - start.x
                let deltaY = centroid.y - start.y

                if let swipeGesture = detectSwipeDirection(
                    fingerCount: activeCount,
                    deltaX: deltaX,
                    deltaY: deltaY
                ),
                enabledGestures.contains(swipeGesture) {
                    gestureToFire = swipeGesture
                    session.hasTriggeredInCurrentSession = true
                    session.lastTriggerTime = now
                    session.pendingTipTap = nil
                    session.cancelPendingSingleTap()
                    callbackToInvoke = onGesture
                }
            }
        } else if activeCount < 3 {
            session.swipeFingerCount = 0
            session.swipeStartCentroid = nil
        }

        deviceStates[deviceKey] = session
        lock.unlock()

        if let gestureToFire {
            callbackToInvoke?(gestureToFire)
        }
    }

    private func evaluateTapOnReleaseLocked(
        session: inout DeviceSessionState,
        deviceKey: UInt,
        now: TimeInterval
    ) -> TrackpadGestureKind? {
        guard !session.hasTriggeredInCurrentSession, session.sessionStartTime > 0 else {
            return nil
        }

        let duration = now - session.sessionStartTime

        // Caso A: Tap en esquina con 1 dedo
        if session.peakFingerCount == 1,
           duration <= maxCornerTapDurationSeconds,
           session.maxTapDrift <= maxCornerTapDrift,
           (now - session.lastTriggerTime) >= tapCooldownSeconds,
           let tapPoint = session.tapReferenceCentroid,
           let corner = cornerForPoint(tapPoint) {
            let cornerTapGesture = corner.tapGesture
            if enabledGestures.contains(cornerTapGesture) {
                session.lastTriggerTime = now
                return cornerTapGesture
            }
            return nil
        }

        // Caso B: Tap simple o Doble Tap de 2, 3, 4 o 5 dedos
        guard (2...5).contains(session.peakFingerCount),
              duration <= maxTapDurationSeconds,
              session.maxTapDrift <= maxTapCentroidDrift else {
            return nil
        }

        let singleGesture = singleTapGesture(for: session.peakFingerCount)
        let doubleGesture = doubleTapGesture(for: session.peakFingerCount)

        let hasSingleEnabled = singleGesture.map { enabledGestures.contains($0) } ?? false
        let hasDoubleEnabled = doubleGesture.map { enabledGestures.contains($0) } ?? false

        guard hasSingleEnabled || hasDoubleEnabled else {
            return nil
        }

        // ¿Es el segundo toque de un Doble Tap?
        if hasDoubleEnabled,
           let doubleGesture,
           let previous = session.lastTapRecord,
           previous.fingerCount == session.peakFingerCount,
           (now - previous.timestamp) <= doubleTapMaxIntervalSeconds {
            session.cancelPendingSingleTap()
            session.lastTapRecord = nil
            session.lastTriggerTime = now
            return doubleGesture
        }

        // Primer toque detectado
        if hasDoubleEnabled {
            session.lastTapRecord = LastTapRecord(fingerCount: session.peakFingerCount, timestamp: now)
            if hasSingleEnabled, let singleGesture {
                scheduleDelayedSingleTapLocked(singleGesture, session: &session, deviceKey: deviceKey)
            }
            return nil
        }

        // Solo Tap simple habilitado (sin Doble Tap para ese número de dedos) -> disparo inmediato sin latencia
        if hasSingleEnabled, let singleGesture, (now - session.lastTriggerTime) >= tapCooldownSeconds {
            session.lastTriggerTime = now
            return singleGesture
        }

        return nil
    }

    private func scheduleDelayedSingleTapLocked(
        _ gesture: TrackpadGestureKind,
        session: inout DeviceSessionState,
        deviceKey: UInt
    ) {
        session.cancelPendingSingleTap()
        let token = UUID()
        session.pendingSingleTapToken = token

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var callback: (@Sendable (TrackpadGestureKind) -> Void)?
            self.lock.lock()
            guard var currentSession = self.deviceStates[deviceKey],
                  currentSession.pendingSingleTapToken == token else {
                self.lock.unlock()
                return
            }
            currentSession.pendingSingleTapWorkItem = nil
            currentSession.pendingSingleTapToken = nil
            currentSession.lastTapRecord = nil
            currentSession.lastTriggerTime = ProcessInfo.processInfo.systemUptime
            self.deviceStates[deviceKey] = currentSession
            callback = self.onGesture
            self.lock.unlock()
            callback?(gesture)
        }
        session.pendingSingleTapWorkItem = workItem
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

    private func isTipTapEnabled(forBaseFingerCount baseCount: Int) -> Bool {
        if baseCount == 1 {
            return enabledGestures.contains(.tipTapOneFingerLeft) || enabledGestures.contains(.tipTapOneFingerRight)
        }
        if baseCount == 2 {
            return enabledGestures.contains(.tipTapTwoFingersLeft) || enabledGestures.contains(.tipTapTwoFingersRight)
        }
        return false
    }

    private func evaluateTipTapLocked(
        session: inout DeviceSessionState,
        activeContacts: [CGPoint],
        centroid: CGPoint,
        now: TimeInterval
    ) -> TrackpadGestureKind? {
        let count = activeContacts.count

        if let pending = session.pendingTipTap, (now - pending.tipDownTime) > maxTipTapDurationSeconds {
            session.pendingTipTap = nil
        }

        // Fase 3: El dedo que tocó se levantó y quedaron los dedos apoyados
        if let pending = session.pendingTipTap, count == pending.baseFingerCount {
            session.pendingTipTap = nil
            if (now - pending.tipDownTime) <= maxTipTapDurationSeconds,
               (now - session.lastTriggerTime) >= tipTapCooldownSeconds {
                let candidateGesture: TrackpadGestureKind
                if pending.baseFingerCount == 1 {
                    candidateGesture = pending.isLeft ? .tipTapOneFingerLeft : .tipTapOneFingerRight
                } else {
                    candidateGesture = pending.isLeft ? .tipTapTwoFingersLeft : .tipTapTwoFingersRight
                }
                guard enabledGestures.contains(candidateGesture) else {
                    return nil
                }
                session.restingState = RestingState(
                    fingerCount: count,
                    sinceTime: now - minRestingSecondsForTipTap,
                    centroid: centroid,
                    positions: activeContacts
                )
                return candidateGesture
            }
            return nil
        }

        // Fase 2: Estando 1 o 2 dedos apoyados firmemente, apoya un dedo extra
        if session.pendingTipTap == nil,
           let resting = session.restingState,
           isTipTapEnabled(forBaseFingerCount: resting.fingerCount),
           count == resting.fingerCount + 1,
           (now - resting.sinceTime) >= minRestingSecondsForTipTap {
            if let tappingFinger = findNewestContact(in: activeContacts, comparedTo: resting.positions) {
                let isLeft = tappingFinger.x < resting.centroid.x
                session.pendingTipTap = PendingTipTap(
                    baseFingerCount: resting.fingerCount,
                    isLeft: isLeft,
                    tipDownTime: now
                )
            }
            return nil
        }

        if let resting = session.restingState, count > resting.fingerCount + 1 {
            session.pendingTipTap = nil
            return nil
        }

        // Fase 1: Registrar/actualizar 1 o 2 dedos en reposo sobre el trackpad
        if (count == 1 || count == 2) && isTipTapEnabled(forBaseFingerCount: count) {
            if let existing = session.restingState, existing.fingerCount == count {
                let drift = hypot(centroid.x - existing.centroid.x, centroid.y - existing.centroid.y)
                if drift > maxRestingDriftForTipTap {
                    session.restingState = RestingState(
                        fingerCount: count,
                        sinceTime: now,
                        centroid: centroid,
                        positions: activeContacts
                    )
                }
            } else {
                session.restingState = RestingState(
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

}

private let multitouchContactCallback: MTContactCallbackFunction = { device, touchesPointer, count, _, _ in
    MultitouchGestureProcessor.shared.processFrame(
        device: device,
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
