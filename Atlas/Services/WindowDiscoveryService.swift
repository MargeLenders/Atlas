import AppKit
import Foundation
import OSLog
import ScreenCaptureKit

@Observable
final class WindowDiscoveryService {
    private let logger = Logger(subsystem: "com.miguel.Atlas", category: "WindowDiscovery")
    private let thumbnailService = WindowThumbnailService()

    private(set) var windows: [WindowItem] = []
    private(set) var thumbnailsByWindowId: [CGWindowID: NSImage] = [:]
    private(set) var isLoading = false

    private var appIconsByProcessId: [pid_t: NSImage] = [:]
    private var thumbnailLoadTask: Task<Void, Never>?

    func icon(for processId: pid_t) -> NSImage? {
        appIconsByProcessId[processId]
    }

    func thumbnail(for windowId: CGWindowID) -> NSImage? {
        thumbnailsByWindowId[windowId]
    }

    func loadWindows() async {
        thumbnailLoadTask?.cancel()
        isLoading = true
        defer { isLoading = false }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: false
            )

            let currentProcessId = ProcessInfo.processInfo.processIdentifier
            let regularApps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular
            }
            let regularProcessIds = Set(regularApps.map(\.processIdentifier))

            var iconsByPid: [pid_t: NSImage] = [:]
            for app in regularApps {
                if let icon = app.icon {
                    iconsByPid[app.processIdentifier] = icon
                }
            }
            appIconsByProcessId = iconsByPid

            var discoveredItems: [WindowItem] = []
            var scWindowsById: [CGWindowID: SCWindow] = [:]

            for scWindow in content.windows {
                guard let owningApp = scWindow.owningApplication else { continue }
                guard owningApp.processID != currentProcessId else { continue }
                guard regularProcessIds.contains(owningApp.processID) else { continue }
                guard !owningApp.applicationName.isEmpty else { continue }
                guard scWindow.windowLayer == 0 else { continue }
                guard scWindow.frame.width >= 100, scWindow.frame.height >= 100 else { continue }

                let rawTitle = scWindow.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let isHiddenUntitledInactiveWindow = !scWindow.isOnScreen && rawTitle.isEmpty && !scWindow.isActive
                let isGhostUntitledWindow = !scWindow.isOnScreen
                    && rawTitle.isEmpty
                    && Int(scWindow.frame.width) == 500
                    && Int(scWindow.frame.height) == 500
                guard !isHiddenUntitledInactiveWindow, !isGhostUntitledWindow else { continue }

                let displayTitle = rawTitle.isEmpty ? owningApp.applicationName : rawTitle

                let item = WindowItem(
                    id: scWindow.windowID,
                    appName: owningApp.applicationName,
                    bundleIdentifier: owningApp.bundleIdentifier,
                    processId: owningApp.processID,
                    title: displayTitle,
                    frame: scWindow.frame,
                    isOnScreen: scWindow.isOnScreen
                )
                discoveredItems.append(item)
                scWindowsById[scWindow.windowID] = scWindow
            }

            let sortedItems = discoveredItems.sorted { lhs, rhs in
                let appComparison = lhs.appName.localizedCaseInsensitiveCompare(rhs.appName)
                if appComparison != .orderedSame {
                    return appComparison == .orderedAscending
                }

                let titleComparison = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                if titleComparison != .orderedSame {
                    return titleComparison == .orderedAscending
                }

                return lhs.id < rhs.id
            }

            windows = sortedItems
            thumbnailsByWindowId = [:]
            logDiscoveredWindows(sortedItems, totalRawCount: content.windows.count)

            let captureTargets = sortedItems.compactMap { item in
                scWindowsById[item.id].map { (item.id, $0) }
            }
            startThumbnailLoading(for: captureTargets)
        } catch {
            logger.error("Error al listar ventanas con ScreenCaptureKit: \(error.localizedDescription, privacy: .public)")
            print("[Atlas] Error al listar ventanas: \(error.localizedDescription)")
        }
    }

    private func startThumbnailLoading(for targets: [(CGWindowID, SCWindow)]) {
        let service = thumbnailService
        thumbnailLoadTask = Task { [weak self] in
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for (windowId, scWindow) in targets {
                    group.addTask {
                        let image = await service.captureThumbnail(for: scWindow)
                        return (windowId, image)
                    }
                }

                for await (windowId, cgImage) in group {
                    guard !Task.isCancelled else { break }
                    guard let self, let cgImage else { continue }
                    let nsImage = NSImage(
                        cgImage: cgImage,
                        size: NSSize(width: cgImage.width, height: cgImage.height)
                    )
                    self.thumbnailsByWindowId[windowId] = nsImage
                }
            }
        }
    }

    private func logDiscoveredWindows(_ items: [WindowItem], totalRawCount: Int) {
        print("=== Atlas: \(items.count) ventanas encontradas (de \(totalRawCount) brutas) ===")
        for (index, item) in items.enumerated() {
            let screenStatus = item.isOnScreen ? "en pantalla" : "otro Space/oculta"
            let sizeText = "\(Int(item.frame.width))x\(Int(item.frame.height))"
            print("  \(index + 1). [\(item.appName)] \(item.title) (id: \(item.id), \(sizeText), \(screenStatus))")
        }
        print("=== Fin de lista ===")
        logger.info("Ventanas descubiertas: \(items.count, privacy: .public) (brutas: \(totalRawCount, privacy: .public))")
    }
}
