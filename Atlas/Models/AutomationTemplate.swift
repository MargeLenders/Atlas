import Carbon.HIToolbox
import Foundation

/// Categoría visual para agrupar plantillas base de automatizaciones.
enum AutomationTemplateCategory: String, CaseIterable, Identifiable, Sendable {
    case windowsAndSpaces
    case mediaAndSystem
    case tabsAndNavigation

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .windowsAndSpaces: return String(localized: "Ventanas y Spaces")
        case .mediaAndSystem: return String(localized: "Multimedia y sistema")
        case .tabsAndNavigation: return String(localized: "Pestañas y navegación")
        }
    }

    var systemImage: String {
        switch self {
        case .windowsAndSpaces: return "rectangle.3.group"
        case .mediaAndSystem: return "slider.horizontal.3"
        case .tabsAndNavigation: return "macwindow"
        }
    }
}

/// Plantilla lista para usar que crea una `AtlasAutomation` preconfigurada.
struct AutomationTemplate: Identifiable, Hashable, Sendable {
    let id: String
    let category: AutomationTemplateCategory
    let name: String
    let subtitle: String
    let trigger: AutomationTrigger
    let defaultAppScope: AppScope
    let steps: [SequenceStep]

    var localizedName: String {
        String(localized: String.LocalizationValue(name))
    }

    var localizedSubtitle: String {
        String(localized: String.LocalizationValue(subtitle))
    }

    func makeAutomation(overrideAppScope: AppScope? = nil) -> AtlasAutomation {
        AtlasAutomation(
            name: localizedName,
            appScope: overrideAppScope ?? defaultAppScope,
            trigger: trigger,
            isEnabled: true,
            steps: steps.map { step in
                var copy = step
                copy.id = UUID()
                return copy
            }
        )
    }

    static let catalog: [AutomationTemplate] = [
        // MARK: Ventanas y Spaces
        AutomationTemplate(
            id: "mission-control-spaces",
            category: .windowsAndSpaces,
            name: "Mission Control + Escritorios",
            subtitle: "Abre Mission Control con la barra superior de Spaces siempre desplegada.",
            trigger: .gesture(gesture: .fourFingerSwipeUp),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .missionControl))
            ]
        ),
        AutomationTemplate(
            id: "app-expose-4-down",
            category: .windowsAndSpaces,
            name: "Exposé de la app actual",
            subtitle: "Muestra todas las ventanas abiertas de la app activa.",
            trigger: .gesture(gesture: .fourFingerSwipeDown),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .appExpose))
            ]
        ),
        AutomationTemplate(
            id: "previous-app-corner",
            category: .windowsAndSpaces,
            name: "Alternar con app anterior",
            subtitle: "Salta rápido entre las dos últimas apps usadas con un toque en esquina.",
            trigger: .corner(corner: .topLeft, action: .tap),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .previousApp))
            ]
        ),
        AutomationTemplate(
            id: "show-desktop-pinch",
            category: .windowsAndSpaces,
            name: "Mostrar escritorio",
            subtitle: "Aparta todas las ventanas para ver el escritorio al instante.",
            trigger: .gesture(gesture: .fiveFingerPinchOut),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .showDesktop))
            ]
        ),
        AutomationTemplate(
            id: "next-space-tiptap",
            category: .windowsAndSpaces,
            name: "Ir al Space derecho",
            subtitle: "Cambia al escritorio siguiente usando TipTap derecho.",
            trigger: .gesture(gesture: .tipTapTwoFingersRight),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .nextSpace))
            ]
        ),
        AutomationTemplate(
            id: "previous-space-tiptap",
            category: .windowsAndSpaces,
            name: "Ir al Space izquierdo",
            subtitle: "Cambia al escritorio anterior usando TipTap izquierdo.",
            trigger: .gesture(gesture: .tipTapTwoFingersLeft),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .previousSpace))
            ]
        ),

        // MARK: Multimedia y sistema
        AutomationTemplate(
            id: "play-pause-3-tap",
            category: .mediaAndSystem,
            name: "Play / Pausa multimedia",
            subtitle: "Pausa o reanuda música y vídeo con un tap de 3 dedos.",
            trigger: .gesture(gesture: .threeFingerTap),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .mediaPlayPause))
            ]
        ),
        AutomationTemplate(
            id: "mute-corner-top-right",
            category: .mediaAndSystem,
            name: "Silenciar volumen (Mute)",
            subtitle: "Silencia o activa el audio con un toque en la esquina superior derecha.",
            trigger: .corner(corner: .topRight, action: .tap),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .volumeMute))
            ]
        ),
        AutomationTemplate(
            id: "toggle-dark-mode",
            category: .mediaAndSystem,
            name: "Alternar Modo Oscuro / Claro",
            subtitle: "Cambia la apariencia de macOS al instante.",
            trigger: .gesture(gesture: .fourFingerDoubleTap),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .toggleDarkMode))
            ]
        ),
        AutomationTemplate(
            id: "lock-screen-corner",
            category: .mediaAndSystem,
            name: "Bloquear pantalla",
            subtitle: "Bloquea el Mac con un click físico en la esquina inferior derecha.",
            trigger: .corner(corner: .bottomRight, action: .click),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(kind: .systemAction(action: .lockScreen))
            ]
        ),

        // MARK: Pestañas y navegación
        AutomationTemplate(
            id: "next-tab-tiptap",
            category: .tabsAndNavigation,
            name: "Pestaña siguiente",
            subtitle: "Envía ⌃⇥ para avanzar a la siguiente pestaña en navegadores y editores.",
            trigger: .gesture(gesture: .tipTapOneFingerRight),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(
                    kind: .keystroke(
                        keyCombo: KeyCombo(keyCode: UInt16(kVK_Tab), modifiers: [.control])
                    )
                )
            ]
        ),
        AutomationTemplate(
            id: "previous-tab-tiptap",
            category: .tabsAndNavigation,
            name: "Pestaña anterior",
            subtitle: "Envía ⌃⇧⇥ para volver a la pestaña anterior.",
            trigger: .gesture(gesture: .tipTapOneFingerLeft),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(
                    kind: .keystroke(
                        keyCombo: KeyCombo(keyCode: UInt16(kVK_Tab), modifiers: [.control, .shift])
                    )
                )
            ]
        ),
        AutomationTemplate(
            id: "close-tab-3-double-tap",
            category: .tabsAndNavigation,
            name: "Cerrar pestaña actual",
            subtitle: "Envía ⌘W con doble tap de 3 dedos.",
            trigger: .gesture(gesture: .threeFingerDoubleTap),
            defaultAppScope: .allApps,
            steps: [
                SequenceStep(
                    kind: .keystroke(
                        keyCombo: KeyCombo(keyCode: UInt16(kVK_ANSI_W), modifiers: [.command])
                    )
                )
            ]
        )
    ]
}
