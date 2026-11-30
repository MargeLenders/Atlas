import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Modificadores de teclado compatibles con Codable, NSEvent y CGEvent.
struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt

    static let control = KeyModifiers(rawValue: 1 << 0)
    static let option = KeyModifiers(rawValue: 1 << 1)
    static let shift = KeyModifiers(rawValue: 1 << 2)
    static let command = KeyModifiers(rawValue: 1 << 3)

    init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    init(eventModifierFlags flags: NSEvent.ModifierFlags) {
        var result: KeyModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        self = result
    }

    init(cgEventFlags flags: CGEventFlags) {
        var result: KeyModifiers = []
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskCommand) { result.insert(.command) }
        self = result
    }

    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    var displaySymbols: String {
        var symbols = ""
        if contains(.control) { symbols += "⌃" }
        if contains(.option) { symbols += "⌥" }
        if contains(.shift) { symbols += "⇧" }
        if contains(.command) { symbols += "⌘" }
        return symbols
    }
}

/// Combinación de tecla física + modificadores.
struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    var modifiers: KeyModifiers

    var displayString: String {
        modifiers.displaySymbols + KeyCodeDisplay.label(for: keyCode)
    }

    var hasPrimaryModifier: Bool {
        modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option)
    }
}

/// App objetivo de una secuencia: una app concreta o todas las apps.
enum AppScope: Codable, Hashable, Sendable {
    case allApps
    case specificApp(bundleIdentifier: String, appName: String)

    var displayName: String {
        switch self {
        case .allApps:
            return String(localized: "Todas las apps")
        case .specificApp(_, let appName):
            return appName
        }
    }

    var bundleIdentifier: String? {
        switch self {
        case .allApps:
            return nil
        case .specificApp(let bundleIdentifier, _):
            return bundleIdentifier
        }
    }

    var groupKey: String {
        switch self {
        case .allApps:
            return "__all_apps__"
        case .specificApp(let bundleIdentifier, _):
            return bundleIdentifier
        }
    }

    func matches(frontmostBundleIdentifier: String?) -> Bool {
        switch self {
        case .allApps:
            return true
        case .specificApp(let bundleIdentifier, _):
            return frontmostBundleIdentifier == bundleIdentifier
        }
    }
}

/// Tipo de acción dentro de una secuencia.
enum SequenceStepKind: Codable, Hashable, Sendable {
    case menuAction(menuPath: [String])
    case keystroke(keyCombo: KeyCombo)
    case delay(milliseconds: Int)
    case systemAction(action: SystemActionKind)
    case launchOrToggleApp(bundleIdentifier: String, appName: String)

    var typeLabel: String {
        switch self {
        case .menuAction:
            return String(localized: "Menú")
        case .keystroke:
            return String(localized: "Teclado")
        case .delay:
            return String(localized: "Pausa")
        case .systemAction:
            return String(localized: "Sistema")
        case .launchOrToggleApp:
            return String(localized: "App")
        }
    }

    var summaryText: String {
        switch self {
        case .menuAction(let menuPath):
            let cleaned = menuPath.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return cleaned.isEmpty ? String(localized: "Sin ruta de menú") : cleaned.joined(separator: " → ")
        case .keystroke(let keyCombo):
            return keyCombo.displayString
        case .delay(let milliseconds):
            return "\(milliseconds) ms"
        case .systemAction(let action):
            return action.displayName
        case .launchOrToggleApp(_, let appName):
            return String(localized: "Abrir / Alternar \(appName)")
        }
    }
}

/// Un paso individual dentro de una secuencia de atajos.
struct SequenceStep: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var kind: SequenceStepKind
    var label: String? = nil
    var continueOnFailure: Bool = false
}

/// Paquete completo de respaldo exportable/importable de Atlas.
struct AtlasBackupPayload: Codable, Sendable {
    var version: Int = 2
    var exportedAt: Date = Date()
    var isTrackpadGestureEnabled: Bool
    var isShortcutMonitorEnabled: Bool
    var sequences: [ShortcutSequence]
    var trackpadRules: [TrackpadGestureRule]? = nil
}

/// Definición completa de una secuencia asociada a un atajo de teclado.
struct ShortcutSequence: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var appScope: AppScope
    var trigger: KeyCombo?
    var isEnabled: Bool = true
    var steps: [SequenceStep] = []
}

/// Ítem leído en vivo desde la barra de menús de una app abierta.
struct MenuBarItemInfo: Identifiable, Hashable, Sendable {
    var path: [String]
    var isEnabled: Bool

    var id: String {
        path.joined(separator: "\u{1F}")
    }

    var displayPath: String {
        path.joined(separator: " → ")
    }

    var leafTitle: String {
        path.last ?? ""
    }

    var topLevelTitle: String {
        path.first ?? ""
    }
}

/// Traduce códigos virtuales de macOS a etiquetas legibles en la UI.
enum KeyCodeDisplay {
    static func label(for keyCode: UInt16) -> String {
        if let special = specialKeyLabels[keyCode] {
            return special
        }
        if let translated = translatePrintableKey(keyCode: keyCode) {
            return translated
        }
        if let fallback = ansiFallbackLabels[keyCode] {
            return fallback
        }
        return "Key \(keyCode)"
    }

    private static func translatePrintableKey(keyCode: UInt16) -> String? {
        guard let inputSource = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayoutData = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }

        let layoutData = unsafeBitCast(rawLayoutData, to: CFData.self)
        guard let dataPointer = CFDataGetBytePtr(layoutData) else {
            return nil
        }

        let keyboardLayout = UnsafeRawPointer(dataPointer).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKeyState: UInt32 = 0
        var unicodeChars = [UniChar](repeating: 0, count: 4)
        var actualLength: Int = 0

        let status = UCKeyTranslate(
            keyboardLayout,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            unicodeChars.count,
            &actualLength,
            &unicodeChars
        )

        guard status == noErr, actualLength > 0 else {
            return nil
        }

        let text = String(utf16CodeUnits: unicodeChars, count: actualLength)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return nil
        }
        return text.uppercased()
    }

    private static let specialKeyLabels: [UInt16: String] = [
        UInt16(kVK_Return): "↩",
        UInt16(kVK_ANSI_KeypadEnter): "⌤",
        UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Space): "Espacio",
        UInt16(kVK_Delete): "⌫",
        UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓",
        UInt16(kVK_Home): "↖",
        UInt16(kVK_End): "↘",
        UInt16(kVK_PageUp): "⇞",
        UInt16(kVK_PageDown): "⇟",
        UInt16(kVK_F1): "F1",
        UInt16(kVK_F2): "F2",
        UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5",
        UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7",
        UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10",
        UInt16(kVK_F11): "F11",
        UInt16(kVK_F12): "F12"
    ]

    private static let ansiFallbackLabels: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D", UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G", UInt16(kVK_ANSI_H): "H", UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J", UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P", UInt16(kVK_ANSI_Q): "Q", UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_T): "T", UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_ANSI_0): "0", UInt16(kVK_ANSI_1): "1", UInt16(kVK_ANSI_2): "2",
        UInt16(kVK_ANSI_3): "3", UInt16(kVK_ANSI_4): "4", UInt16(kVK_ANSI_5): "5",
        UInt16(kVK_ANSI_6): "6", UInt16(kVK_ANSI_7): "7", UInt16(kVK_ANSI_8): "8",
        UInt16(kVK_ANSI_9): "9"
    ]
}
