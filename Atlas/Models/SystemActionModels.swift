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

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .missionControl: return "Mission Control + Mostrar Spaces"
        case .appExpose: return "Exposé de la app actual (ventanas)"
        case .showDesktop: return "Mostrar escritorio"
        case .previousSpace: return "Space izquierdo"
        case .nextSpace: return "Space derecho"
        case .previousApp: return "App anterior (salto rápido)"
        case .volumeUp: return "Subir volumen"
        case .volumeDown: return "Bajar volumen"
        case .volumeMute: return "Silenciar volumen (Mute)"
        case .brightnessUp: return "Subir brillo"
        case .brightnessDown: return "Bajar brillo"
        case .mediaPlayPause: return "Play / Pausa"
        case .mediaNext: return "Pista siguiente"
        case .mediaPrevious: return "Pista anterior"
        case .startScreenSaver: return "Iniciar salvapantallas"
        case .sleepDisplay: return "Pantalla en reposo"
        case .lockScreen: return "Bloquear pantalla"
        case .toggleDarkMode: return "Alternar Modo Oscuro / Claro"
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
                "Ventanas y Escritorios",
                [.missionControl, .appExpose, .showDesktop, .previousSpace, .nextSpace, .previousApp]
            ),
            (
                "Audio, Brillo y Multimedia",
                [.volumeUp, .volumeDown, .volumeMute, .brightnessUp, .brightnessDown, .mediaPlayPause, .mediaNext, .mediaPrevious]
            ),
            (
                "Sistema y Pantalla",
                [.startScreenSaver, .sleepDisplay, .lockScreen, .toggleDarkMode]
            )
        ]
    }
}
