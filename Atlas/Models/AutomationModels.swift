import Foundation

/// Categoría principal del disparador de una automatización.
enum AutomationTriggerCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case keyboard
    case gesture
    case corner

    var id: String { rawValue }

    var tabTitle: String {
        switch self {
        case .keyboard: return String(localized: "Teclado")
        case .gesture: return String(localized: "Gesto")
        case .corner: return String(localized: "Esquina")
        }
    }

    var sidebarTitle: String {
        switch self {
        case .keyboard: return String(localized: "Atajos de teclado")
        case .gesture: return String(localized: "Gestos de trackpad")
        case .corner: return String(localized: "Esquinas")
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
        case .swipe: return String(localized: "Swipe")
        case .tap: return String(localized: "Tap")
        case .doubleTap: return String(localized: "Doble Tap")
        case .tipTap: return String(localized: "TipTap")
        case .pinch: return String(localized: "Pinch")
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
        case .pinchIn: return String(localized: "Cerrar")
        case .pinchOut: return String(localized: "Abrir")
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
        case .fourFingerSwipeUp: return String(localized: "4 dedos ↑")
        case .fourFingerSwipeDown: return String(localized: "4 dedos ↓")
        case .fourFingerSwipeLeft: return String(localized: "4 dedos ←")
        case .fourFingerSwipeRight: return String(localized: "4 dedos →")
        case .threeFingerSwipeUp: return String(localized: "3 dedos ↑")
        case .threeFingerSwipeDown: return String(localized: "3 dedos ↓")
        case .threeFingerSwipeLeft: return String(localized: "3 dedos ←")
        case .threeFingerSwipeRight: return String(localized: "3 dedos →")
        case .fiveFingerSwipeLeft: return String(localized: "5 dedos ←")
        case .fiveFingerSwipeRight: return String(localized: "5 dedos →")
        case .fiveFingerPinchIn: return String(localized: "Pinch 5 cerrar")
        case .fiveFingerPinchOut: return String(localized: "Pinch 5 abrir")
        case .threeFingerTap: return String(localized: "Tap 3 dedos")
        case .fourFingerTap: return String(localized: "Tap 4 dedos")
        case .fiveFingerTap: return String(localized: "Tap 5 dedos")
        case .twoFingerDoubleTap: return String(localized: "Doble Tap 2")
        case .threeFingerDoubleTap: return String(localized: "Doble Tap 3")
        case .fourFingerDoubleTap: return String(localized: "Doble Tap 4")
        case .fiveFingerDoubleTap: return String(localized: "Doble Tap 5")
        case .tipTapOneFingerLeft: return String(localized: "TipTap 1 ←")
        case .tipTapOneFingerRight: return String(localized: "TipTap 1 →")
        case .tipTapTwoFingersLeft: return String(localized: "TipTap 2 dedos ←")
        case .tipTapTwoFingersRight: return String(localized: "TipTap 2 dedos →")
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
            return String(localized: "El gesto del sistema hacia arriba (Mission Control) puede estar activo y chocar con este.")
        case .fourFingerSwipeDown, .threeFingerSwipeDown:
            return String(localized: "El gesto del sistema hacia abajo (Exposé de app) puede estar activo y chocar con este.")
        case .fourFingerSwipeLeft, .fourFingerSwipeRight, .threeFingerSwipeLeft, .threeFingerSwipeRight:
            return String(localized: "El gesto del sistema para cambiar entre escritorios puede estar activo y chocar con este.")
        case .fiveFingerPinchIn, .fiveFingerPinchOut:
            return String(localized: "El gesto de pellizco con 5 dedos del sistema (Launchpad / Escritorio) puede chocar con este.")
        default:
            return nil
        }
    }
}

/// Disparador unificado de una automatización (teclado, gesto multitouch o esquina del trackpad).
enum AutomationTrigger: Hashable, Sendable {
    case keyboard(keyCombo: KeyCombo?)
    case gesture(gesture: TrackpadGestureKind, modifiers: KeyModifiers = [])
    case corner(corner: TrackpadCorner, action: TrackpadCornerAction, modifiers: KeyModifiers = [])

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
        case .gesture(let gesture, _):
            return gesture
        case .corner(let corner, let action, _):
            return action == .tap ? corner.tapGesture : corner.clickGesture
        }
    }

    var trackpadModifiers: KeyModifiers {
        switch self {
        case .keyboard:
            return []
        case .gesture(_, let modifiers):
            return modifiers
        case .corner(_, _, let modifiers):
            return modifiers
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
            return keyCombo?.displayString ?? String(localized: "Sin atajo")
        case .gesture(let gesture, let modifiers):
            let prefix = modifiers.displaySymbols
            return prefix.isEmpty ? gesture.pillBadgeText : "\(prefix) \(gesture.pillBadgeText)"
        case .corner(let corner, let action, let modifiers):
            let prefix = modifiers.displaySymbols
            let base = "\(action.displayName) \(corner.shortArrow)"
            return prefix.isEmpty ? base : "\(prefix) \(base)"
        }
    }

    var macOSSystemConflictWarning: String? {
        guard trackpadModifiers.isEmpty else { return nil }
        return trackpadGestureKind?.macOSSystemConflictWarning
    }

    static func defaultTrigger(for category: AutomationTriggerCategory) -> AutomationTrigger {
        switch category {
        case .keyboard:
            return .keyboard(keyCombo: nil)
        case .gesture:
            return .gesture(gesture: .fourFingerSwipeUp, modifiers: [])
        case .corner:
            return .corner(corner: .topLeft, action: .tap, modifiers: [])
        }
    }

    static func fromTrackpadGesture(
        _ gesture: TrackpadGestureKind,
        modifiers: KeyModifiers = []
    ) -> AutomationTrigger {
        if let cornerInfo = gesture.cornerComponents {
            return .corner(corner: cornerInfo.corner, action: cornerInfo.action, modifiers: modifiers)
        }
        return .gesture(gesture: gesture, modifiers: modifiers)
    }
}

extension AutomationTrigger: Codable {
    private enum CodingKeys: String, CodingKey {
        case keyboard
        case gesture
        case corner
    }

    private enum KeyboardKeys: String, CodingKey {
        case keyCombo
    }

    private enum GestureKeys: String, CodingKey {
        case gesture
        case modifiers
    }

    private enum CornerKeys: String, CodingKey {
        case corner
        case action
        case modifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.keyboard) {
            let nested = try container.nestedContainer(keyedBy: KeyboardKeys.self, forKey: .keyboard)
            let keyCombo = try nested.decodeIfPresent(KeyCombo.self, forKey: .keyCombo)
            self = .keyboard(keyCombo: keyCombo)
        } else if container.contains(.gesture) {
            let nested = try container.nestedContainer(keyedBy: GestureKeys.self, forKey: .gesture)
            let gesture = try nested.decode(TrackpadGestureKind.self, forKey: .gesture)
            let modifiers = try nested.decodeIfPresent(KeyModifiers.self, forKey: .modifiers) ?? []
            self = .gesture(gesture: gesture, modifiers: modifiers)
        } else if container.contains(.corner) {
            let nested = try container.nestedContainer(keyedBy: CornerKeys.self, forKey: .corner)
            let corner = try nested.decode(TrackpadCorner.self, forKey: .corner)
            let action = try nested.decode(TrackpadCornerAction.self, forKey: .action)
            let modifiers = try nested.decodeIfPresent(KeyModifiers.self, forKey: .modifiers) ?? []
            self = .corner(corner: corner, action: action, modifiers: modifiers)
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "AutomationTrigger desconocido en JSON."
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .keyboard(let keyCombo):
            var nested = container.nestedContainer(keyedBy: KeyboardKeys.self, forKey: .keyboard)
            try nested.encodeIfPresent(keyCombo, forKey: .keyCombo)
        case .gesture(let gesture, let modifiers):
            var nested = container.nestedContainer(keyedBy: GestureKeys.self, forKey: .gesture)
            try nested.encode(gesture, forKey: .gesture)
            if !modifiers.isEmpty {
                try nested.encode(modifiers, forKey: .modifiers)
            }
        case .corner(let corner, let action, let modifiers):
            var nested = container.nestedContainer(keyedBy: CornerKeys.self, forKey: .corner)
            try nested.encode(corner, forKey: .corner)
            try nested.encode(action, forKey: .action)
            if !modifiers.isEmpty {
                try nested.encode(modifiers, forKey: .modifiers)
            }
        }
    }
}

/// Intensidad de la vibración háptica al disparar gestos y esquinas del trackpad.
enum HapticFeedbackStyle: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case off
    case subtle
    case firm

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return String(localized: "Desactivada")
        case .subtle: return String(localized: "Sutil")
        case .firm: return String(localized: "Firme")
        }
    }
}

/// Ajustes configurables para la ejecución de secuencias de pasos y respuesta háptica.
struct SequenceExecutionSettings: Codable, Hashable, Sendable {
    var minimumInterStepDelayMs: Int = 140
    var menuWaitTimeoutSeconds: Int = 3
    var stopOnFirstFailure: Bool = true
    var trackpadHapticStyle: HapticFeedbackStyle = .subtle

    nonisolated static let `default` = SequenceExecutionSettings()

    init(
        minimumInterStepDelayMs: Int = 140,
        menuWaitTimeoutSeconds: Int = 3,
        stopOnFirstFailure: Bool = true,
        trackpadHapticStyle: HapticFeedbackStyle = .subtle
    ) {
        self.minimumInterStepDelayMs = minimumInterStepDelayMs
        self.menuWaitTimeoutSeconds = menuWaitTimeoutSeconds
        self.stopOnFirstFailure = stopOnFirstFailure
        self.trackpadHapticStyle = trackpadHapticStyle
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.minimumInterStepDelayMs = try container.decodeIfPresent(Int.self, forKey: .minimumInterStepDelayMs) ?? 140
        self.menuWaitTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .menuWaitTimeoutSeconds) ?? 3
        self.stopOnFirstFailure = try container.decodeIfPresent(Bool.self, forKey: .stopOnFirstFailure) ?? true
        self.trackpadHapticStyle = try container.decodeIfPresent(HapticFeedbackStyle.self, forKey: .trackpadHapticStyle) ?? .subtle
    }
}

/// App excluida explícitamente en una automatización configurada para "Todas las apps".
struct ExcludedApp: Codable, Hashable, Identifiable, Sendable {
    var bundleIdentifier: String
    var appName: String

    var id: String { bundleIdentifier }
}

/// Modelo unificado de automatización de Atlas: Disparador → App → Pasos.
struct AtlasAutomation: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var appScope: AppScope
    var excludedApps: [ExcludedApp] = []
    var trigger: AutomationTrigger
    var isEnabled: Bool = true
    var steps: [SequenceStep] = []

    init(
        id: UUID = UUID(),
        name: String,
        appScope: AppScope,
        excludedApps: [ExcludedApp] = [],
        trigger: AutomationTrigger,
        isEnabled: Bool = true,
        steps: [SequenceStep] = []
    ) {
        self.id = id
        self.name = name
        self.appScope = appScope
        self.excludedApps = excludedApps
        self.trigger = trigger
        self.isEnabled = isEnabled
        self.steps = steps
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.appScope = try container.decode(AppScope.self, forKey: .appScope)
        self.excludedApps = try container.decodeIfPresent([ExcludedApp].self, forKey: .excludedApps) ?? []
        self.trigger = try container.decode(AutomationTrigger.self, forKey: .trigger)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.steps = try container.decodeIfPresent([SequenceStep].self, forKey: .steps) ?? []
    }

    var isRunnable: Bool {
        trigger.isConfigured && !steps.isEmpty
    }

    var stepsCountLabel: String {
        switch steps.count {
        case 0: return String(localized: "Sin pasos")
        case 1: return String(localized: "1 paso")
        default: return String(localized: "\(steps.count) pasos")
        }
    }

    func isExcluded(bundleIdentifier: String?) -> Bool {
        guard case .allApps = appScope,
              let bundleIdentifier,
              !excludedApps.isEmpty else {
            return false
        }
        return excludedApps.contains { $0.bundleIdentifier == bundleIdentifier }
    }

    func applies(toFrontmostBundleIdentifier bundleIdentifier: String?) -> Bool {
        switch appScope {
        case .allApps:
            return !isExcluded(bundleIdentifier: bundleIdentifier)
        case .specificApp(let targetBundleId, _):
            return targetBundleId == bundleIdentifier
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
