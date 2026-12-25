import AppKit
import CoreGraphics
import Foundation
import OSLog

/// Intercepta atajos de teclado globales vía CGEventTap y dispara la secuencia que coincida con la app activa.
@MainActor
final class GlobalShortcutMonitorService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "GlobalShortcutMonitor")

    private struct RegisteredShortcutEntry {
        let sequence: ShortcutSequence
        let excludedBundleIdentifiers: Set<String>
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activeEntries: [RegisteredShortcutEntry] = []
    private var onTrigger: ((ShortcutSequence) -> Void)?
    private var swallowedLeftMouseDownTime: TimeInterval?
    private let maxSwallowMouseUpWindowSeconds: TimeInterval = 2.0

    deinit {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    var onLeftMouseDown: (() -> Bool)?
    var isKeyboardShortcutsEnabled = true
    var isPausedForRecording = false
    private(set) var isRunning = false

    func updateAutomations(_ automations: [AtlasAutomation]) {
        activeEntries = automations.compactMap { automation in
            guard automation.isEnabled,
                  let keyCombo = automation.trigger.keyCombo,
                  !automation.steps.isEmpty else {
                return nil
            }
            let sequence = ShortcutSequence(
                id: automation.id,
                name: automation.name,
                appScope: automation.appScope,
                trigger: keyCombo,
                isEnabled: automation.isEnabled,
                steps: automation.steps
            )
            return RegisteredShortcutEntry(
                sequence: sequence,
                excludedBundleIdentifiers: Set(automation.excludedApps.map(\.bundleIdentifier))
            )
        }
    }

    @discardableResult
    func start(
        automations: [AtlasAutomation],
        onTrigger: @escaping (UUID) -> Void
    ) -> Bool {
        stop()
        updateAutomations(automations)
        self.onTrigger = { matchedSequence in
            onTrigger(matchedSequence.id)
        }
        return installEventTap()
    }

    func updateSequences(_ sequences: [ShortcutSequence]) {
        activeEntries = sequences
            .filter { $0.isEnabled && $0.trigger != nil && !$0.steps.isEmpty }
            .map { RegisteredShortcutEntry(sequence: $0, excludedBundleIdentifiers: []) }
    }

    @discardableResult
    func start(
        sequences: [ShortcutSequence],
        onTrigger: @escaping (ShortcutSequence) -> Void
    ) -> Bool {
        stop()
        updateSequences(sequences)
        self.onTrigger = onTrigger
        return installEventTap()
    }

    private func installEventTap() -> Bool {

        let eventMask =
            CGEventMask(1 << CGEventType.keyDown.rawValue) |
            CGEventMask(1 << CGEventType.leftMouseDown.rawValue) |
            CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { proxy, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let monitor = Unmanaged<GlobalShortcutMonitorService>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handleTapEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            logger.warning("No se pudo crear CGEventTap. Verifica el permiso de Accesibilidad.")
            isRunning = false
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isRunning = true
        logger.info("Monitor global de secuencias de atajos activo.")
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        swallowedLeftMouseDownTime = nil
        isRunning = false
    }

    private func handleTapEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown {
            if onLeftMouseDown?() == true {
                swallowedLeftMouseDownTime = ProcessInfo.processInfo.systemUptime
                return nil
            }
            swallowedLeftMouseDownTime = nil
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseUp {
            if let downTime = swallowedLeftMouseDownTime {
                swallowedLeftMouseDownTime = nil
                if (ProcessInfo.processInfo.systemUptime - downTime) <= maxSwallowMouseUpWindowSeconds {
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // Ignorar eventos sintéticos generados por Atlas y repeticiones al mantener pulsada una tecla
        if event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData {
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return Unmanaged.passUnretained(event)
        }
        if !isKeyboardShortcutsEnabled || isPausedForRecording || activeEntries.isEmpty {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = KeyModifiers(cgEventFlags: event.flags)
        let pressedCombo = KeyCombo(keyCode: keyCode, modifiers: modifiers)

        let frontmostBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        // Prioridad: coincidencia exacta con la app en primer plano; luego secuencias de "Todas las apps" no excluidas
        let matchedEntry =
            activeEntries.first { entry in
                guard entry.sequence.trigger == pressedCombo else { return false }
                if case .specificApp(let bundleId, _) = entry.sequence.appScope {
                    return bundleId == frontmostBundleId
                }
                return false
            }
            ?? activeEntries.first { entry in
                guard entry.sequence.trigger == pressedCombo else { return false }
                if case .allApps = entry.sequence.appScope {
                    if let frontmostBundleId, entry.excludedBundleIdentifiers.contains(frontmostBundleId) {
                        return false
                    }
                    return true
                }
                return false
            }

        guard let matchedSequence = matchedEntry?.sequence else {
            return Unmanaged.passUnretained(event)
        }

        let triggerHandler = onTrigger
        Task { @MainActor in
            triggerHandler?(matchedSequence)
        }

        // Consumir el evento para que la app destino no ejecute nada adicional con ese atajo
        return nil
    }
}
