import Foundation

/// Categoría principal del disparador de una automatización.
enum AutomationTriggerCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case keyboard
    case gesture
    case corner

    var id: String { rawValue }

    var tabTitle: String {
        switch self {
        case .keyboard: return "Teclado"
        case .gesture: return "Gesto"
        case .corner: return "Esquina"
        }
    }

    var sidebarTitle: String {
        switch self {
        case .keyboard: return "Atajos de teclado"
        case .gesture: return "Gestos de trackpad"
        case .corner: return "Esquinas"
        }
    }

    var systemImage: String {
        switch self {
        case .keyboard: return "keyboard"
        case .gesture: return "rectangle.and.hand.point.up.left"
        case .corner: return "viewfinder"
        }
    }
}

/// Tipo de interacción sobre una esquina física del trackpad.
enum TrackpadCornerAction: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case tap
    case click

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tap: return "Tap"
        case .click: return "Click"
        }
    }
}

/// Familia visual para el selector dinámico de gestos multitouch.
enum GestureVisualFamily: String, CaseIterable, Identifiable, Sendable {
    case swipe
    case tap
    case doubleTap
    case tipTap
    case pinch

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .swipe: return "Swipe"
        case .tap: return "Tap"
        case .doubleTap: return "Doble Tap"
        case .tipTap: return "TipTap"
        case .pinch: return "Pinch"
        }
    }

    var supportedFingerCounts: [Int] {
        switch self {
        case .swipe: return [3, 4, 5]
        case .tap: return [3, 4, 5]
        case .doubleTap: return [2, 3, 4, 5]
        case .tipTap: return [1, 2]
        case .pinch: return [5]
        }
    }

    func supportedDirections(forFingerCount fingerCount: Int) -> [GestureVisualDirection] {
        switch self {
        case .swipe:
            return fingerCount == 5 ? [.left, .right] : [.up, .down, .left, .right]
        case .tap, .doubleTap:
            return []
        case .tipTap:
            return [.left, .right]
        case .pinch:
            return [.pinchIn, .pinchOut]
        }
    }
}

/// Dirección visual para el selector dinámico de gestos multitouch.
enum GestureVisualDirection: String, CaseIterable, Identifiable, Sendable {
    case up
    case down
    case left
    case right
    case pinchIn
    case pinchOut

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        case .pinchIn: return "Cerrar"
        case .pinchOut: return "Abrir"
        }
    }
}

extension TrackpadGestureKind {
    var isCornerGesture: Bool {
        cornerComponents != nil
    }

    var cornerComponents: (corner: TrackpadCorner, action: TrackpadCornerAction)? {
        switch self {
        case .cornerTapTopLeft: return (.topLeft, .tap)
        case .cornerTapTopRight: return (.topRight, .tap)
        case .cornerTapBottomLeft: return (.bottomLeft, .tap)
        case .cornerTapBottomRight: return (.bottomRight, .tap)
        case .cornerClickTopLeft: return (.topLeft, .click)
        case .cornerClickTopRight: return (.topRight, .click)
        case .cornerClickBottomLeft: return (.bottomLeft, .click)
        case .cornerClickBottomRight: return (.bottomRight, .click)
        default: return nil
        }
    }

    var visualComponents: (family: GestureVisualFamily, fingerCount: Int, direction: GestureVisualDirection?) {
        switch self {
        case .threeFingerSwipeUp: return (.swipe, 3, .up)
        case .threeFingerSwipeDown: return (.swipe, 3, .down)
        case .threeFingerSwipeLeft: return (.swipe, 3, .left)
        case .threeFingerSwipeRight: return (.swipe, 3, .right)
        case .fourFingerSwipeUp: return (.swipe, 4, .up)
        case .fourFingerSwipeDown: return (.swipe, 4, .down)
        case .fourFingerSwipeLeft: return (.swipe, 4, .left)
        case .fourFingerSwipeRight: return (.swipe, 4, .right)
        case .fiveFingerSwipeLeft: return (.swipe, 5, .left)
        case .fiveFingerSwipeRight: return (.swipe, 5, .right)
        case .fiveFingerPinchIn: return (.pinch, 5, .pinchIn)
        case .fiveFingerPinchOut: return (.pinch, 5, .pinchOut)
        case .threeFingerTap: return (.tap, 3, nil)
        case .fourFingerTap: return (.tap, 4, nil)
        case .fiveFingerTap: return (.tap, 5, nil)
        case .twoFingerDoubleTap: return (.doubleTap, 2, nil)
        case .threeFingerDoubleTap: return (.doubleTap, 3, nil)
        case .fourFingerDoubleTap: return (.doubleTap, 4, nil)
        case .fiveFingerDoubleTap: return (.doubleTap, 5, nil)
        case .tipTapOneFingerLeft: return (.tipTap, 1, .left)
        case .tipTapOneFingerRight: return (.tipTap, 1, .right)
        case .tipTapTwoFingersLeft: return (.tipTap, 2, .left)
        case .tipTapTwoFingersRight: return (.tipTap, 2, .right)
        default: return (.swipe, 4, .up)
        }
    }

    static func fromVisual(
        family: GestureVisualFamily,
        fingerCount: Int,
        direction: GestureVisualDirection?
    ) -> TrackpadGestureKind {
        let validFingers = family.supportedFingerCounts.contains(fingerCount)
            ? fingerCount
            : (family.supportedFingerCounts.first ?? 3)
        let validDirections = family.supportedDirections(forFingerCount: validFingers)
        let resolvedDirection = direction.flatMap { validDirections.contains($0) ? $0 : nil } ?? validDirections.first

        switch family {
        case .swipe:
            switch (validFingers, resolvedDirection) {
            case (3, .up): return .threeFingerSwipeUp
            case (3, .down): return .threeFingerSwipeDown
            case (3, .left): return .threeFingerSwipeLeft
            case (3, .right): return .threeFingerSwipeRight
            case (4, .up): return .fourFingerSwipeUp
            case (4, .down): return .fourFingerSwipeDown
            case (4, .left): return .fourFingerSwipeLeft
            case (4, .right): return .fourFingerSwipeRight
            case (5, .left): return .fiveFingerSwipeLeft
            case (5, .right): return .fiveFingerSwipeRight
            default: return .fourFingerSwipeUp
            }
        case .tap:
            switch validFingers {
            case 3: return .threeFingerTap
            case 4: return .fourFingerTap
            default: return .fiveFingerTap
            }
        case .doubleTap:
            switch validFingers {
            case 2: return .twoFingerDoubleTap
            case 3: return .threeFingerDoubleTap
            case 4: return .fourFingerDoubleTap
            default: return .fiveFingerDoubleTap
            }
        case .tipTap:
            switch (validFingers, resolvedDirection) {
            case (1, .left): return .tipTapOneFingerLeft
            case (1, .right): return .tipTapOneFingerRight
            case (2, .left): return .tipTapTwoFingersLeft
            default: return .tipTapTwoFingersRight
            }
        case .pinch:
            return resolvedDirection == .pinchOut ? .fiveFingerPinchOut : .fiveFingerPinchIn
        }
    }

    var pillBadgeText: String {
        switch self {
        case .fourFingerSwipeUp: return "4 dedos ↑"
        case .fourFingerSwipeDown: return "4 dedos ↓"
        case .fourFingerSwipeLeft: return "4 dedos ←"
        case .fourFingerSwipeRight: return "4 dedos →"
        case .threeFingerSwipeUp: return "3 dedos ↑"
        case .threeFingerSwipeDown: return "3 dedos ↓"
        case .threeFingerSwipeLeft: return "3 dedos ←"
        case .threeFingerSwipeRight: return "3 dedos →"
        case .fiveFingerSwipeLeft: return "5 dedos ←"
        case .fiveFingerSwipeRight: return "5 dedos →"
        case .fiveFingerPinchIn: return "Pinch 5 cerrar"
        case .fiveFingerPinchOut: return "Pinch 5 abrir"
        case .threeFingerTap: return "Tap 3 dedos"
        case .fourFingerTap: return "Tap 4 dedos"
        case .fiveFingerTap: return "Tap 5 dedos"
        case .twoFingerDoubleTap: return "Doble Tap 2"
        case .threeFingerDoubleTap: return "Doble Tap 3"
        case .fourFingerDoubleTap: return "Doble Tap 4"
        case .fiveFingerDoubleTap: return "Doble Tap 5"
        case .tipTapOneFingerLeft: return "TipTap 1 ←"
        case .tipTapOneFingerRight: return "TipTap 1 →"
        case .tipTapTwoFingersLeft: return "TipTap 2 dedos ←"
        case .tipTapTwoFingersRight: return "TipTap 2 dedos →"
        case .cornerTapTopLeft: return "Tap ↖"
        case .cornerTapTopRight: return "Tap ↗"
        case .cornerTapBottomLeft: return "Tap ↙"
        case .cornerTapBottomRight: return "Tap ↘"
        case .cornerClickTopLeft: return "Click ↖"
        case .cornerClickTopRight: return "Click ↗"
        case .cornerClickBottomLeft: return "Click ↙"
        case .cornerClickBottomRight: return "Click ↘"
        }
    }

    /// Devuelve un aviso si el gesto coincide con un gesto nativo habitual de macOS.
    var macOSSystemConflictWarning: String? {
        switch self {
        case .fourFingerSwipeUp, .threeFingerSwipeUp:
            return "El gesto del sistema hacia arriba (Mission Control) puede estar activo y chocar con este."
        case .fourFingerSwipeDown, .threeFingerSwipeDown:
            return "El gesto del sistema hacia abajo (Exposé de app) puede estar activo y chocar con este."
        case .fourFingerSwipeLeft, .fourFingerSwipeRight, .threeFingerSwipeLeft, .threeFingerSwipeRight:
            return "El gesto del sistema para cambiar entre escritorios puede estar activo y chocar con este."
        case .fiveFingerPinchIn, .fiveFingerPinchOut:
            return "El gesto de pellizco con 5 dedos del sistema (Launchpad / Escritorio) puede chocar con este."
        default:
            return nil
        }
    }
}

/// Disparador unificado de una automatización (teclado, gesto multitouch o esquina del trackpad).
enum AutomationTrigger: Codable, Hashable, Sendable {
    case keyboard(keyCombo: KeyCombo?)
    case gesture(gesture: TrackpadGestureKind)
    case corner(corner: TrackpadCorner, action: TrackpadCornerAction)

    var category: AutomationTriggerCategory {
        switch self {
        case .keyboard: return .keyboard
        case .gesture: return .gesture
        case .corner: return .corner
        }
    }

    var keyCombo: KeyCombo? {
        if case .keyboard(let keyCombo) = self {
            return keyCombo
        }
        return nil
    }

    var trackpadGestureKind: TrackpadGestureKind? {
        switch self {
        case .keyboard:
            return nil
        case .gesture(let gesture):
            return gesture
        case .corner(let corner, let action):
            return action == .tap ? corner.tapGesture : corner.clickGesture
        }
    }

    var isConfigured: Bool {
        switch self {
        case .keyboard(let keyCombo):
            return keyCombo != nil
        case .gesture, .corner:
            return true
        }
    }

    var badgeText: String {
        switch self {
        case .keyboard(let keyCombo):
            return keyCombo?.displayString ?? "Sin atajo"
        case .gesture(let gesture):
            return gesture.pillBadgeText
        case .corner(let corner, let action):
            return "\(action.displayName) \(corner.shortArrow)"
        }
    }

    var macOSSystemConflictWarning: String? {
        trackpadGestureKind?.macOSSystemConflictWarning
    }

    static func defaultTrigger(for category: AutomationTriggerCategory) -> AutomationTrigger {
        switch category {
        case .keyboard:
            return .keyboard(keyCombo: nil)
        case .gesture:
            return .gesture(gesture: .fourFingerSwipeUp)
        case .corner:
            return .corner(corner: .topLeft, action: .tap)
        }
    }

    static func fromTrackpadGesture(_ gesture: TrackpadGestureKind) -> AutomationTrigger {
        if let cornerInfo = gesture.cornerComponents {
            return .corner(corner: cornerInfo.corner, action: cornerInfo.action)
        }
        return .gesture(gesture: gesture)
    }
}

/// Ajustes configurables para la ejecución de secuencias de pasos.
struct SequenceExecutionSettings: Codable, Hashable, Sendable {
    var minimumInterStepDelayMs: Int = 140
    var menuWaitTimeoutSeconds: Int = 3
    var stopOnFirstFailure: Bool = true

    nonisolated static let `default` = SequenceExecutionSettings()
}

/// Modelo unificado de automatización de Atlas: Disparador → App → Pasos.
struct AtlasAutomation: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var appScope: AppScope
    var trigger: AutomationTrigger
    var isEnabled: Bool = true
    var steps: [SequenceStep] = []

    var isRunnable: Bool {
        trigger.isConfigured && !steps.isEmpty
    }

    var stepsCountLabel: String {
        switch steps.count {
        case 0: return "Sin pasos"
        case 1: return "1 paso"
        default: return "\(steps.count) pasos"
        }
    }

    static func defaultMissionControlAutomation() -> AtlasAutomation {
        AtlasAutomation(
            name: "Mission Control + Escritorios",
            appScope: .allApps,
            trigger: .gesture(gesture: .fourFingerSwipeUp),
            isEnabled: true,
            steps: [
                SequenceStep(kind: .systemAction(action: .missionControl))
            ]
        )
    }
}

/// Respaldo unificado v3 exportable e importable de Atlas.
struct AtlasUnifiedBackupPayload: Codable, Sendable {
    var version: Int = 3
    var exportedAt: Date = Date()
    var isAtlasActive: Bool
    var executionSettings: SequenceExecutionSettings
    var automations: [AtlasAutomation]
}
