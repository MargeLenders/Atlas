import Foundation
import Testing
@testable import Atlas

@MainActor
struct AtlasAutomationTests {

    // MARK: - 1. Backups y migración JSON

    @Test("Exportar y restaurar respaldo v3 conserva automatizaciones y ajustes")
    func unifiedBackupRoundTrip() throws {
        let outlookScope = AppScope.specificApp(
            bundleIdentifier: "com.microsoft.Outlook",
            appName: "Microsoft Outlook"
        )
        let originalAutomation = AtlasAutomation(
            name: "Marcar leídos y mover",
            appScope: outlookScope,
            trigger: .keyboard(keyCombo: KeyCombo(keyCode: 1, modifiers: [.option, .command])),
            isEnabled: true,
            steps: [
                SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Marcar todos como leídos"])),
                SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Mover", "Seguridad"]))
            ]
        )

        let store = AutomationStore(isPreview: true, previewAutomations: [originalAutomation])
        store.executionSettings = SequenceExecutionSettings(
            minimumInterStepDelayMs: 200,
            menuWaitTimeoutSeconds: 5,
            stopOnFirstFailure: false
        )

        let data = try store.exportBackupData(isAtlasActive: true)
        let decoded = try store.decodeBackupData(data)

        #expect(decoded.version == 3)
        #expect(decoded.isAtlasActive == true)
        #expect(decoded.executionSettings.minimumInterStepDelayMs == 200)
        #expect(decoded.executionSettings.menuWaitTimeoutSeconds == 5)
        #expect(decoded.executionSettings.stopOnFirstFailure == false)
        #expect(decoded.automations.count == 1)
        #expect(decoded.automations.first?.name == "Marcar leídos y mover")
        #expect(decoded.automations.first?.steps.count == 2)
    }

    @Test("Migrar respaldo heredado v2 convierte secuencias, gestos, esquinas y secuencias vinculadas")
    func legacyBackupMigration() throws {
        let linkedSequenceId = UUID()
        let legacySequence = ShortcutSequence(
            id: linkedSequenceId,
            name: "Secuencia Outlook",
            appScope: .specificApp(bundleIdentifier: "com.microsoft.Outlook", appName: "Microsoft Outlook"),
            trigger: KeyCombo(keyCode: 0, modifiers: [.command, .option]),
            isEnabled: true,
            steps: [
                SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Archivar"]))
            ]
        )
        let legacyMissionControlRule = TrackpadGestureRule(
            name: "Mission Control",
            appScope: .allApps,
            gesture: .fourFingerSwipeUp,
            action: .missionControl,
            isEnabled: true
        )
        let legacyCornerRule = TrackpadGestureRule(
            name: "Esquina bloqueo",
            appScope: .allApps,
            gesture: .cornerClickTopRight,
            action: .systemAction(action: .lockScreen),
            isEnabled: true
        )
        let legacyLinkedRule = TrackpadGestureRule(
            name: "Gesto con secuencia",
            appScope: .allApps,
            gesture: .tipTapTwoFingersRight,
            action: .runSequence(sequenceId: linkedSequenceId),
            isEnabled: true
        )

        let legacyPayload = AtlasBackupPayload(
            version: 2,
            exportedAt: Date(),
            isTrackpadGestureEnabled: true,
            isShortcutMonitorEnabled: true,
            sequences: [legacySequence],
            trackpadRules: [legacyMissionControlRule, legacyCornerRule, legacyLinkedRule]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(legacyPayload)

        let store = AutomationStore(isPreview: true)
        let migrated = try store.decodeBackupData(data)

        #expect(migrated.automations.count == 4)

        let cornerAutomation = migrated.automations.first { $0.name == "Esquina bloqueo" }
        #expect(cornerAutomation?.trigger == .corner(corner: .topRight, action: .click))
        #expect(cornerAutomation?.steps.count == 1)

        let linkedAutomation = migrated.automations.first { $0.name == "Gesto con secuencia" }
        #expect(linkedAutomation?.trigger == .gesture(gesture: .tipTapTwoFingersRight))
        #expect(linkedAutomation?.steps.count == 1)
        if case .menuAction(let path)? = linkedAutomation?.steps.first?.kind {
            #expect(path == ["Mensaje", "Archivar"])
        } else {
            Issue.record("La secuencia vinculada debería conservar su paso de menú al migrar")
        }
    }

    // MARK: - 2. Detección de conflictos

    @Test("Detecta conflictos entre app específica y Todas las apps, pero no entre apps distintas ni desactivadas")
    func conflictDetectionRules() {
        let combo = KeyCombo(keyCode: 1, modifiers: [.option, .command])
        let outlookScope = AppScope.specificApp(bundleIdentifier: "com.microsoft.Outlook", appName: "Outlook")
        let safariScope = AppScope.specificApp(bundleIdentifier: "com.apple.Safari", appName: "Safari")

        let globalRule = AtlasAutomation(
            name: "Global",
            appScope: .allApps,
            trigger: .keyboard(keyCombo: combo),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let outlookRule = AtlasAutomation(
            name: "Outlook",
            appScope: outlookScope,
            trigger: .keyboard(keyCombo: combo),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let safariRule = AtlasAutomation(
            name: "Safari",
            appScope: safariScope,
            trigger: .keyboard(keyCombo: combo),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let disabledOutlookRule = AtlasAutomation(
            name: "Outlook desactivada",
            appScope: outlookScope,
            trigger: .keyboard(keyCombo: combo),
            isEnabled: false,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )

        // Global vs específica -> conflicto
        let overlapStore = AutomationStore(isPreview: true, previewAutomations: [globalRule, outlookRule])
        #expect(overlapStore.conflictingAutomation(for: outlookRule)?.id == globalRule.id)

        // Dos apps distintas -> sin conflicto
        let separateAppsStore = AutomationStore(isPreview: true, previewAutomations: [outlookRule, safariRule])
        #expect(separateAppsStore.conflictingAutomation(for: outlookRule) == nil)

        // Regla desactivada -> sin conflicto
        let disabledStore = AutomationStore(isPreview: true, previewAutomations: [outlookRule, disabledOutlookRule])
        #expect(disabledStore.conflictingAutomation(for: outlookRule) == nil)
        #expect(disabledStore.conflictingAutomation(for: disabledOutlookRule) == nil)
    }

    // MARK: - 3. Prioridad al disparar

    @Test("La automatización específica de la app activa tiene prioridad sobre Todas las apps")
    func matchingPriorityForFrontmostApp() {
        let outlookBundleId = "com.microsoft.Outlook"
        let globalRule = AtlasAutomation(
            name: "Global 4 dedos",
            appScope: .allApps,
            trigger: .gesture(gesture: .fourFingerSwipeUp),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .missionControl))]
        )
        let outlookRule = AtlasAutomation(
            name: "Outlook 4 dedos",
            appScope: .specificApp(bundleIdentifier: outlookBundleId, appName: "Outlook"),
            trigger: .gesture(gesture: .fourFingerSwipeUp),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .appExpose))]
        )
        let emptyStepsRule = AtlasAutomation(
            name: "Sin pasos",
            appScope: .specificApp(bundleIdentifier: "com.apple.Safari", appName: "Safari"),
            trigger: .gesture(gesture: .fourFingerSwipeUp),
            isEnabled: true,
            steps: []
        )

        let store = AutomationStore(isPreview: true, previewAutomations: [globalRule, outlookRule, emptyStepsRule])

        let outlookMatch = store.matchingAutomation(
            for: .fourFingerSwipeUp,
            frontmostBundleIdentifier: outlookBundleId
        )
        #expect(outlookMatch?.id == outlookRule.id)

        let finderMatch = store.matchingAutomation(
            for: .fourFingerSwipeUp,
            frontmostBundleIdentifier: "com.apple.finder"
        )
        #expect(finderMatch?.id == globalRule.id)

        // Safari tiene una regla sin pasos, así que cae a la regla global válida
        let safariMatch = store.matchingAutomation(
            for: .fourFingerSwipeUp,
            frontmostBundleIdentifier: "com.apple.Safari"
        )
        #expect(safariMatch?.id == globalRule.id)
    }

    // MARK: - 4. Selector visual de gestos y esquinas

    @Test("Todos los gestos multitouch hacen ida y vuelta exacta en el selector visual")
    func visualGestureRoundTrip() {
        let nonCornerGestures = TrackpadGestureKind.allCases.filter { !$0.isCornerGesture }
        #expect(!nonCornerGestures.isEmpty)

        for gesture in nonCornerGestures {
            let visual = gesture.visualComponents
            let reconstructed = TrackpadGestureKind.fromVisual(
                family: visual.family,
                fingerCount: visual.fingerCount,
                direction: visual.direction
            )
            #expect(reconstructed == gesture)
        }
    }

    @Test("Todas las esquinas físicas del trackpad se convierten correctamente en disparadores de Esquina")
    func cornerTriggerRoundTrip() {
        let cornerGestures = TrackpadGestureKind.allCases.filter(\.isCornerGesture)
        #expect(cornerGestures.count == 8)

        for gesture in cornerGestures {
            let trigger = AutomationTrigger.fromTrackpadGesture(gesture)
            #expect(trigger.category == .corner)
            #expect(trigger.trackpadGestureKind == gesture)
        }
    }

    @Test("Aviso de conflicto con gestos nativos de macOS")
    func macOSSystemConflictWarnings() {
        #expect(TrackpadGestureKind.fourFingerSwipeUp.macOSSystemConflictWarning != nil)
        #expect(TrackpadGestureKind.threeFingerSwipeLeft.macOSSystemConflictWarning != nil)
        #expect(TrackpadGestureKind.tipTapTwoFingersRight.macOSSystemConflictWarning == nil)
        #expect(TrackpadGestureKind.cornerClickTopRight.macOSSystemConflictWarning == nil)
    }
}
