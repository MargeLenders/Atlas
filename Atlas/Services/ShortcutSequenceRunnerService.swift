import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import OSLog

/// Marca eventos sintéticos generados por Atlas para que el monitor de atajos no los intercepte en bucle.
enum SyntheticEventMarker {
    static let userData: Int64 = 0x4154_4C41_5332
}

enum SequenceExecutionResult: Sendable {
    case success
    case failure(stepNumber: Int, stepSummary: String, reason: String)
}

/// Ejecuta paso a paso una `ShortcutSequence` sobre la app objetivo.
@MainActor
final class ShortcutSequenceRunnerService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "ShortcutSequenceRunner")
    private let automaticInterStepDelayMs = 140
    private var isRunning = false

    func run(
        automation: AtlasAutomation,
        settings: SequenceExecutionSettings = .default,
        systemActionService: SystemActionService,
        activateTargetApp: Bool = false
    ) async -> SequenceExecutionResult {
        let sequence = ShortcutSequence(
            id: automation.id,
            name: automation.name,
            appScope: automation.appScope,
            trigger: automation.trigger.keyCombo,
            isEnabled: automation.isEnabled,
            steps: automation.steps
        )
        return await run(
            sequence: sequence,
            settings: settings,
            systemActionService: systemActionService,
            activateTargetApp: activateTargetApp
        )
    }

    func run(
        sequence: ShortcutSequence,
        settings: SequenceExecutionSettings = .default,
        systemActionService: SystemActionService,
        activateTargetApp: Bool = false
    ) async -> SequenceExecutionResult {
        guard !isRunning else {
            logger.debug("Ya hay una secuencia ejecutándose; se omite el disparo simultáneo.")
            return .success
        }

        let needsAccessibility = sequence.steps.contains { step in
            switch step.kind {
            case .menuAction, .keystroke:
                return true
            case .systemAction(let action):
                return action.requiresAccessibilityPermission
            case .delay, .launchOrToggleApp:
                return false
            }
        }
        if needsAccessibility && !AXIsProcessTrusted() {
            return .failure(
                stepNumber: 1,
                stepSummary: sequence.name,
                reason: "Falta permiso de Accesibilidad en Configuración del Sistema."
            )
        }

        guard !sequence.steps.isEmpty else {
            return .failure(
                stepNumber: 1,
                stepSummary: sequence.name,
                reason: "La automatización no tiene pasos configurados."
            )
        }

        isRunning = true
        defer { isRunning = false }

        var explicitTargetProcessId: pid_t?
        if activateTargetApp, case .specificApp(let bundleIdentifier, let appName) = sequence.appScope {
            guard let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
                return .failure(
                    stepNumber: 1,
                    stepSummary: appName,
                    reason: "\(appName) no está abierta en este momento."
                )
            }
            runningApp.activate(options: [])
            try? await Task.sleep(for: .milliseconds(260))
            explicitTargetProcessId = runningApp.processIdentifier
        }

        let interStepDelayMs = max(0, min(settings.minimumInterStepDelayMs, 5_000))
        let menuTimeoutSeconds = max(1, min(settings.menuWaitTimeoutSeconds, 15))

        for (index, step) in sequence.steps.enumerated() {
            let stepNumber = index + 1
            let shouldIgnoreFailure = step.continueOnFailure || !settings.stopOnFirstFailure

            switch step.kind {
            case .menuAction(let menuPath):
                let resolvedProcessId = explicitTargetProcessId ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard let processId = resolvedProcessId else {
                    let reason = "No se pudo identificar la app activa."
                    if shouldIgnoreFailure {
                        logger.info("Paso \(stepNumber) omitido: \(reason)")
                    } else {
                        return .failure(
                            stepNumber: stepNumber,
                            stepSummary: step.kind.summaryText,
                            reason: reason
                        )
                    }
                    break
                }
                let result = await performMenuAction(
                    menuPath: menuPath,
                    processId: processId,
                    timeoutSeconds: menuTimeoutSeconds
                )
                if case .failure(let reason) = result {
                    if shouldIgnoreFailure {
                        logger.info("Paso \(stepNumber) omitido: \(reason)")
                    } else {
                        logger.warning("Automatización «\(sequence.name)» detenida en paso \(stepNumber): \(reason)")
                        return .failure(
                            stepNumber: stepNumber,
                            stepSummary: step.kind.summaryText,
                            reason: reason
                        )
                    }
                }

            case .keystroke(let keyCombo):
                let posted = postKeystroke(keyCombo: keyCombo)
                if !posted {
                    let reason = "No se pudo enviar el atajo \(keyCombo.displayString)."
                    if shouldIgnoreFailure {
                        logger.info("Paso \(stepNumber) omitido: \(reason)")
                    } else {
                        return .failure(
                            stepNumber: stepNumber,
                            stepSummary: step.kind.summaryText,
                            reason: reason
                        )
                    }
                }

            case .delay(let milliseconds):
                let clampedMs = max(10, min(milliseconds, 30_000))
                try? await Task.sleep(for: .milliseconds(clampedMs))

            case .systemAction(let action):
                if action == .previousApp || action == .switchApp {
                    explicitTargetProcessId = nil
                }
                await systemActionService.perform(action)

            case .launchOrToggleApp(let bundleIdentifier, _):
                explicitTargetProcessId = nil
                await systemActionService.launchOrToggleApp(bundleIdentifier: bundleIdentifier)
            }

            // Pausa automática breve entre pasos de acción para que la app actualice su estado y menús
            let hasNextStep = index + 1 < sequence.steps.count
            if hasNextStep && interStepDelayMs > 0 {
                let nextStep = sequence.steps[index + 1]
                if !isDelay(step.kind) && !isDelay(nextStep.kind) {
                    try? await Task.sleep(for: .milliseconds(interStepDelayMs))
                }
            }
        }

        return .success
    }

    private func isDelay(_ kind: SequenceStepKind) -> Bool {
        if case .delay = kind { return true }
        return false
    }

    private enum MenuStepOutcome: Sendable {
        case success
        case failure(String)
    }

    private func performMenuAction(
        menuPath: [String],
        processId: pid_t,
        timeoutSeconds: Int
    ) async -> MenuStepOutcome {
        let cleanedPath = menuPath
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard cleanedPath.count >= 2 else {
            return .failure("La ruta de menú está incompleta.")
        }

        let deadline = Date().addingTimeInterval(TimeInterval(timeoutSeconds))
        var lastFailureReason = "No se encontró el menú solicitado."

        while true {
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.executeMenuPathSynchronously(cleanedPath, processId: processId)
            }.value

            switch outcome {
            case .success:
                return .success
            case .failure(let reason):
                lastFailureReason = reason
                if Date() >= deadline {
                    return .failure(lastFailureReason)
                }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    nonisolated private static func executeMenuPathSynchronously(
        _ menuPath: [String],
        processId: pid_t
    ) -> MenuStepOutcome {
        let appElement = AXUIElementCreateApplication(processId)
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        guard let menuBar = copyAxElement(from: appElement, attribute: kAXMenuBarAttribute) else {
            return .failure("No se pudo acceder a la barra de menús de la app.")
        }

        let topLevelItems = copyAxChildren(from: menuBar)
        guard let topBarItem = findMatchingElement(named: menuPath[0], in: topLevelItems) else {
            return .failure("No se encontró el menú «\(menuPath[0])».")
        }

        var currentContainer = topBarItem

        for segmentIndex in 1..<menuPath.count {
            let segmentName = menuPath[segmentIndex]
            guard let submenu = findSubmenu(in: currentContainer) else {
                return .failure("No se pudo abrir el submenú para «\(segmentName)».")
            }

            var items = copyAxChildren(from: submenu)
            // Algunos submenús dinámicos (ej. carpetas en Outlook) se pueblan al consultarlos por primera vez
            if items.isEmpty {
                Thread.sleep(forTimeInterval: 0.06)
                items = copyAxChildren(from: submenu)
            }

            guard let matchedItem = findMatchingElement(named: segmentName, in: items) else {
                return .failure("No se encontró la opción «\(segmentName)».")
            }

            currentContainer = matchedItem
        }

        if let isEnabled = copyBoolAttribute(from: currentContainer, attribute: kAXEnabledAttribute),
           !isEnabled {
            let leafName = menuPath.last ?? "la opción"
            return .failure("«\(leafName)» está deshabilitada en este momento.")
        }

        let pressResult = AXUIElementPerformAction(currentContainer, kAXPressAction as CFString)
        if pressResult != .success {
            let leafName = menuPath.last ?? "la opción"
            return .failure("No se pudo pulsar «\(leafName)» (código \(pressResult.rawValue)).")
        }

        return .success
    }

    nonisolated private static func findSubmenu(in element: AXUIElement) -> AXUIElement? {
        let children = copyAxChildren(from: element)
        if let menu = children.first(where: { copyStringAttribute(from: $0, attribute: kAXRoleAttribute) == (kAXMenuRole as String) }) {
            return menu
        }
        return children.first
    }

    nonisolated private static func findMatchingElement(
        named targetName: String,
        in candidates: [AXUIElement]
    ) -> AXUIElement? {
        let targetTrimmed = targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetNormalized = normalizeMenuTitle(targetTrimmed)

        // 1. Coincidencia exacta
        for candidate in candidates {
            if let title = copyStringAttribute(from: candidate, attribute: kAXTitleAttribute)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               title == targetTrimmed {
                return candidate
            }
        }

        // 2. Coincidencia normalizada (sin distinguir mayúsculas, acentos ni puntos suspensivos finales)
        for candidate in candidates {
            if let title = copyStringAttribute(from: candidate, attribute: kAXTitleAttribute),
               normalizeMenuTitle(title) == targetNormalized {
                return candidate
            }
        }

        return nil
    }

    nonisolated private static func normalizeMenuTitle(_ title: String) -> String {
        var cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("…") || cleaned.hasSuffix(".") {
            cleaned.removeLast()
        }
        return cleaned
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func copyAxElement(from element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    nonisolated private static func copyAxChildren(from element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard result == .success, let children = value as? [AXUIElement] else {
            return []
        }
        return children
    }

    nonisolated private static func copyStringAttribute(from element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? String
    }

    nonisolated private static func copyBoolAttribute(from element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? Bool
    }

    func sendKeystroke(
        _ keyCombo: KeyCombo,
        activateTargetScope: AppScope? = nil
    ) async -> Bool {
        if let scope = activateTargetScope,
           case .specificApp(let bundleIdentifier, _) = scope,
           let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            runningApp.activate(options: [])
            try? await Task.sleep(for: .milliseconds(240))
        }
        return postKeystroke(keyCombo: keyCombo)
    }

    private func postKeystroke(keyCombo: KeyCombo) -> Bool {
        // privateState evita que los modificadores físicos aún pulsados del atajo disparador contaminen el evento
        let eventSource = CGEventSource(stateID: .privateState)
        let virtualKey = CGKeyCode(keyCombo.keyCode)

        guard let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: virtualKey, keyDown: false) else {
            return false
        }

        let flags = keyCombo.modifiers.cgEventFlags
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        keyUp.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)

        keyDown.post(tap: .cgSessionEventTap)
        keyUp.post(tap: .cgSessionEventTap)
        return true
    }
}
