import AppKit
import Observation
import SwiftUI

@main
struct AtlasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = AtlasMenuBarController()

    var body: some Scene {
        MenuBarExtra("Atlas", systemImage: controller.menuBarIconName) {
            Text(controller.statusSummary)

            Divider()

            Button("Ejecutar ahora") {
                controller.triggerNow()
            }

            Button(controller.isMonitoring ? "Pausar gesto de 4 dedos" : "Activar gesto de 4 dedos") {
                controller.toggleMonitoring()
            }
            .disabled(!controller.isTrackpadAvailable)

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
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Oculta el ícono del Dock para vivir solo en la barra de menús
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@MainActor
@Observable
final class AtlasMenuBarController {
    private let missionControlLauncherService = MissionControlLauncherService()
    private let trackpadMonitor: TrackpadGestureMonitoring = MultitouchFourFingerSwipeMonitor()
    private var wakeObserver: NSObjectProtocol?

    private(set) var isMonitoring = false
    private(set) var isTrackpadAvailable = false
    private(set) var hasAccessibilityPermission = false

    var menuBarIconName: String {
        isMonitoring ? "rectangle.3.group" : "rectangle.3.group.fill"
    }

    var statusSummary: String {
        if !isTrackpadAvailable {
            return "Trackpad multitouch no disponible"
        }
        return isMonitoring
            ? "Activo: swipe de 4 dedos ↑"
            : "Pausado"
    }

    init() {
        isTrackpadAvailable = trackpadMonitor.isAvailable
        hasAccessibilityPermission = missionControlLauncherService.ensureAccessibilityPermission()
        startMonitoringIfPossible()
        observeSystemWake()
    }

    func triggerNow() {
        hasAccessibilityPermission = missionControlLauncherService.isAccessibilityGranted
        Task { @MainActor in
            await missionControlLauncherService.runSequence()
        }
    }

    func toggleMonitoring() {
        if isMonitoring {
            trackpadMonitor.stopMonitoring()
            isMonitoring = false
        } else {
            startMonitoringIfPossible()
        }
    }

    func openAccessibilitySettings() {
        missionControlLauncherService.openAccessibilitySettings()
    }

    func quitApp() {
        trackpadMonitor.stopMonitoring()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        NSApp.terminate(nil)
    }

    private func startMonitoringIfPossible() {
        let started = trackpadMonitor.startMonitoring { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hasAccessibilityPermission = self.missionControlLauncherService.isAccessibilityGranted
                await self.missionControlLauncherService.runSequence()
            }
        }
        isMonitoring = started
    }

    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isMonitoring else { return }
                self.startMonitoringIfPossible()
            }
        }
    }
}
