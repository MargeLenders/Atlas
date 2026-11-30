import Foundation

/// Las 4 esquinas físicas del trackpad.
enum TrackpadCorner: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topLeft: return String(localized: "Superior izquierda")
        case .topRight: return String(localized: "Superior derecha")
        case .bottomLeft: return String(localized: "Inferior izquierda")
        case .bottomRight: return String(localized: "Inferior derecha")
        }
    }

    var shortArrow: String {
        switch self {
        case .topLeft: return "↖"
        case .topRight: return "↗"
        case .bottomLeft: return "↙"
        case .bottomRight: return "↘"
        }
    }

    nonisolated var tapGesture: TrackpadGestureKind {
        switch self {
        case .topLeft: return .cornerTapTopLeft
        case .topRight: return .cornerTapTopRight
        case .bottomLeft: return .cornerTapBottomLeft
        case .bottomRight: return .cornerTapBottomRight
        }
    }

    nonisolated var clickGesture: TrackpadGestureKind {
        switch self {
        case .topLeft: return .cornerClickTopLeft
        case .topRight: return .cornerClickTopRight
        case .bottomLeft: return .cornerClickBottomLeft
        case .bottomRight: return .cornerClickBottomRight
        }
    }
}

/// Catálogo completo de gestos de trackpad soportados por Atlas.
enum TrackpadGestureKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    // Swipes 4 dedos
    case fourFingerSwipeUp
    case fourFingerSwipeDown
    case fourFingerSwipeLeft
    case fourFingerSwipeRight

    // Swipes 3 dedos
    case threeFingerSwipeUp
    case threeFingerSwipeDown
    case threeFingerSwipeLeft
    case threeFingerSwipeRight

    // Swipes y Pinch 5 dedos
    case fiveFingerSwipeLeft
    case fiveFingerSwipeRight
    case fiveFingerPinchIn
    case fiveFingerPinchOut

    // Toques (Tap simple)
    case threeFingerTap
    case fourFingerTap
    case fiveFingerTap

    // Doble Tap
    case twoFingerDoubleTap
    case threeFingerDoubleTap
    case fourFingerDoubleTap
    case fiveFingerDoubleTap

    // TipTap
    case tipTapOneFingerLeft
    case tipTapOneFingerRight
    case tipTapTwoFingersLeft
    case tipTapTwoFingersRight

    // Tap en esquinas
    case cornerTapTopLeft
    case cornerTapTopRight
    case cornerTapBottomLeft
    case cornerTapBottomRight

    // Click físico en esquinas
    case cornerClickTopLeft
    case cornerClickTopRight
    case cornerClickBottomLeft
    case cornerClickBottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fourFingerSwipeUp: return String(localized: "Swipe 4 dedos ↑")
        case .fourFingerSwipeDown: return String(localized: "Swipe 4 dedos ↓")
        case .fourFingerSwipeLeft: return String(localized: "Swipe 4 dedos ←")
        case .fourFingerSwipeRight: return String(localized: "Swipe 4 dedos →")
        case .threeFingerSwipeUp: return String(localized: "Swipe 3 dedos ↑")
        case .threeFingerSwipeDown: return String(localized: "Swipe 3 dedos ↓")
        case .threeFingerSwipeLeft: return String(localized: "Swipe 3 dedos ←")
        case .threeFingerSwipeRight: return String(localized: "Swipe 3 dedos →")
        case .fiveFingerSwipeLeft: return String(localized: "Swipe 5 dedos ←")
        case .fiveFingerSwipeRight: return String(localized: "Swipe 5 dedos →")
        case .fiveFingerPinchIn: return String(localized: "Pinch 5 dedos (cerrar)")
        case .fiveFingerPinchOut: return String(localized: "Pinch 5 dedos (abrir)")
        case .threeFingerTap: return String(localized: "Tap 3 dedos")
        case .fourFingerTap: return String(localized: "Tap 4 dedos")
        case .fiveFingerTap: return String(localized: "Tap 5 dedos")
        case .twoFingerDoubleTap: return String(localized: "Doble Tap 2 dedos")
        case .threeFingerDoubleTap: return String(localized: "Doble Tap 3 dedos")
        case .fourFingerDoubleTap: return String(localized: "Doble Tap 4 dedos")
        case .fiveFingerDoubleTap: return String(localized: "Doble Tap 5 dedos")
        case .tipTapOneFingerLeft: return String(localized: "TipTap 1 dedo ← Izquierda")
        case .tipTapOneFingerRight: return String(localized: "TipTap 1 dedo → Derecha")
        case .tipTapTwoFingersLeft: return String(localized: "TipTap 2 dedos ← Izquierda")
        case .tipTapTwoFingersRight: return String(localized: "TipTap 2 dedos → Derecha")
        case .cornerTapTopLeft: return String(localized: "Tap esquina superior izquierda")
        case .cornerTapTopRight: return String(localized: "Tap esquina superior derecha")
        case .cornerTapBottomLeft: return String(localized: "Tap esquina inferior izquierda")
        case .cornerTapBottomRight: return String(localized: "Tap esquina inferior derecha")
        case .cornerClickTopLeft: return String(localized: "Click esquina superior izquierda")
        case .cornerClickTopRight: return String(localized: "Click esquina superior derecha")
        case .cornerClickBottomLeft: return String(localized: "Click esquina inferior izquierda")
        case .cornerClickBottomRight: return String(localized: "Click esquina inferior derecha")
        }
    }

    var shortBadge: String {
        switch self {
        case .fourFingerSwipeUp: return "4↑"
        case .fourFingerSwipeDown: return "4↓"
        case .fourFingerSwipeLeft: return "4←"
        case .fourFingerSwipeRight: return "4→"
        case .threeFingerSwipeUp: return "3↑"
        case .threeFingerSwipeDown: return "3↓"
        case .threeFingerSwipeLeft: return "3←"
        case .threeFingerSwipeRight: return "3→"
        case .fiveFingerSwipeLeft: return "5←"
        case .fiveFingerSwipeRight: return "5→"
        case .fiveFingerPinchIn: return "5 Pinch"
        case .fiveFingerPinchOut: return "5 Abrir"
        case .threeFingerTap: return "3 Tap"
        case .fourFingerTap: return "4 Tap"
        case .fiveFingerTap: return "5 Tap"
        case .twoFingerDoubleTap: return "2×2 Tap"
        case .threeFingerDoubleTap: return "3×2 Tap"
        case .fourFingerDoubleTap: return "4×2 Tap"
        case .fiveFingerDoubleTap: return "5×2 Tap"
        case .tipTapOneFingerLeft: return "Tip 1←"
        case .tipTapOneFingerRight: return "Tip 1→"
        case .tipTapTwoFingersLeft: return "Tip 2←"
        case .tipTapTwoFingersRight: return "Tip 2→"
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

    static var groupedCategories: [(title: String, gestures: [TrackpadGestureKind])] {
        [
            ("Swipes de 4 dedos", [.fourFingerSwipeUp, .fourFingerSwipeDown, .fourFingerSwipeLeft, .fourFingerSwipeRight]),
            ("Swipes de 3 dedos", [.threeFingerSwipeUp, .threeFingerSwipeDown, .threeFingerSwipeLeft, .threeFingerSwipeRight]),
            ("5 dedos (Swipe y Pinch)", [.fiveFingerSwipeLeft, .fiveFingerSwipeRight, .fiveFingerPinchIn, .fiveFingerPinchOut]),
            ("Toques (Tap simple)", [.threeFingerTap, .fourFingerTap, .fiveFingerTap]),
            ("Doble Tap", [.twoFingerDoubleTap, .threeFingerDoubleTap, .fourFingerDoubleTap, .fiveFingerDoubleTap]),
            ("TipTap", [.tipTapOneFingerLeft, .tipTapOneFingerRight, .tipTapTwoFingersLeft, .tipTapTwoFingersRight]),
            ("Tap en esquinas", [.cornerTapTopLeft, .cornerTapTopRight, .cornerTapBottomLeft, .cornerTapBottomRight]),
            ("Click en esquinas", [.cornerClickTopLeft, .cornerClickTopRight, .cornerClickBottomLeft, .cornerClickBottomRight])
        ]
    }
}

/// Acción que dispara un gesto de trackpad.
enum TrackpadGestureAction: Codable, Hashable, Sendable {
    case keystroke(keyCombo: KeyCombo)
    case systemAction(action: SystemActionKind)
    case launchOrToggleApp(bundleIdentifier: String, appName: String)
    case runSequence(sequenceId: UUID)
    /// Alias heredado para compatibilidad con archivos JSON previos.
    case missionControl

    var summaryText: String {
        switch self {
        case .keystroke(let keyCombo):
            return keyCombo.displayString
        case .systemAction(let action):
            return action.displayName
        case .launchOrToggleApp(_, let appName):
            return "App: \(appName)"
        case .runSequence:
            return "Secuencia de Atlas"
        case .missionControl:
            return SystemActionKind.missionControl.displayName
        }
    }
}

/// Regla que asocia un gesto del trackpad con una acción para una app o para todas.
struct TrackpadGestureRule: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var appScope: AppScope
    var gesture: TrackpadGestureKind
    var action: TrackpadGestureAction
    var isEnabled: Bool = true

    static func defaultMissionControlRule() -> TrackpadGestureRule {
        TrackpadGestureRule(
            name: "Mission Control + Escritorios",
            appScope: .allApps,
            gesture: .fourFingerSwipeUp,
            action: .systemAction(action: .missionControl),
            isEnabled: true
        )
    }
}
