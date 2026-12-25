import AppKit
import SwiftUI

/// Controla la ventana principal unificada de Atlas.
@MainActor
final class ShortcutSequencesWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var boundController: AtlasMenuBarController?

    func showWindow(controller: AtlasMenuBarController) {
        self.boundController = controller

        if let existingWindow = window {
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = AtlasSettingsView(controller: controller)
        let hostingController = NSHostingController(rootView: rootView)
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Atlas"
        newWindow.titleVisibility = .hidden
        newWindow.titlebarAppearsTransparent = true
        newWindow.minSize = NSSize(width: 900, height: 560)
        newWindow.contentViewController = hostingController
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        self.window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        boundController?.resetShortcutRecordingState()
    }
}
