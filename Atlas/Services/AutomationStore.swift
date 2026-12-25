import Foundation
import Observation
import OSLog

/// Guarda, migra y gestiona todas las automatizaciones y ajustes de ejecución de Atlas.
@MainActor
@Observable
final class AutomationStore {
    private enum PreferenceKey {
        static let minimumInterStepDelayMs = "atlas.execution.minimumInterStepDelayMs"
        static let menuWaitTimeoutSeconds = "atlas.execution.menuWaitTimeoutSeconds"
        static let stopOnFirstFailure = "atlas.execution.stopOnFirstFailure"
        static let trackpadHapticStyle = "atlas.execution.trackpadHapticStyle"
    }

    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "AutomationStore")
    private let atlasFolderUrl: URL
    private let storageUrl: URL

    private let isPreview: Bool
    private var isLoadingInitialState = false

    var automations: [AtlasAutomation] = [] {
        didSet {
            if !isPreview && !isLoadingInitialState {
                persistAutomations()
            }
            onAutomationsChanged?(automations)
        }
    }

    var executionSettings: SequenceExecutionSettings {
        didSet {
            if !isPreview {
                persistExecutionSettings()
            }
        }
    }

    var onAutomationsChanged: (([AtlasAutomation]) -> Void)?

    init(
        isPreview: Bool = false,
        previewAutomations: [AtlasAutomation] = [],
        storageFolderUrl: URL? = nil
    ) {
        self.isPreview = isPreview
        if let storageFolderUrl {
            self.atlasFolderUrl = storageFolderUrl
        } else {
            let appSupportUrl = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
            self.atlasFolderUrl = appSupportUrl.appendingPathComponent("Atlas", isDirectory: true)
        }
        self.storageUrl = atlasFolderUrl.appendingPathComponent("automations.json")

        if isPreview {
            self.executionSettings = .default
            self.automations = previewAutomations
            return
        }

        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            PreferenceKey.minimumInterStepDelayMs: SequenceExecutionSettings.default.minimumInterStepDelayMs,
            PreferenceKey.menuWaitTimeoutSeconds: SequenceExecutionSettings.default.menuWaitTimeoutSeconds,
            PreferenceKey.stopOnFirstFailure: SequenceExecutionSettings.default.stopOnFirstFailure,
            PreferenceKey.trackpadHapticStyle: SequenceExecutionSettings.default.trackpadHapticStyle.rawValue
        ])

        let savedHapticRaw = defaults.string(forKey: PreferenceKey.trackpadHapticStyle) ?? ""
        let savedHapticStyle = HapticFeedbackStyle(rawValue: savedHapticRaw) ?? .subtle

        self.executionSettings = SequenceExecutionSettings(
            minimumInterStepDelayMs: defaults.integer(forKey: PreferenceKey.minimumInterStepDelayMs),
            menuWaitTimeoutSeconds: defaults.integer(forKey: PreferenceKey.menuWaitTimeoutSeconds),
            stopOnFirstFailure: defaults.bool(forKey: PreferenceKey.stopOnFirstFailure),
            trackpadHapticStyle: savedHapticStyle
        )

        loadOrMigrate()
    }

    var enabledCount: Int {
        automations.filter { $0.isEnabled && $0.isRunnable }.count
    }

    func count(for category: AutomationTriggerCategory) -> Int {
        automations.filter { $0.trigger.category == category }.count
    }

    var uniqueAppsCount: Int {
        Set(automations.compactMap(\.appScope.bundleIdentifier)).count
    }

    @discardableResult
    func addAutomation(
        triggerCategory: AutomationTriggerCategory,
        appScope: AppScope
    ) -> AtlasAutomation {
        let defaultName: String
        switch triggerCategory {
        case .keyboard: defaultName = String(localized: "Nueva automatización")
        case .gesture: defaultName = String(localized: "Nuevo gesto")
        case .corner: defaultName = String(localized: "Nueva esquina")
        }

        let newAutomation = AtlasAutomation(
            name: defaultName,
            appScope: appScope,
            trigger: .defaultTrigger(for: triggerCategory),
            isEnabled: true,
            steps: []
        )
        automations.append(newAutomation)
        return newAutomation
    }

    @discardableResult
    func addAutomation(
        from template: AutomationTemplate,
        appScope: AppScope? = nil
    ) -> AtlasAutomation {
        let newAutomation = template.makeAutomation(overrideAppScope: appScope)
        automations.append(newAutomation)
        return newAutomation
    }

    @discardableResult
    func duplicateAutomation(
        id: UUID,
        targetAppScope: AppScope? = nil
    ) -> AtlasAutomation? {
        guard let original = automations.first(where: { $0.id == id }) else {
            return nil
        }
        var copy = original
        copy.id = UUID()
        if let targetAppScope, targetAppScope != original.appScope {
            copy.appScope = targetAppScope
            copy.name = original.name
            if case .specificApp = targetAppScope {
                copy.excludedApps = []
            }
        } else {
            copy.name = "\(original.name) (copia)"
            if case .keyboard = copy.trigger {
                copy.trigger = .keyboard(keyCombo: nil)
            }
        }
        copy.steps = original.steps.map { step in
            var stepCopy = step
            stepCopy.id = UUID()
            return stepCopy
        }
        automations.append(copy)
        return copy
    }

    func deleteAutomation(id: UUID) {
        automations.removeAll { $0.id == id }
    }

    func replaceAutomations(with newAutomations: [AtlasAutomation]) {
        automations = newAutomations
    }

    func matchingAutomation(
        for gesture: TrackpadGestureKind,
        modifiers: KeyModifiers = [],
        frontmostBundleIdentifier: String?
    ) -> AtlasAutomation? {
        let enabledMatches = automations.filter {
            $0.isEnabled
                && !$0.steps.isEmpty
                && $0.trigger.trackpadGestureKind == gesture
                && $0.trigger.trackpadModifiers == modifiers
        }

        if let specificMatch = enabledMatches.first(where: { automation in
            if case .specificApp(let bundleId, _) = automation.appScope {
                return bundleId == frontmostBundleIdentifier
            }
            return false
        }) {
            return specificMatch
        }

        return enabledMatches.first { automation in
            if case .allApps = automation.appScope {
                return !automation.isExcluded(bundleIdentifier: frontmostBundleIdentifier)
            }
            return false
        }
    }

    func conflictingAutomation(for automation: AtlasAutomation) -> AtlasAutomation? {
        guard automation.isEnabled, automation.trigger.isConfigured else {
            return nil
        }

        return automations.first { candidate in
            guard candidate.id != automation.id,
                  candidate.isEnabled,
                  candidate.trigger == automation.trigger else {
                return false
            }

            switch (candidate.appScope, automation.appScope) {
            case (.allApps, .allApps):
                return true
            case (.allApps, .specificApp(let bundleId, _)):
                return !candidate.isExcluded(bundleIdentifier: bundleId)
            case (.specificApp(let bundleId, _), .allApps):
                return !automation.isExcluded(bundleIdentifier: bundleId)
            case (.specificApp(let lhsBundle, _), .specificApp(let rhsBundle, _)):
                return lhsBundle == rhsBundle
            }
        }
    }

    func exportBackupData(isAtlasActive: Bool) throws -> Data {
        let payload = AtlasUnifiedBackupPayload(
            version: 3,
            exportedAt: Date(),
            isAtlasActive: isAtlasActive,
            executionSettings: executionSettings,
            automations: automations
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    /// Decodifica tanto backups unificados v3 como backups heredados v1/v2.
    func decodeBackupData(_ data: Data) throws -> AtlasUnifiedBackupPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if Self.looksLikeUnifiedBackup(data) {
            return try decoder.decode(AtlasUnifiedBackupPayload.self, from: data)
        }

        if let unified = try? decoder.decode(AtlasUnifiedBackupPayload.self, from: data) {
            return unified
        }

        let legacy = try decoder.decode(AtlasBackupPayload.self, from: data)
        let migrated = Self.migrateLegacy(
            sequences: legacy.sequences,
            trackpadRules: legacy.trackpadRules ?? []
        )
        return AtlasUnifiedBackupPayload(
            version: 3,
            exportedAt: legacy.exportedAt,
            isAtlasActive: legacy.isTrackpadGestureEnabled || legacy.isShortcutMonitorEnabled,
            executionSettings: executionSettings,
            automations: migrated
        )
    }

    private static func looksLikeUnifiedBackup(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        if let version = object["version"] as? Int, version >= 3 {
            return true
        }
        return object["automations"] != nil
    }

    /// Guarda una copia de seguridad automática local antes de restaurar un archivo externo.
    @discardableResult
    func saveAutomaticSafetyBackup(isAtlasActive: Bool) -> URL? {
        do {
            let backupsFolderUrl = atlasFolderUrl.appendingPathComponent("Backups", isDirectory: true)
            try FileManager.default.createDirectory(at: backupsFolderUrl, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let fileUrl = backupsFolderUrl.appendingPathComponent("pre-restore-\(formatter.string(from: Date())).json")

            let data = try exportBackupData(isAtlasActive: isAtlasActive)
            try data.write(to: fileUrl, options: [.atomic])
            logger.info("Copia de seguridad automática guardada en \(fileUrl.lastPathComponent)")
            return fileUrl
        } catch {
            logger.error("No se pudo guardar la copia automática previa: \(error.localizedDescription)")
            return nil
        }
    }

    private func loadOrMigrate() {
        if FileManager.default.fileExists(atPath: storageUrl.path) {
            do {
                let data = try Data(contentsOf: storageUrl)
                let decoded = try JSONDecoder().decode([AtlasAutomation].self, from: data)
                isLoadingInitialState = true
                self.automations = decoded
                isLoadingInitialState = false
                return
            } catch {
                logger.error("No se pudieron cargar las automatizaciones guardadas: \(error.localizedDescription)")
                backupCorruptedAutomationsFile()
            }
        }

        let legacySequencesUrl = atlasFolderUrl.appendingPathComponent("shortcut-sequences.json")
        let legacyTrackpadUrl = atlasFolderUrl.appendingPathComponent("trackpad-gestures.json")

        let legacySequences: [ShortcutSequence] = loadLegacyFile(at: legacySequencesUrl) ?? []
        let legacyRules: [TrackpadGestureRule] = loadLegacyFile(at: legacyTrackpadUrl) ?? []

        if !legacySequences.isEmpty || !legacyRules.isEmpty {
            let migrated = Self.migrateLegacy(sequences: legacySequences, trackpadRules: legacyRules)
            self.automations = migrated
            logger.info("Migradas \(migrated.count) automatizaciones desde el formato anterior.")
        } else {
            self.automations = [.defaultMissionControlAutomation()]
        }
    }

    private func backupCorruptedAutomationsFile() {
        do {
            let backupsFolderUrl = atlasFolderUrl.appendingPathComponent("Backups", isDirectory: true)
            try FileManager.default.createDirectory(at: backupsFolderUrl, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let backupUrl = backupsFolderUrl.appendingPathComponent("corrupted-automations-\(formatter.string(from: Date())).json")

            if FileManager.default.fileExists(atPath: backupUrl.path) {
                try FileManager.default.removeItem(at: backupUrl)
            }
            try FileManager.default.copyItem(at: storageUrl, to: backupUrl)
            logger.warning("Se respaldó automations.json dañado en \(backupUrl.lastPathComponent)")
        } catch {
            logger.error("No se pudo respaldar automations.json dañado: \(error.localizedDescription)")
        }
    }

    private func loadLegacyFile<T: Decodable>(at url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            logger.warning("No se pudo leer el archivo heredado \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    private static func migrateLegacy(
        sequences: [ShortcutSequence],
        trackpadRules: [TrackpadGestureRule]
    ) -> [AtlasAutomation] {
        var result: [AtlasAutomation] = []
        let sequencesById = Dictionary(uniqueKeysWithValues: sequences.map { ($0.id, $0) })

        for sequence in sequences {
            result.append(
                AtlasAutomation(
                    id: sequence.id,
                    name: sequence.name,
                    appScope: sequence.appScope,
                    trigger: .keyboard(keyCombo: sequence.trigger),
                    isEnabled: sequence.isEnabled,
                    steps: sequence.steps
                )
            )
        }

        for rule in trackpadRules {
            let steps: [SequenceStep]
            switch rule.action {
            case .missionControl:
                steps = [SequenceStep(kind: .systemAction(action: .missionControl))]
            case .systemAction(let action):
                steps = [SequenceStep(kind: .systemAction(action: action))]
            case .launchOrToggleApp(let bundleId, let appName):
                steps = [SequenceStep(kind: .launchOrToggleApp(bundleIdentifier: bundleId, appName: appName))]
            case .keystroke(let keyCombo):
                steps = [SequenceStep(kind: .keystroke(keyCombo: keyCombo))]
            case .runSequence(let sequenceId):
                if let linked = sequencesById[sequenceId] {
                    steps = linked.steps.map { step in
                        var copy = step
                        copy.id = UUID()
                        return copy
                    }
                } else {
                    steps = []
                }
            }

            result.append(
                AtlasAutomation(
                    id: rule.id,
                    name: rule.name,
                    appScope: rule.appScope,
                    trigger: .fromTrackpadGesture(rule.gesture),
                    isEnabled: rule.isEnabled,
                    steps: steps
                )
            )
        }

        return result
    }

    private func persistAutomations() {
        do {
            try FileManager.default.createDirectory(at: atlasFolderUrl, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(automations)
            try data.write(to: storageUrl, options: [.atomic])
        } catch {
            logger.error("No se pudieron guardar las automatizaciones: \(error.localizedDescription)")
        }
    }

    private func persistExecutionSettings() {
        let defaults = UserDefaults.standard
        defaults.set(executionSettings.minimumInterStepDelayMs, forKey: PreferenceKey.minimumInterStepDelayMs)
        defaults.set(executionSettings.menuWaitTimeoutSeconds, forKey: PreferenceKey.menuWaitTimeoutSeconds)
        defaults.set(executionSettings.stopOnFirstFailure, forKey: PreferenceKey.stopOnFirstFailure)
        defaults.set(executionSettings.trackpadHapticStyle.rawValue, forKey: PreferenceKey.trackpadHapticStyle)
    }
}
