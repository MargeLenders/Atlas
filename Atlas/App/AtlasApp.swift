import AppKit
import CoreGraphics
import Observation
import ServiceManagement
import SwiftUI

@main
struct AtlasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = AtlasMenuBarController()

    var body: some Scene {
        MenuBarExtra(
            "Atlas",
            systemImage: controller.menuBarIconName,
            isInserted: Binding(
                get: { controller.isMenuBarIconVisible },
                set: { controller.setMenuBarIconVisible($0) }
            )
        ) {
            Text(controller.statusSummary)

            Divider()

            Button("Abrir Atlas…") {
                controller.openSettingsWindow()
            }
            .keyboardShortcut(",")

            Button(controller.isAtlasActive ? "Pausar Atlas" : "Activar Atlas") {
                controller.toggleAtlasActive()
            }

            if !controller.hasAccessibilityPermission {
                Divider()
                Button("Abrir permiso de Accesibilidad…") {
                    controller.openAccessibilitySettings()
                }
            }

            Divider()

            Button("Salir de Atlas") {
                controller.quitApp()
            }
            .keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var onReopen: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Oculta el ícono del Dock para vivir solo en la barra de menús
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            Self.onReopen?()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@MainActor
@Observable
final class AtlasMenuBarController {
    private enum PreferenceKey {
        static let atlasActive = "atlas.masterActive"
        static let menuBarIconVisible = "atlas.menuBarIconVisible"
    }

    private let missionControlLauncherService = MissionControlLauncherService()
    private let systemActionService: SystemActionService
    private let trackpadMonitor: TrackpadGestureMonitoring = MultitouchFourFingerSwipeMonitor()
    let automationStore: AutomationStore
    private let shortcutSequenceRunner = ShortcutSequenceRunnerService()
    private let globalShortcutMonitor = GlobalShortcutMonitorService()
    private let hapticFeedbackService = HapticFeedbackService()
    private let feedbackHudController = SequenceFeedbackHudController()
    private let settingsWindowController = ShortcutSequencesWindowController()
    private var wakeObserver: NSObjectProtocol?
    private var appActiveObserver: NSObjectProtocol?
    private var activeShortcutRecorderCount = 0

    private(set) var isAtlasActive = true
    private(set) var isMenuBarIconVisible = true
    private(set) var isTrackpadAvailable = false
    private(set) var hasAccessibilityPermission = false
    private(set) var isLaunchAtLoginEnabled = false
    private(set) var lastDetectedGesture: TrackpadGestureKind?
    private(set) var lastDetectedGestureSequenceNumber = 0

    var menuBarIconName: String {
        isAtlasActive ? "rectangle.3.group" : "rectangle.3.group.fill"
    }

    var statusSummary: String {
        let activeCount = automationStore.enabledCount
        let countLabel = activeCount == 1
            ? String(localized: "1 automatización")
            : String(localized: "\(activeCount) automatizaciones")
        return isAtlasActive
            ? String(localized: "Atlas activo · \(countLabel)")
            : String(localized: "Atlas pausado")
    }

    init(isPreview: Bool = false, previewAutomations: [AtlasAutomation] = []) {
        self.automationStore = AutomationStore(
            isPreview: isPreview,
            previewAutomations: previewAutomations
        )
        self.systemActionService = SystemActionService(
            missionControlLauncherService: missionControlLauncherService
        )

        if isPreview {
            self.isAtlasActive = true
            self.isTrackpadAvailable = true
            self.hasAccessibilityPermission = true
            self.isLaunchAtLoginEnabled = false
            self.lastDetectedGesture = .tipTapTwoFingersRight
            return
        }

        UserDefaults.standard.register(defaults: [
            PreferenceKey.atlasActive: true,
            PreferenceKey.menuBarIconVisible: true
        ])

        isMenuBarIconVisible = UserDefaults.standard.bool(forKey: PreferenceKey.menuBarIconVisible)
        AppDelegate.onReopen = { [weak self] in
            self?.openSettingsWindow()
        }

        isTrackpadAvailable = trackpadMonitor.isAvailable
        hasAccessibilityPermission = missionControlLauncherService.ensureAccessibilityPermission()
        refreshLaunchAtLoginStatus()

        automationStore.onAutomationsChanged = { [weak self] updatedAutomations in
            self?.syncMonitors(with: updatedAutomations)
        }

        globalShortcutMonitor.onLeftMouseDown = { [weak self] in
            self?.handlePotentialCornerClick() ?? false
        }

        let shouldBeActive = UserDefaults.standard.bool(forKey: PreferenceKey.atlasActive)
        setAtlasActive(shouldBeActive)
        observeSystemWake()
        observeAppActivation()
    }

    func openSettingsWindow() {
        refreshPermissions()
        refreshLaunchAtLoginStatus()
        settingsWindowController.showWindow(controller: self)
    }

    func refreshPermissions() {
        hasAccessibilityPermission = missionControlLauncherService.isAccessibilityGranted
        if isAtlasActive && hasAccessibilityPermission && !globalShortcutMonitor.isRunning {
            startShortcutMonitorIfPossible()
            syncMonitors(with: automationStore.automations)
        }
    }

    func refreshLaunchAtLoginStatus() {
        isLaunchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    @discardableResult
    func setLaunchAtLogin(enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            if enabled && SMAppService.mainApp.status == .requiresApproval {
                return String(localized: "Aprueba Atlas en Configuración del Sistema → General → Ítems de inicio.")
            }
            return nil
        } catch {
            refreshLaunchAtLoginStatus()
            return String(localized: "No se pudo cambiar el inicio automático: \(error.localizedDescription)")
        }
    }

    func setRecordingShortcut(_ isRecording: Bool) {
        if isRecording {
            activeShortcutRecorderCount += 1
        } else {
            activeShortcutRecorderCount = max(0, activeShortcutRecorderCount - 1)
        }
        globalShortcutMonitor.isPausedForRecording = activeShortcutRecorderCount > 0
    }

    func resetShortcutRecordingState() {
        activeShortcutRecorderCount = 0
        globalShortcutMonitor.isPausedForRecording = false
    }

    func setMenuBarIconVisible(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: PreferenceKey.menuBarIconVisible)
        isMenuBarIconVisible = visible
    }

    func toggleAtlasActive() {
        setAtlasActive(!isAtlasActive)
    }

    func setAtlasActive(_ active: Bool) {
        UserDefaults.standard.set(active, forKey: PreferenceKey.atlasActive)
        isAtlasActive = active

        if active {
            hasAccessibilityPermission = missionControlLauncherService.ensureAccessibilityPermission()
            startShortcutMonitorIfPossible()
            startTrackpadMonitorIfPossible()
            syncMonitors(with: automationStore.automations)
        } else {
            globalShortcutMonitor.isKeyboardShortcutsEnabled = false
            globalShortcutMonitor.stop()
            trackpadMonitor.stopMonitoring()
        }
    }

    func testHapticFeedback(style: HapticFeedbackStyle? = nil) {
        let targetStyle = style ?? automationStore.executionSettings.trackpadHapticStyle
        hapticFeedbackService.perform(style: targetStyle)
    }

    func testAutomation(_ automation: AtlasAutomation) {
        runAutomation(automation, activateTargetApp: true, showSuccessFeedback: true)
    }

    func exportBackupData() throws -> Data {
        try automationStore.exportBackupData(isAtlasActive: isAtlasActive)
    }

    func decodeBackupData(_ data: Data) throws -> AtlasUnifiedBackupPayload {
        try automationStore.decodeBackupData(data)
    }

    func applyBackup(_ payload: AtlasUnifiedBackupPayload) {
        // Guarda una copia automática local antes de sobrescribir
        automationStore.saveAutomaticSafetyBackup(isAtlasActive: isAtlasActive)
        automationStore.replaceAutomations(with: payload.automations)
        automationStore.executionSettings = payload.executionSettings
        setAtlasActive(payload.isAtlasActive)
    }

    func openAccessibilitySettings() {
        missionControlLauncherService.openAccessibilitySettings()
    }

    func openTrackpadSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Trackpad-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.trackpad"
        ]
        for rawUrl in urls {
            if let url = URL(string: rawUrl), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func quitApp() {
        trackpadMonitor.stopMonitoring()
        globalShortcutMonitor.stop()
        systemActionService.stopObserving()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
        }
        NSApp.terminate(nil)
    }

    private func syncMonitors(with automations: [AtlasAutomation]) {
        globalShortcutMonitor.updateAutomations(automations)
        let enabledGestures = Set(
            automations
                .filter { $0.isEnabled && !$0.steps.isEmpty }
                .compactMap(\.trigger.trackpadGestureKind)
        )
        trackpadMonitor.updateEnabledGestures(enabledGestures)
    }

    private func startShortcutMonitorIfPossible() {
        globalShortcutMonitor.isKeyboardShortcutsEnabled = true
        if !globalShortcutMonitor.isRunning {
            _ = globalShortcutMonitor.start(automations: automationStore.automations) { [weak self] automationId in
                guard let self,
                      let automation = self.automationStore.automations.first(where: { $0.id == automationId }) else {
                    return
                }
                self.runAutomation(automation, activateTargetApp: false, showSuccessFeedback: false)
            }
        } else {
            globalShortcutMonitor.updateAutomations(automationStore.automations)
        }
    }

    private func startTrackpadMonitorIfPossible() {
        guard isTrackpadAvailable else { return }
        _ = trackpadMonitor.startMonitoring { [weak self] detectedGesture in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.handleDetectedTrackpadGesture(detectedGesture)
            }
        }
    }

    private func currentKeyboardModifiers() -> KeyModifiers {
        KeyModifiers(cgEventFlags: CGEventSource.flagsState(.combinedSessionState))
    }

    private func handleDetectedTrackpadGesture(_ gesture: TrackpadGestureKind) async {
        lastDetectedGesture = gesture
        lastDetectedGestureSequenceNumber += 1

        guard isAtlasActive else { return }

        let frontmostBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let activeModifiers = currentKeyboardModifiers()
        guard let matchedAutomation = automationStore.matchingAutomation(
            for: gesture,
            modifiers: activeModifiers,
            frontmostBundleIdentifier: frontmostBundleId
        ) else {
            return
        }

        // Háptica desactivada temporalmente hasta revisar su integración con Force Touch
        runAutomation(matchedAutomation, activateTargetApp: false, showSuccessFeedback: false)
    }

    private func handlePotentialCornerClick() -> Bool {
        guard isAtlasActive,
              let corner = trackpadMonitor.currentSingleFingerCorner() else {
            return false
        }

        let clickGesture = corner.clickGesture
        let frontmostBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let activeModifiers = currentKeyboardModifiers()
        guard let matchedAutomation = automationStore.matchingAutomation(
            for: clickGesture,
            modifiers: activeModifiers,
            frontmostBundleIdentifier: frontmostBundleId
        ) else {
            return false
        }

        trackpadMonitor.markPhysicalClickHandled()
        lastDetectedGesture = clickGesture
        lastDetectedGestureSequenceNumber += 1

        Task { @MainActor [weak self] in
            self?.runAutomation(matchedAutomation, activateTargetApp: false, showSuccessFeedback: false)
        }
        return true
    }

    private func runAutomation(
        _ automation: AtlasAutomation,
        activateTargetApp: Bool,
        showSuccessFeedback: Bool
    ) {
        refreshPermissions()
        let currentSettings = automationStore.executionSettings

        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.shortcutSequenceRunner.run(
                automation: automation,
                settings: currentSettings,
                systemActionService: self.systemActionService,
                activateTargetApp: activateTargetApp
            )
            switch result {
            case .success:
                if showSuccessFeedback {
                    self.feedbackHudController.showSuccess(
                        title: String(localized: "Automatización completada"),
                        detail: automation.name
                    )
                }
            case .failure(let stepNumber, _, let reason):
                self.feedbackHudController.showError(
                    title: String(localized: "\(automation.name) — Paso \(stepNumber)"),
                    detail: reason
                )
            }
        }
    }

    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isAtlasActive {
                    self.startShortcutMonitorIfPossible()
                    self.startTrackpadMonitorIfPossible()
                    self.syncMonitors(with: self.automationStore.automations)
                }
            }
        }
    }

    private func observeAppActivation() {
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }
    }
}
