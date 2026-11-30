import SwiftUI

/// Renderiza una combinación de teclas como teclas físicas estilo macOS (`⌘` `⌥` `S`).
struct KeycapBadgeView: View {
    let keyCombo: KeyCombo
    var size: BadgeSize = .regular

    enum BadgeSize {
        case compact
        case regular

        var fontSize: CGFloat {
            switch self {
            case .compact: return 10.5
            case .regular: return 12
            }
        }

        var horizontalPadding: CGFloat {
            switch self {
            case .compact: return 4.5
            case .regular: return 6.5
            }
        }

        var verticalPadding: CGFloat {
            switch self {
            case .compact: return 1.5
            case .regular: return 3
            }
        }

        var minWidth: CGFloat {
            switch self {
            case .compact: return 17
            case .regular: return 22
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .compact: return 4
            case .regular: return 5.5
            }
        }
    }

    private var keyTokens: [String] {
        var tokens: [String] = []
        if keyCombo.modifiers.contains(.control) { tokens.append("⌃") }
        if keyCombo.modifiers.contains(.option) { tokens.append("⌥") }
        if keyCombo.modifiers.contains(.shift) { tokens.append("⇧") }
        if keyCombo.modifiers.contains(.command) { tokens.append("⌘") }
        tokens.append(KeyCodeDisplay.label(for: keyCombo.keyCode))
        return tokens
    }

    var body: some View {
        HStack(spacing: size == .compact ? 2.5 : 4) {
            ForEach(Array(keyTokens.enumerated()), id: \.offset) { _, token in
                Text(token)
                    .font(.system(size: size.fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, size.horizontalPadding)
                    .padding(.vertical, size.verticalPadding)
                    .frame(minWidth: size.minWidth)
                    .background(
                        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                            .fill(.background)
                            .shadow(color: .black.opacity(0.14), radius: 0.6, x: 0, y: 1)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                            .strokeBorder(.primary.opacity(0.16), lineWidth: 0.8)
                    )
            }
        }
    }
}

/// Resumen visual horizontal de una secuencia: [Atajo] → [Paso 1] → [Paso 2].
struct SequenceFlowPreviewBar: View {
    let sequence: ShortcutSequence

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let trigger = sequence.trigger {
                    KeycapBadgeView(keyCombo: trigger, size: .compact)
                } else {
                    Text("Sin atajo")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.5), in: Capsule())
                }

                ForEach(sequence.steps) { step in
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 4) {
                        Image(systemName: iconName(for: step.kind))
                            .font(.system(size: 10))
                            .foregroundStyle(iconColor(for: step.kind))

                        Text(shortLabel(for: step))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(.quaternary.opacity(0.55), in: Capsule())
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func iconName(for kind: SequenceStepKind) -> String {
        switch kind {
        case .menuAction: return "menubar.rectangle"
        case .keystroke: return "keyboard"
        case .delay: return "timer"
        case .systemAction(let action): return action.systemImage
        case .launchOrToggleApp: return "app.badge"
        }
    }

    private func iconColor(for kind: SequenceStepKind) -> Color {
        switch kind {
        case .menuAction: return .accentColor
        case .keystroke: return .purple
        case .delay: return .orange
        case .systemAction: return .blue
        case .launchOrToggleApp: return .green
        }
    }

    private func shortLabel(for step: SequenceStep) -> String {
        if let customLabel = step.label?.trimmingCharacters(in: .whitespacesAndNewlines), !customLabel.isEmpty {
            return customLabel
        }
        switch step.kind {
        case .menuAction(let path):
            return path.last ?? "Menú"
        case .keystroke(let combo):
            return combo.displayString
        case .delay(let ms):
            return "\(ms) ms"
        case .systemAction(let action):
            return action.displayName
        case .launchOrToggleApp(_, let appName):
            return appName
        }
    }
}

/// Mini trackpad interactivo para elegir visualmente cualquiera de las 4 esquinas (Tap o Click).
struct MiniTrackpadCornerPickerView: View {
    @Binding var gesture: TrackpadGestureKind

    private var isClickMode: Bool {
        switch gesture {
        case .cornerClickTopLeft, .cornerClickTopRight, .cornerClickBottomLeft, .cornerClickBottomRight:
            return true
        default:
            return false
        }
    }

    private var selectedCorner: TrackpadCorner? {
        switch gesture {
        case .cornerTapTopLeft, .cornerClickTopLeft: return .topLeft
        case .cornerTapTopRight, .cornerClickTopRight: return .topRight
        case .cornerTapBottomLeft, .cornerClickBottomLeft: return .bottomLeft
        case .cornerTapBottomRight, .cornerClickBottomRight: return .bottomRight
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Modo de esquina")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    "Modo",
                    selection: Binding(
                        get: { isClickMode },
                        set: { wantsClick in
                            let corner = selectedCorner ?? .topRight
                            gesture = wantsClick ? corner.clickGesture : corner.tapGesture
                        }
                    )
                ) {
                    Text("Tap (toque)").tag(false)
                    Text("Click físico").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            HStack {
                Spacer(minLength: 0)
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.08), radius: 3, x: 0, y: 1)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.primary.opacity(0.16), lineWidth: 1.2)
                        )

                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            cornerButton(.topLeft, symbol: "↖")
                            Spacer()
                            cornerButton(.topRight, symbol: "↗")
                        }
                        Spacer()
                        Text("Trackpad")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        HStack(spacing: 0) {
                            cornerButton(.bottomLeft, symbol: "↙")
                            Spacer()
                            cornerButton(.bottomRight, symbol: "↘")
                        }
                    }
                    .padding(7)
                }
                .frame(width: 210, height: 116)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)

            Text(isClickMode
                 ? "Haz clic físico en la esquina elegida; Atlas bloquea el clic normal para que no pulse nada bajo el cursor."
                 : "Toca brevemente con 1 dedo en la esquina elegida sin presionar.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
        )
    }

    private func cornerButton(_ corner: TrackpadCorner, symbol: String) -> some View {
        let isSelected = selectedCorner == corner
        return Button {
            gesture = isClickMode ? corner.clickGesture : corner.tapGesture
        } label: {
            Text(symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isSelected ? .white : .secondary)
                .frame(width: 34, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
        .help(isClickMode ? corner.clickGesture.displayName : corner.tapGesture.displayName)
    }
}
