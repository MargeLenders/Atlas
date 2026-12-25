import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OSLog

/// Ejecuta acciones nativas del sistema (ventanas, audio, brillo, multimedia, pantalla y apps).
@MainActor
final class SystemActionService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "SystemActionService")
    private let missionControlLauncherService: MissionControlLauncherService
    private let missionControlUrl = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
    private let screenSaverUrl = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")

    private var activationObserver: NSObjectProtocol?
    private var currentFrontmostBundleId: String?
    private var previousFrontmostBundleId: String?

    init(missionControlLauncherService: MissionControlLauncherService) {
        self.missionControlLauncherService = missionControlLauncherService
        self.currentFrontmostBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        observeAppActivations()
    }

    func stopObserving() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    func perform(_ action: SystemActionKind) async {
        switch action {
        case .missionControl:
            await missionControlLauncherService.runSequence()

        case .appExpose:
            await launchMissionControlMode(argument: "2", fallbackKeyCode: UInt16(kVK_DownArrow), fallbackFlags: [.maskControl, .maskNumericPad, .maskSecondaryFn])

        case .showDesktop:
            await launchMissionControlMode(argument: "1", fallbackKeyCode: UInt16(kVK_F11), fallbackFlags: [])

        case .previousSpace:
            postKeyCombo(keyCode: UInt16(kVK_LeftArrow), flags: [.maskControl, .maskNumericPad, .maskSecondaryFn])

        case .nextSpace:
            postKeyCombo(keyCode: UInt16(kVK_RightArrow), flags: [.maskControl, .maskNumericPad, .maskSecondaryFn])

        case .previousApp:
            switchToPreviousApp()

        case .switchApp:
            postKeyCombo(keyCode: UInt16(kVK_Tab), flags: [.maskCommand])

        case .switchWindowSameApp:
            postKeyCombo(keyCode: UInt16(kVK_ANSI_Grave), flags: [.maskCommand])

        case .nextTab:
            postKeyCombo(keyCode: UInt16(kVK_Tab), flags: [.maskControl])

        case .previousTab:
            postKeyCombo(keyCode: UInt16(kVK_Tab), flags: [.maskControl, .maskShift])

        case .volumeUp:
            postSystemMediaKey(nxKeyType: 0) // NX_KEYTYPE_SOUND_UP

        case .volumeDown:
            postSystemMediaKey(nxKeyType: 1) // NX_KEYTYPE_SOUND_DOWN

        case .volumeMute:
            postSystemMediaKey(nxKeyType: 7) // NX_KEYTYPE_MUTE

        case .brightnessUp:
            postSystemMediaKey(nxKeyType: 2) // NX_KEYTYPE_BRIGHTNESS_UP

        case .brightnessDown:
            postSystemMediaKey(nxKeyType: 3) // NX_KEYTYPE_BRIGHTNESS_DOWN

        case .mediaPlayPause:
            postSystemMediaKey(nxKeyType: 16) // NX_KEYTYPE_PLAY

        case .mediaNext:
            postSystemMediaKey(nxKeyType: 17) // NX_KEYTYPE_NEXT

        case .mediaPrevious:
            postSystemMediaKey(nxKeyType: 18) // NX_KEYTYPE_PREVIOUS

        case .startScreenSaver:
            await openSystemApp(at: screenSaverUrl)

        case .sleepDisplay:
            runShellTool(executablePath: "/usr/bin/pmset", arguments: ["displaysleepnow"])

        case .lockScreen:
            postKeyCombo(keyCode: UInt16(kVK_ANSI_Q), flags: [.maskCommand, .maskControl])

        case .toggleDarkMode:
            toggleAppearanceDarkMode()
        }
    }

    func launchOrToggleApp(bundleIdentifier: String) async {
        if let runningApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            if runningApp.isActive {
                runningApp.hide()
            } else {
                runningApp.unhide()
                runningApp.activate(options: [])
            }
            return
        }

        guard let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            logger.warning("No se encontró la app con bundleIdentifier \(bundleIdentifier).")
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: appUrl, configuration: config)
        } catch {
            logger.error("No se pudo abrir \(bundleIdentifier): \(error.localizedDescription)")
        }
    }

    private func observeAppActivations() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier,
                  bundleId != Bundle.main.bundleIdentifier else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.currentFrontmostBundleId != bundleId {
                    self.previousFrontmostBundleId = self.currentFrontmostBundleId
                    self.currentFrontmostBundleId = bundleId
                }
            }
        }
    }

    private func switchToPreviousApp() {
        if let previousBundleId = previousFrontmostBundleId,
           let targetApp = NSRunningApplication.runningApplications(withBundleIdentifier: previousBundleId).first {
            targetApp.unhide()
            targetApp.activate(options: [])
            return
        }

        // Respaldo: enviar ⌘Tab
        postKeyCombo(keyCode: UInt16(kVK_Tab), flags: [.maskCommand])
    }

    private func launchMissionControlMode(
        argument: String,
        fallbackKeyCode: UInt16,
        fallbackFlags: CGEventFlags
    ) async {
        if FileManager.default.fileExists(atPath: missionControlUrl.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.arguments = [argument]
            do {
                _ = try await NSWorkspace.shared.openApplication(at: missionControlUrl, configuration: config)
                return
            } catch {
                logger.warning("Falló Mission Control con argumento \(argument), usando atajo de respaldo.")
            }
        }
        postKeyCombo(keyCode: fallbackKeyCode, flags: fallbackFlags)
    }

    private func openSystemApp(at url: URL) async {
        guard FileManager.default.fileExists(atPath: url.path) else {
            logger.error("No se encontró la app del sistema en \(url.path).")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        } catch {
            logger.error("No se pudo abrir \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func postSystemMediaKey(nxKeyType: UInt32) {
        sendMediaKeyEvent(nxKeyType: nxKeyType, isKeyDown: true)
        sendMediaKeyEvent(nxKeyType: nxKeyType, isKeyDown: false)
    }

    private func sendMediaKeyEvent(nxKeyType: UInt32, isKeyDown: Bool) {
        let keyFlags: UInt32 = isKeyDown ? 0xA00 : 0xB00
        let data1 = Int((nxKeyType << 16) | keyFlags)
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(keyFlags)),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ),
        let cgEvent = event.cgEvent else {
            return
        }
        cgEvent.post(tap: .cghidEventTap)
    }

    private func postKeyCombo(keyCode: UInt16, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false) else {
            return
        }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        keyUp.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func runShellTool(executablePath: String, arguments: [String]) {
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            try? process.run()
        }
    }

    private func toggleAppearanceDarkMode() {
        let logger = self.logger
        Task.detached(priority: .userInitiated) {
            let scriptSource = """
            tell application "System Events"
                tell appearance preferences
                    set dark mode to not dark mode
                end tell
            end tell
            """
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", scriptSource]
            let errorPipe = Pipe()
            process.standardError = errorPipe
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    let errorMessage = String(data: errorData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "código \(process.terminationStatus)"
                    logger.warning("No se pudo alternar el Modo Oscuro (verifica permiso de Automatización con System Events): \(errorMessage)")
                }
            } catch {
                logger.error("No se pudo lanzar osascript para alternar Modo Oscuro: \(error.localizedDescription)")
            }
        }
    }
}
