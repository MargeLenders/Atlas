import AppKit
import SwiftUI

struct WindowGridView: View {
    let windowDiscoveryService: WindowDiscoveryService
    let onSelectWindow: (WindowItem) -> Void
    let onMoveWindow: (WindowItem, SpaceInfo) -> Void

    @State private var selectedSpaceId: Int?
    @State private var draggedWindow: WindowItem?
    @State private var dragLocation: CGPoint = .zero
    @State private var spaceFramesById: [Int: CGRect] = [:]

    private let horizontalPadding: CGFloat = 48
    private let verticalPadding: CGFloat = 20
    private let columnSpacing: CGFloat = 32
    private let rowSpacing: CGFloat = 30
    private let labelAreaHeight: CGFloat = 60

    private var displayedWindows: [WindowItem] {
        guard let selectedSpaceId else {
            return windowDiscoveryService.windows
        }
        return windowDiscoveryService.windows.filter { $0.spaceId == selectedSpaceId }
    }

    private var primaryScreenSize: CGSize {
        NSScreen.main?.frame.size ?? CGSize(width: 1920, height: 1080)
    }

    private var targetedSpaceId: Int? {
        guard draggedWindow != nil else { return nil }
        return spaceId(at: dragLocation)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if !windowDiscoveryService.spaces.isEmpty {
                    SpacesStripView(
                        spaces: windowDiscoveryService.spaces,
                        windows: windowDiscoveryService.windows,
                        thumbnailsByWindowId: windowDiscoveryService.thumbnailsByWindowId,
                        screenSize: primaryScreenSize,
                        selectedSpaceId: $selectedSpaceId,
                        targetedSpaceId: targetedSpaceId
                    )
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, 38)
                    .padding(.bottom, 10)
                }

                if windowDiscoveryService.isLoading && windowDiscoveryService.windows.isEmpty {
                    Spacer()
                    ProgressView("Cargando ventanas…")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                } else if displayedWindows.isEmpty {
                    Spacer()
                    Text(selectedSpaceId == nil ? "No se encontraron ventanas abiertas" : "No hay ventanas en este Space")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                } else {
                    GeometryReader { geometry in
                        let layout = computeLayout(for: displayedWindows.count, in: geometry.size)
                        let rows = chunkedWindows(displayedWindows, columns: layout.columns)

                        if layout.needsScrolling {
                            ScrollView {
                                rowsStack(rows: rows, layout: layout)
                                    .padding(.horizontal, horizontalPadding)
                                    .padding(.vertical, verticalPadding)
                            }
                        } else {
                            VStack {
                                Spacer(minLength: 0)
                                rowsStack(rows: rows, layout: layout)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, horizontalPadding)
                            .padding(.vertical, verticalPadding)
                        }
                    }
                }
            }

            if let draggedWindow {
                floatingDragPreview(for: draggedWindow)
                    .position(dragLocation)
                    .allowsHitTesting(false)
            }

            if let statusMessage = windowDiscoveryService.statusBannerMessage {
                Text(statusMessage)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.black.opacity(0.78))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.2), lineWidth: 1)
                    )
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .coordinateSpace(name: "atlasCanvas")
        .onPreferenceChange(SpaceFramePreferenceKey.self) { frames in
            spaceFramesById = frames
        }
        .animation(.easeOut(duration: 0.2), value: windowDiscoveryService.statusBannerMessage)
    }

    private func floatingDragPreview(for windowItem: WindowItem) -> some View {
        Group {
            if let thumbnail = windowDiscoveryService.thumbnail(for: windowItem.id) {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 200, maxHeight: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.6), lineWidth: 2)
                    )
                    .shadow(color: .black.opacity(0.65), radius: 18, y: 10)
            } else {
                Text(windowItem.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.8))
                    )
            }
        }
    }

    private func spaceId(at point: CGPoint) -> Int? {
        for (spaceId, rect) in spaceFramesById {
            if rect.insetBy(dx: -8, dy: -8).contains(point) {
                return spaceId
            }
        }
        return nil
    }

    private func rowsStack(rows: [[WindowItem]], layout: GridLayoutMetrics) -> some View {
        VStack(spacing: rowSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                HStack(spacing: columnSpacing) {
                    ForEach(rowItems) { windowItem in
                        WindowCardView(
                            windowItem: windowItem,
                            appIcon: windowDiscoveryService.icon(for: windowItem.processId),
                            thumbnail: windowDiscoveryService.thumbnail(for: windowItem.id),
                            maxThumbnailWidth: layout.thumbnailWidth,
                            maxThumbnailHeight: layout.thumbnailHeight,
                            isBeingDragged: draggedWindow?.id == windowItem.id,
                            onSelect: {
                                onSelectWindow(windowItem)
                            },
                            onDragChanged: { location in
                                draggedWindow = windowItem
                                dragLocation = location
                            },
                            onDragEnded: { location in
                                if let targetId = spaceId(at: location),
                                   let targetSpace = windowDiscoveryService.spaces.first(where: { $0.id == targetId }) {
                                    onMoveWindow(windowItem, targetSpace)
                                }
                                draggedWindow = nil
                            }
                        )
                    }
                }
            }
        }
    }

    private func chunkedWindows(_ items: [WindowItem], columns: Int) -> [[WindowItem]] {
        guard columns > 0 else { return [] }
        return stride(from: 0, to: items.count, by: columns).map { startIndex in
            let endIndex = min(startIndex + columns, items.count)
            return Array(items[startIndex..<endIndex])
        }
    }

    private func computeLayout(for count: Int, in containerSize: CGSize) -> GridLayoutMetrics {
        let availableWidth = max(containerSize.width - horizontalPadding * 2, 320)
        let availableHeight = max(containerSize.height - verticalPadding * 2, 240)
        let targetAspectRatio: CGFloat = 1.55

        let maxWidthPerCard: CGFloat = 860
        let maxHeightPerCard: CGFloat = 560
        let minComfortableHeight: CGFloat = 165

        var bestColumns = 1
        var bestArea: CGFloat = 0
        var bestWidth: CGFloat = 320
        var bestHeight: CGFloat = 210

        let maxCandidateColumns = min(count, max(1, Int(availableWidth / 220)))

        for columns in 1...maxCandidateColumns {
            let rows = Int(ceil(Double(count) / Double(columns)))
            let rawCellWidth = (availableWidth - columnSpacing * CGFloat(columns - 1)) / CGFloat(columns)
            let rawCellHeight = (availableHeight - rowSpacing * CGFloat(rows - 1)) / CGFloat(rows)
            let rawThumbHeight = rawCellHeight - labelAreaHeight

            guard rawCellWidth > 120, rawThumbHeight > 80 else { continue }

            let clampedWidth = min(rawCellWidth, maxWidthPerCard)
            let clampedHeight = min(rawThumbHeight, maxHeightPerCard)

            let fittedWidth = min(clampedWidth, clampedHeight * targetAspectRatio)
            let fittedHeight = fittedWidth / targetAspectRatio
            let area = fittedWidth * fittedHeight

            if area > bestArea {
                bestArea = area
                bestColumns = columns
                bestWidth = clampedWidth
                bestHeight = clampedHeight
            }
        }

        if bestHeight < minComfortableHeight {
            let fallbackColumns = max(1, Int((availableWidth + columnSpacing) / (320 + columnSpacing)))
            let fallbackWidth = (availableWidth - columnSpacing * CGFloat(fallbackColumns - 1)) / CGFloat(fallbackColumns)
            return GridLayoutMetrics(
                columns: fallbackColumns,
                thumbnailWidth: min(fallbackWidth, maxWidthPerCard),
                thumbnailHeight: 220,
                needsScrolling: true
            )
        }

        return GridLayoutMetrics(
            columns: bestColumns,
            thumbnailWidth: bestWidth,
            thumbnailHeight: bestHeight,
            needsScrolling: false
        )
    }
}

private struct GridLayoutMetrics {
    let columns: Int
    let thumbnailWidth: CGFloat
    let thumbnailHeight: CGFloat
    let needsScrolling: Bool
}
