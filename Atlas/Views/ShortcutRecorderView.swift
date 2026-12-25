import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Botón grabador de atajos de teclado (para el disparador de una secuencia o un paso de teclado).
struct ShortcutRecorderView: View {
    @Binding var keyCombo: KeyCombo?
    var placeholder: String = "Grabar atajo…"
    var requireModifier: Bool = true
    var allowClear: Bool = true
    var onRecordingStateChanged: ((Bool) -> Void)?

    @State private var recorderId = UUID()
    @State private var isRecording = false
    @State private var localMonitor: Any?
    @State private var resignWindowObserver: NSObjectProtocol?
    @State private var resignAppObserver: NSObjectProtocol?
    @State private var otherRecorderObserver: NSObjectProtocol?
    @State private var hintMessage: String?

    private static let recorderStartedNotification = Notification.Name("com.jadeOsprey.Atlas.shortcutRecorderDidStart")

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 6) {
                    if isRecording {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        Text("Pulsa un atajo… (Esc cancela)")
                            .foregroundStyle(.primary)
                    } else if let keyCombo {
                        KeycapBadgeView(keyCombo: keyCombo, size: .regular)
                    } else {
                        Text(placeholder)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(minWidth: 150)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            isRecording ? Color.accentColor : Color.primary.opacity(0.14),
                            lineWidth: isRecording ? 1.5 : 1
                        )
                )
            }
            .buttonStyle(.plain)

            if allowClear && keyCombo != nil && !isRecording {
                Button {
                    keyCombo = nil
                    hintMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Quitar atajo")
            }

            if let hintMessage {
                Text(hintMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        guard !isRecording else { return }

        NotificationCenter.default.post(
            name: Self.recorderStartedNotification,
            object: nil,
            userInfo: ["recorderId": recorderId]
        )

        hintMessage = nil
        isRecording = true
        onRecordingStateChanged?(true)

        resignWindowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                stopRecording()
            }
        }

        resignAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                stopRecording()
            }
        }

        otherRecorderObserver = NotificationCenter.default.addObserver(
            forName: Self.recorderStartedNotification,
            object: nil,
            queue: .main
        ) { notification in
            let otherId = notification.userInfo?["recorderId"] as? UUID
            guard otherId != recorderId else { return }
            Task { @MainActor in
                stopRecording()
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = event.keyCode
            let modifiers = KeyModifiers(eventModifierFlags: event.modifierFlags)

            // Esc sin modificadores cancela la grabación
            if keyCode == UInt16(kVK_Escape) && modifiers.isEmpty {
                stopRecording()
                return nil
            }

            // Ignorar pulsaciones que solo sean teclas modificadoras
            if Self.isModifierOnlyKeyCode(keyCode) {
                return nil
            }

            if requireModifier && !modifiers.contains(.command) && !modifiers.contains(.control) && !modifiers.contains(.option) {
                hintMessage = "Usa al menos ⌘, ⌥ o ⌃"
                return nil
            }

            keyCombo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
            hintMessage = nil
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let resignWindowObserver {
            NotificationCenter.default.removeObserver(resignWindowObserver)
            self.resignWindowObserver = nil
        }
        if let resignAppObserver {
            NotificationCenter.default.removeObserver(resignAppObserver)
            self.resignAppObserver = nil
        }
        if let otherRecorderObserver {
            NotificationCenter.default.removeObserver(otherRecorderObserver)
            self.otherRecorderObserver = nil
        }
        if isRecording {
            isRecording = false
            onRecordingStateChanged?(false)
        }
    }

    private static func isModifierOnlyKeyCode(_ keyCode: UInt16) -> Bool {
        let modifierKeyCodes: Set<UInt16> = [
            UInt16(kVK_Command),
            UInt16(kVK_RightCommand),
            UInt16(kVK_Shift),
            UInt16(kVK_RightShift),
            UInt16(kVK_Option),
            UInt16(kVK_RightOption),
            UInt16(kVK_Control),
            UInt16(kVK_RightControl),
            UInt16(kVK_CapsLock),
            UInt16(kVK_Function)
        ]
        return modifierKeyCodes.contains(keyCode)
    }
}
