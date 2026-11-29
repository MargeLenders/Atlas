import AppKit
import SwiftUI

struct WindowCardView: View {
    let windowItem: WindowItem
    let appIcon: NSImage?
    let thumbnail: NSImage?
    let maxThumbnailWidth: CGFloat
    let maxThumbnailHeight: CGFloat
    let isBeingDragged: Bool
    let onSelect: () -> Void
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: (CGPoint) -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 12) {
            floatingThumbnailView
                .frame(width: maxThumbnailWidth, height: maxThumbnailHeight)

            titleLabelView
                .frame(maxWidth: maxThumbnailWidth)
        }
        .opacity(isBeingDragged ? 0.35 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture {
            if !isBeingDragged {
                onSelect()
            }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .named("atlasCanvas"))
                .onChanged { value in
                    onDragChanged(value.location)
                }
                .onEnded { value in
                    onDragEnded(value.location)
                }
        )
        .scaleEffect(isHovered && !isBeingDragged ? 1.03 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var floatingThumbnailView: some View {
        ZStack(alignment: .bottom) {
            thumbnailImageOrFallback
                .overlay(alignment: .topTrailing) {
                    if let spaceLabel = windowItem.spaceLabel {
                        spaceBadgeView(spaceLabel)
                            .padding(10)
                    }
                }

            if thumbnail != nil {
                appIconView(size: iconOverlaySize)
                    .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
                    .offset(y: iconOverlaySize * 0.34)
            }
        }
        .padding(.bottom, iconOverlaySize * 0.28)
    }

    private var iconOverlaySize: CGFloat {
        min(max(maxThumbnailHeight * 0.15, 32), 46)
    }

    @ViewBuilder
    private var thumbnailImageOrFallback: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isHovered ? Color.accentColor : Color.white.opacity(0.18),
                            lineWidth: isHovered ? 3 : 1
                        )
                )
                .shadow(
                    color: .black.opacity(isHovered ? 0.62 : 0.45),
                    radius: isHovered ? 22 : 14,
                    y: isHovered ? 12 : 7
                )
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.08))
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    appIconView(size: 64)
                        .opacity(0.85)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isHovered ? Color.accentColor : Color.white.opacity(0.18),
                            lineWidth: isHovered ? 3 : 1
                        )
                )
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        }
    }

    private func spaceBadgeView(_ label: String) -> some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.68))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
    }

    private var titleLabelView: some View {
        VStack(spacing: 2) {
            Text(windowItem.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .shadow(color: .black.opacity(0.8), radius: 3, y: 1)

            if windowItem.title != windowItem.appName {
                Text(windowItem.appName)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(isHovered ? 0.58 : 0.34))
        )
    }

    @ViewBuilder
    private func appIconView(size: CGFloat) -> some View {
        if let appIcon {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "macwindow")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: size * 0.75, height: size * 0.75)
        }
    }
}
