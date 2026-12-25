import AppKit
import SwiftUI

/// Muestra un aviso flotante discreto (solo en errores o pruebas) sin robar foco a la app activa.
@MainActor
final class SequenceFeedbackHudController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var currentToastId = UUID()

    func showError(title: String, detail: String) {
        NSSound.beep()
        showToast(
            systemImage: "exclamationmark.triangle.fill",
            iconColor: .orange,
            title: title,
            detail: detail,
            durationSeconds: 3.0
        )
    }

    func showSuccess(title: String, detail: String) {
        showToast(
            systemImage: "checkmark.circle.fill",
            iconColor: .green,
            title: title,
            detail: detail,
            durationSeconds: 1.8
        )
    }

    private func showToast(
        systemImage: String,
        iconColor: Color,
        title: String,
        detail: String,
        durationSeconds: Double
    ) {
        dismissTask?.cancel()
        let toastId = UUID()
        currentToastId = toastId

        let toastView = SequenceHudToastView(
            systemImage: systemImage,
            iconColor: iconColor,
            title: title,
            detail: detail
        )

        let hostingView = NSHostingView(rootView: toastView)
        let fittingSize = hostingView.fittingSize
        let width = max(280, min(fittingSize.width, 460))
        let height = max(56, fittingSize.height)

        let targetPanel: NSPanel
        if let existingPanel = panel {
            targetPanel = existingPanel
        } else {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.level = .floating
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.ignoresMouseEvents = true
            newPanel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            self.panel = newPanel
            targetPanel = newPanel
        }

        targetPanel.contentView = hostingView
        targetPanel.setContentSize(NSSize(width: width, height: height))

        let activeScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let visibleFrame = activeScreen?.visibleFrame {
            let originX = visibleFrame.midX - (width / 2)
            let originY = visibleFrame.maxY - height - 28
            targetPanel.setFrameOrigin(NSPoint(x: originX, y: originY))
        }

        targetPanel.alphaValue = 0
        targetPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            targetPanel.animator().alphaValue = 1
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(durationSeconds))
            guard !Task.isCancelled else { return }
            self?.hide(toastId: toastId)
        }
    }

    private func hide(toastId: UUID) {
        guard let panel, currentToastId == toastId else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.currentToastId == toastId else { return }
                self.panel?.orderOut(nil)
            }
        }
    }
}

private struct SequenceHudToastView: View {
    let systemImage: String
    let iconColor: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(iconColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minWidth: 280, maxWidth: 460)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
        )
    }
}
