import Foundation

/// Acciones nativas del sistema reutilizables desde Trackpad y Atajos de teclado.
enum SystemActionKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    // Ventanas y Escritorios
    case missionControl
    case appExpose
    case showDesktop
    case previousSpace
    case nextSpace
    case previousApp
    case switchApp
    case switchWindowSameApp
    case nextTab
    case previousTab

    // Audio, Brillo y Multimedia
    case volumeUp
    case volumeDown
    case volumeMute
    case brightnessUp
    case brightnessDown
    case mediaPlayPause
    case mediaNext
    case mediaPrevious

    // Sistema y Pantalla
    case startScreenSaver
    case sleepDisplay
    case lockScreen
    case toggleDarkMode

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        if let value = SystemActionKind(rawValue: rawValue) {
            self = value
        } else if rawValue == "missionControlDrag" || rawValue == "missionControlCursorJump" {
            self = .missionControl
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Cannot initialize SystemActionKind from invalid String value \(rawValue)"
            )
        }
    }

    var id: String { rawValue }

    /// Indica si la acción envía eventos sintéticos de teclado/multimedia que requieren permiso de Accesibilidad.
    var requiresAccessibilityPermission: Bool {
        switch self {
        case .previousSpace, .nextSpace, .switchApp, .switchWindowSameApp,
             .nextTab, .previousTab, .volumeUp, .volumeDown, .volumeMute,
             .brightnessUp, .brightnessDown, .mediaPlayPause, .mediaNext,
             .mediaPrevious, .lockScreen:
            return true
        case .missionControl, .appExpose, .showDesktop, .previousApp,
             .startScreenSaver, .sleepDisplay, .toggleDarkMode:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .missionControl: return String(localized: "Mission Control + Spaces")
        case .appExpose: return String(localized: "Exposé de la app actual (ventanas)")
        case .showDesktop: return String(localized: "Mostrar escritorio")
        case .previousSpace: return String(localized: "Space izquierdo")
        case .nextSpace: return String(localized: "Space derecho")
        case .previousApp: return String(localized: "App anterior (salto rápido)")
        case .switchApp: return String(localized: "Cambiar de app (⌘⇥)")
        case .switchWindowSameApp: return String(localized: "Cambiar ventana de la misma app (⌘`)")
        case .nextTab: return String(localized: "Siguiente pestaña (⌃⇥)")
        case .previousTab: return String(localized: "Pestaña anterior (⌃⇧⇥)")
        case .volumeUp: return String(localized: "Subir volumen")
        case .volumeDown: return String(localized: "Bajar volumen")
        case .volumeMute: return String(localized: "Silenciar volumen (Mute)")
        case .brightnessUp: return String(localized: "Subir brillo")
        case .brightnessDown: return String(localized: "Bajar brillo")
        case .mediaPlayPause: return String(localized: "Play / Pausa")
        case .mediaNext: return String(localized: "Pista siguiente")
        case .mediaPrevious: return String(localized: "Pista anterior")
        case .startScreenSaver: return String(localized: "Iniciar salvapantallas")
        case .sleepDisplay: return String(localized: "Pantalla en reposo")
        case .lockScreen: return String(localized: "Bloquear pantalla")
        case .toggleDarkMode: return String(localized: "Alternar Modo Oscuro / Claro")
        }
    }

    var systemImage: String {
        switch self {
        case .missionControl: return "rectangle.3.group"
        case .appExpose: return "macwindow.on.rectangle"
        case .showDesktop: return "menubar.dock.rectangle"
        case .previousSpace: return "arrow.left.square"
        case .nextSpace: return "arrow.right.square"
        case .previousApp: return "arrow.triangle.2.circlepath"
        case .switchApp: return "app.badge.checkmark"
        case .switchWindowSameApp: return "macwindow.on.rectangle"
        case .nextTab: return "arrow.right.to.line"
        case .previousTab: return "arrow.left.to.line"
        case .volumeUp: return "speaker.wave.3.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .volumeMute: return "speaker.slash.fill"
        case .brightnessUp: return "sun.max.fill"
        case .brightnessDown: return "sun.min.fill"
        case .mediaPlayPause: return "playpause.fill"
        case .mediaNext: return "forward.fill"
        case .mediaPrevious: return "backward.fill"
        case .startScreenSaver: return "sparkles.tv"
        case .sleepDisplay: return "moon.zzz.fill"
        case .lockScreen: return "lock.fill"
        case .toggleDarkMode: return "circle.lefthalf.filled"
        }
    }

    static var groupedCategories: [(title: String, actions: [SystemActionKind])] {
        [
            (
                String(localized: "Ventanas y Escritorios"),
                [
                    .missionControl,
                    .appExpose,
                    .showDesktop,
                    .previousSpace,
                    .nextSpace,
                    .previousApp,
                    .switchApp,
                    .switchWindowSameApp,
                    .nextTab,
                    .previousTab
                ]
            ),
            (
                String(localized: "Audio, Brillo y Multimedia"),
                [.volumeUp, .volumeDown, .volumeMute, .brightnessUp, .brightnessDown, .mediaPlayPause, .mediaNext, .mediaPrevious]
            ),
            (
                String(localized: "Sistema y Pantalla"),
                [.startScreenSaver, .sleepDisplay, .lockScreen, .toggleDarkMode]
            )
        ]
    }
}
