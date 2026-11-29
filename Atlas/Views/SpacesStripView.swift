import AppKit
import SwiftUI

struct SpacesStripView: View {
    let spaces: [SpaceInfo]
    let windows: [WindowItem]
    let thumbnailsByWindowId: [CGWindowID: NSImage]
    let screenSize: CGSize
    @Binding var selectedSpaceId: Int?

    private let previewWidth: CGFloat = 152
    private let previewHeight: CGFloat = 95

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                allSpacesCard

                if !spaces.isEmpty {
                    Divider()
                        .frame(height: previewHeight - 16)
                        .overlay(Color.white.opacity(0.2))
                }

                ForEach(spaces) { space in
                    SpaceThumbnailCardView(
                        space: space,
                        spaceWindows: windows.filter { $0.spaceId == space.id },
                        thumbnailsByWindowId: thumbnailsByWindowId,
                        screenSize: screenSize,
                        previewWidth: previewWidth,
                        previewHeight: previewHeight,
                        isSelected: selectedSpaceId == space.id,
                        onSelect: {
                            selectedSpaceId = (selectedSpaceId == space.id) ? nil : space.id
                        }
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private var allSpacesCard: some View {
        let isSelected = (selectedSpaceId == nil)

        return Button {
            selectedSpaceId = nil
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isSelected ? 0.22 : 0.12),
                                    Color.white.opacity(isSelected ? 0.10 : 0.05)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    VStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)

                        Text("\(windows.count) ventanas")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 102, height: previewHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            isSelected ? Color.accentColor : Color.white.opacity(0.2),
                            lineWidth: isSelected ? 2.5 : 1
                        )
                )
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

                Text("Todos")
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.78))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct SpaceThumbnailCardView: View {
    let space: SpaceInfo
    let spaceWindows: [WindowItem]
    let thumbnailsByWindowId: [CGWindowID: NSImage]
    let screenSize: CGSize
    let previewWidth: CGFloat
    let previewHeight: CGFloat
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 6) {
                miniDesktopView
                    .frame(width: previewWidth, height: previewHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(borderColor, lineWidth: borderLineWidth)
                    )
                    .shadow(
                        color: .black.opacity(isHovered ? 0.55 : 0.38),
                        radius: isHovered ? 10 : 6,
                        y: isHovered ? 5 : 3
                    )

                HStack(spacing: 5) {
                    if space.isCurrent {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                    }

                    Text(space.name)
                        .font(.caption.weight(isSelected || space.isCurrent ? .semibold : .medium))
                        .foregroundStyle(.white.opacity(isSelected || space.isCurrent ? 1.0 : 0.78))
                        .lineLimit(1)
                }
            }
            .scaleEffect(isHovered ? 1.04 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var borderColor: Color {
        if isSelected {
            return Color.accentColor
        }
        if isHovered {
            return Color.white.opacity(0.65)
        }
        if space.isCurrent {
            return Color.white.opacity(0.45)
        }
        return Color.white.opacity(0.18)
    }

    private var borderLineWidth: CGFloat {
        if isSelected {
            return 2.5
        }
        if isHovered || space.isCurrent {
            return 1.5
        }
        return 1
    }

    private var miniDesktopView: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.18, blue: 0.28),
                    Color(red: 0.08, green: 0.10, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Barra de menú sutil en la parte superior del mini-escritorio
            Rectangle()
                .fill(Color.black.opacity(0.35))
                .frame(height: 5)

            // Miniaturas reales de las ventanas de este Space en su posición proporcional
            ForEach(spaceWindows) { windowItem in
                miniWindowView(for: windowItem)
            }

            if spaceWindows.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text("Vacío")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.4))
                        Spacer()
                    }
                    Spacer()
                }
            }

            // Contador discreto en esquina superior derecha
            if !spaceWindows.isEmpty {
                VStack {
                    HStack {
                        Spacer()
                        Text("\(spaceWindows.count)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.68))
                            )
                            .padding(4)
                    }
                    Spacer()
                }
            }
        }
    }

    private func miniWindowView(for windowItem: WindowItem) -> some View {
        let safeScreenWidth = max(screenSize.width, 1)
        let safeScreenHeight = max(screenSize.height, 1)
        let scaleX = previewWidth / safeScreenWidth
        let scaleY = previewHeight / safeScreenHeight

        let miniWidth = min(max(windowItem.frame.width * scaleX, 16), previewWidth - 4)
        let miniHeight = min(max(windowItem.frame.height * scaleY, 12), previewHeight - 8)

        let rawX = windowItem.frame.minX * scaleX
        let rawY = windowItem.frame.minY * scaleY
        let clampedX = min(max(rawX, 2), max(previewWidth - miniWidth - 2, 2))
        let clampedY = min(max(rawY, 6), max(previewHeight - miniHeight - 2, 6))

        return Group {
            if let thumbnail = thumbnailsByWindowId[windowItem.id] {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.white.opacity(0.28))
            }
        }
        .frame(width: miniWidth, height: miniHeight)
        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .offset(x: clampedX, y: clampedY)
    }
}
