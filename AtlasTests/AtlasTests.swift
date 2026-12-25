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

    // MARK: - 5. Compatibilidad JSON v3 -> V2 y ajustes hápticos

    @Test("Decodificar un respaldo v3 antiguo sin campos de V2 aplica valores por defecto seguros")
    func backwardCompatibilityWithV3Json() throws {
        let oldV3Json = """
        {
          "version": 3,
          "exportedAt": "2026-11-28T12:00:00Z",
          "isAtlasActive": true,
          "executionSettings": {
            "minimumInterStepDelayMs": 160,
            "menuWaitTimeoutSeconds": 4,
            "stopOnFirstFailure": true
          },
          "automations": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "name": "Mission Control antiguo",
              "appScope": { "allApps": {} },
              "trigger": { "gesture": { "gesture": "fourFingerSwipeUp" } },
              "isEnabled": true,
              "steps": [
                {
                  "id": "22222222-2222-2222-2222-222222222222",
                  "kind": { "systemAction": { "action": "missionControl" } },
                  "continueOnFailure": false
                }
              ]
            },
            {
              "id": "33333333-3333-3333-3333-333333333333",
              "name": "Esquina antigua",
              "appScope": { "allApps": {} },
              "trigger": { "corner": { "corner": "topLeft", "action": "tap" } },
              "isEnabled": true,
              "steps": []
            }
          ]
        }
        """

        let store = AutomationStore(isPreview: true)
        let decoded = try store.decodeBackupData(Data(oldV3Json.utf8))

        #expect(decoded.executionSettings.minimumInterStepDelayMs == 160)
        #expect(decoded.executionSettings.trackpadHapticStyle == .subtle)
        #expect(decoded.automations.count == 2)

        let first = decoded.automations[0]
        #expect(first.trigger == .gesture(gesture: .fourFingerSwipeUp, modifiers: []))
        #expect(first.excludedApps.isEmpty)

        let second = decoded.automations[1]
        #expect(second.trigger == .corner(corner: .topLeft, action: .tap, modifiers: []))
        #expect(second.excludedApps.isEmpty)
    }

    @Test("Exportar y restaurar respaldo V2 conserva modificadores, apps excluidas y háptica")
    func v2BackupRoundTrip() throws {
        let automation = AtlasAutomation(
            name: "Gesto con modificador",
            appScope: .allApps,
            excludedApps: [
                ExcludedApp(bundleIdentifier: "com.apple.Safari", appName: "Safari")
            ],
            trigger: .gesture(gesture: .fourFingerSwipeUp, modifiers: [.command, .option]),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )

        let store = AutomationStore(isPreview: true, previewAutomations: [automation])
        store.executionSettings = SequenceExecutionSettings(
            minimumInterStepDelayMs: 120,
            menuWaitTimeoutSeconds: 2,
            stopOnFirstFailure: true,
            trackpadHapticStyle: .firm
        )

        let data = try store.exportBackupData(isAtlasActive: true)
        let decoded = try store.decodeBackupData(data)

        #expect(decoded.executionSettings.trackpadHapticStyle == .firm)
        #expect(decoded.automations.first?.trigger == .gesture(gesture: .fourFingerSwipeUp, modifiers: [.command, .option]))
        #expect(decoded.automations.first?.excludedApps.map(\.bundleIdentifier) == ["com.apple.Safari"])
    }

    // MARK: - 6. Modificador + Gesto / Esquina

    @Test("Gestos con modificadores distintos coinciden exactamente, no chocan y limpian el aviso de macOS")
    func gestureModifiersMatchingAndConflicts() {
        let plainRule = AtlasAutomation(
            name: "Swipe normal",
            appScope: .allApps,
            trigger: .gesture(gesture: .fourFingerSwipeUp, modifiers: []),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .missionControl))]
        )
        let commandRule = AtlasAutomation(
            name: "Swipe con Command",
            appScope: .allApps,
            trigger: .gesture(gesture: .fourFingerSwipeUp, modifiers: [.command]),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let cornerWithOption = AutomationTrigger.corner(corner: .topLeft, action: .tap, modifiers: [.option])

        let store = AutomationStore(isPreview: true, previewAutomations: [plainRule, commandRule])

        // Coincidencia exacta según modificadores activos
        #expect(store.matchingAutomation(for: .fourFingerSwipeUp, modifiers: [], frontmostBundleIdentifier: "com.apple.finder")?.id == plainRule.id)
        #expect(store.matchingAutomation(for: .fourFingerSwipeUp, modifiers: [.command], frontmostBundleIdentifier: "com.apple.finder")?.id == commandRule.id)
        #expect(store.matchingAutomation(for: .fourFingerSwipeUp, modifiers: [.option], frontmostBundleIdentifier: "com.apple.finder") == nil)

        // Sin conflicto entre modificadores distintos
        #expect(store.conflictingAutomation(for: plainRule) == nil)
        #expect(store.conflictingAutomation(for: commandRule) == nil)

        // Aviso nativo de macOS solo cuando no hay modificador
        #expect(plainRule.trigger.macOSSystemConflictWarning != nil)
        #expect(commandRule.trigger.macOSSystemConflictWarning == nil)

        // Formato visual de badges con modificadores (compatible con cualquier idioma del sistema)
        #expect(commandRule.trigger.badgeText == "⌘ \(TrackpadGestureKind.fourFingerSwipeUp.pillBadgeText)")
        #expect(cornerWithOption.badgeText == "⌥ Tap ↖")
    }

    // MARK: - 7. Apps excluidas en reglas globales

    @Test("Las apps excluidas en Todas las apps se ignoran al disparar y evitan falsos conflictos")
    func excludedAppsInGlobalRules() {
        let safariBundleId = "com.apple.Safari"
        let outlookBundleId = "com.microsoft.Outlook"

        let globalExcludingSafari = AtlasAutomation(
            name: "Global excepto Safari",
            appScope: .allApps,
            excludedApps: [ExcludedApp(bundleIdentifier: safariBundleId, appName: "Safari")],
            trigger: .gesture(gesture: .threeFingerTap),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .mediaPlayPause))]
        )
        let safariSpecific = AtlasAutomation(
            name: "Safari 3 dedos",
            appScope: .specificApp(bundleIdentifier: safariBundleId, appName: "Safari"),
            trigger: .gesture(gesture: .threeFingerTap),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let outlookSpecific = AtlasAutomation(
            name: "Outlook 3 dedos",
            appScope: .specificApp(bundleIdentifier: outlookBundleId, appName: "Outlook"),
            trigger: .gesture(gesture: .threeFingerTap),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .appExpose))]
        )

        // Solo regla global: se ignora en Safari, funciona en Finder
        let globalOnlyStore = AutomationStore(isPreview: true, previewAutomations: [globalExcludingSafari])
        #expect(globalOnlyStore.matchingAutomation(for: .threeFingerTap, frontmostBundleIdentifier: safariBundleId) == nil)
        #expect(globalOnlyStore.matchingAutomation(for: .threeFingerTap, frontmostBundleIdentifier: "com.apple.finder")?.id == globalExcludingSafari.id)

        // Global (excluye Safari) + regla de Safari -> SIN conflicto
        let nonConflictingStore = AutomationStore(isPreview: true, previewAutomations: [globalExcludingSafari, safariSpecific])
        #expect(nonConflictingStore.conflictingAutomation(for: globalExcludingSafari) == nil)
        #expect(nonConflictingStore.conflictingAutomation(for: safariSpecific) == nil)

        // Global (no excluye Outlook) + regla de Outlook -> SÍ hay conflicto
        let conflictingStore = AutomationStore(isPreview: true, previewAutomations: [globalExcludingSafari, outlookSpecific])
        #expect(conflictingStore.conflictingAutomation(for: outlookSpecific)?.id == globalExcludingSafari.id)
    }

    // MARK: - 8. Plantillas base y duplicado mejorado

    @Test("Todas las plantillas base son ejecutables y generan identificadores únicos")
    func templatesCatalogIntegrity() {
        #expect(!AutomationTemplate.catalog.isEmpty)

        for template in AutomationTemplate.catalog {
            let first = template.makeAutomation()
            let second = template.makeAutomation()

            #expect(first.isRunnable)
            #expect(!first.name.isEmpty)
            #expect(first.id != second.id)
            if let firstStepId = first.steps.first?.id, let secondStepId = second.steps.first?.id {
                #expect(firstStepId != secondStepId)
            }
        }
    }

    @Test("Duplicar en la misma app y duplicar en otra app crean copias independientes")
    func duplicateSameAppAndTargetApp() {
        let original = AtlasAutomation(
            name: "Cerrar pestaña",
            appScope: .specificApp(bundleIdentifier: "com.apple.Safari", appName: "Safari"),
            trigger: .keyboard(keyCombo: KeyCombo(keyCode: 13, modifiers: [.command])),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .showDesktop))]
        )
        let store = AutomationStore(isPreview: true, previewAutomations: [original])

        // Duplicado en la misma app: limpia atajo de teclado y añade "(copia)"
        let sameAppCopy = store.duplicateAutomation(id: original.id)
        #expect(sameAppCopy != nil)
        #expect(sameAppCopy?.id != original.id)
        #expect(sameAppCopy?.name == "Cerrar pestaña (copia)")
        #expect(sameAppCopy?.trigger == .keyboard(keyCombo: nil))
        #expect(sameAppCopy?.steps.first?.id != original.steps.first?.id)

        // Duplicado hacia otra app: conserva nombre y disparador, cambia appScope
        let finderScope = AppScope.specificApp(bundleIdentifier: "com.apple.finder", appName: "Finder")
        let otherAppCopy = store.duplicateAutomation(id: original.id, targetAppScope: finderScope)
        #expect(otherAppCopy != nil)
        #expect(otherAppCopy?.id != original.id)
        #expect(otherAppCopy?.appScope == finderScope)
        #expect(otherAppCopy?.name == original.name)
        #expect(otherAppCopy?.trigger == original.trigger)
        #expect(otherAppCopy?.steps.first?.id != original.steps.first?.id)

        // Duplicar hacia la misma app limpia el atajo y añade "(copia)"
        let sameTargetCopy = store.duplicateAutomation(id: original.id, targetAppScope: original.appScope)
        #expect(sameTargetCopy?.name == "Cerrar pestaña (copia)")
        #expect(sameTargetCopy?.trigger == .keyboard(keyCombo: nil))

        // Duplicar una regla global con exclusiones hacia una app específica limpia las exclusiones
        let globalWithExclusions = AtlasAutomation(
            name: "Global con exclusión",
            appScope: .allApps,
            excludedApps: [ExcludedApp(bundleIdentifier: "com.apple.Safari", appName: "Safari")],
            trigger: .gesture(gesture: .threeFingerTap),
            isEnabled: true,
            steps: [SequenceStep(kind: .systemAction(action: .mediaPlayPause))]
        )
        store.automations.append(globalWithExclusions)
        let specificFromGlobal = store.duplicateAutomation(id: globalWithExclusions.id, targetAppScope: finderScope)
        #expect(specificFromGlobal?.excludedApps.isEmpty == true)

        // uniqueAppsCount solo cuenta apps específicas (no cuenta "Todas las apps")
        #expect(store.uniqueAppsCount == 2)
    }

    @Test("Todas las acciones del sistema están agrupadas y las de navegación existen")
    func systemActionsCatalogIntegrity() {
        let groupedActions = SystemActionKind.groupedCategories.flatMap(\.actions)
        #expect(Set(groupedActions) == Set(SystemActionKind.allCases))
        #expect(groupedActions.contains(.switchApp))
        #expect(groupedActions.contains(.switchWindowSameApp))
        #expect(groupedActions.contains(.nextTab))
        #expect(groupedActions.contains(.previousTab))

        // Las acciones que envían eventos sintéticos de teclado/media requieren Accesibilidad
        #expect(SystemActionKind.volumeMute.requiresAccessibilityPermission == true)
        #expect(SystemActionKind.nextSpace.requiresAccessibilityPermission == true)
        #expect(SystemActionKind.lockScreen.requiresAccessibilityPermission == true)
        #expect(SystemActionKind.missionControl.requiresAccessibilityPermission == false)
        #expect(SystemActionKind.sleepDisplay.requiresAccessibilityPermission == false)
    }

    // MARK: - 9. Resiliencia ante archivos dañados

    @Test("Si automations.json está dañado, se guarda una copia en Backups antes de restaurar el valor por defecto")
    func corruptedAutomationsFileIsBackedUpBeforeRecovery() throws {
        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("atlas-corrupted-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempFolder) }

        let corruptedContent = "{ esto no es json valido"
        let storageUrl = tempFolder.appendingPathComponent("automations.json")
        try Data(corruptedContent.utf8).write(to: storageUrl)

        let store = AutomationStore(storageFolderUrl: tempFolder)
        #expect(store.automations.count == 1)

        let backupsFolder = tempFolder.appendingPathComponent("Backups", isDirectory: true)
        let backupFiles = try FileManager.default.contentsOfDirectory(
            at: backupsFolder,
            includingPropertiesForKeys: nil
        )
        let corruptedBackup = backupFiles.first { $0.lastPathComponent.hasPrefix("corrupted-automations-") }
        #expect(corruptedBackup != nil)

        if let corruptedBackup {
            let savedRaw = try String(contentsOf: corruptedBackup, encoding: .utf8)
            #expect(savedRaw == corruptedContent)
        }
    }

    @Test("Un respaldo v3 corrupto devuelve el error de v3 sin confundirlo con formato v2")
    func corruptedV3BackupReportsV3Error() {
        let brokenV3Json = """
        {
          "version": 3,
          "exportedAt": "2026-12-25T12:00:00Z",
          "isAtlasActive": true,
          "executionSettings": {},
          "automations": [
            {
              "name": "Rota",
              "appScope": { "allApps": {} },
              "trigger": { "desconocido": {} }
            }
          ]
        }
        """

        let store = AutomationStore(isPreview: true)
        do {
            _ = try store.decodeBackupData(Data(brokenV3Json.utf8))
            Issue.record("Debería haber lanzado un error de decodificación")
        } catch let error as DecodingError {
            let description = String(describing: error)
            #expect(!description.contains("isTrackpadGestureEnabled"))
            #expect(description.contains("AutomationTrigger"))
        } catch {
            Issue.record("Error inesperado: \(error)")
        }
    }
}
