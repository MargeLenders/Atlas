import AppKit
import SwiftUI

struct SpaceFramePreferenceKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct SpacesStripView: View {
    let spaces: [SpaceInfo]
    let windows: [WindowItem]
    let thumbnailsByWindowId: [CGWindowID: NSImage]
    let screenSize: CGSize
    @Binding var selectedSpaceId: Int?
    let targetedSpaceId: Int?

    private let previewWidth: CGFloat = 188
    private let previewHeight: CGFloat = 116

    var body: some View {
        ViewThatFits(in: .horizontal) {
            stripContent
            ScrollView(.horizontal, showsIndicators: false) {
                stripContent
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.black.opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var stripContent: some View {
        HStack(spacing: 18) {
            allSpacesCard

            if !spaces.isEmpty {
                Divider()
                    .frame(height: previewHeight - 18)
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
                    isDropTargeted: targetedSpaceId == space.id,
                    onSelect: {
                        selectedSpaceId = (selectedSpaceId == space.id) ? nil : space.id
                    }
                )
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var allSpacesCard: some View {
        let isSelected = (selectedSpaceId == nil)

        return Button {
            selectedSpaceId = nil
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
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

                    VStack(spacing: 7) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.white)

                        Text("\(windows.count) ventanas")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 118, height: previewHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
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
    let isDropTargeted: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 7) {
                miniDesktopView
                    .frame(width: previewWidth, height: previewHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(borderColor, lineWidth: borderLineWidth)
                    )
                    .shadow(
                        color: (isDropTargeted ? Color.green : Color.black).opacity(isDropTargeted ? 0.65 : (isHovered ? 0.55 : 0.38)),
                        radius: isDropTargeted ? 14 : (isHovered ? 12 : 7),
                        y: isHovered || isDropTargeted ? 6 : 3
                    )

                HStack(spacing: 5) {
                    if space.isCurrent {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                    }

                    Text(space.name)
                        .font(.caption.weight(isSelected || space.isCurrent || isDropTargeted ? .semibold : .medium))
                        .foregroundStyle(.white.opacity(isSelected || space.isCurrent || isDropTargeted ? 1.0 : 0.78))
                        .lineLimit(1)
                }
            }
            .scaleEffect(isDropTargeted ? 1.08 : (isHovered ? 1.04 : 1.0))
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.14), value: isDropTargeted)
        }
        .buttonStyle(.plain)
        .background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: SpaceFramePreferenceKey.self,
                    value: [space.id: geometry.frame(in: .named("atlasCanvas"))]
                )
            }
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var borderColor: Color {
        if isDropTargeted {
            return Color.green
        }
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
        if isDropTargeted {
            return 3
        }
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

            Rectangle()
                .fill(Color.black.opacity(0.35))
                .frame(height: 6)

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

            if !spaceWindows.isEmpty {
                VStack {
                    HStack {
                        Spacer()
                        Text("\(spaceWindows.count)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.black.opacity(0.68))
                            )
                            .padding(5)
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

        let miniWidth = min(max(windowItem.frame.width * scaleX, 18), previewWidth - 4)
        let miniHeight = min(max(windowItem.frame.height * scaleY, 14), previewHeight - 9)

        let rawX = windowItem.frame.minX * scaleX
        let rawY = windowItem.frame.minY * scaleY
        let clampedX = min(max(rawX, 2), max(previewWidth - miniWidth - 2, 2))
        let clampedY = min(max(rawY, 7), max(previewHeight - miniHeight - 2, 7))

        return Group {
            if let thumbnail = thumbnailsByWindowId[windowItem.id] {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.white.opacity(0.28))
            }
        }
        .frame(width: miniWidth, height: miniHeight)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .offset(x: clampedX, y: clampedY)
    }
}
