import SwiftUI

struct WindowGridView: View {
    let windowDiscoveryService: WindowDiscoveryService
    let onSelectWindow: (WindowItem) -> Void

    @State private var selectedSpaceId: Int?

    private let horizontalPadding: CGFloat = 48
    private let verticalPadding: CGFloat = 24
    private let columnSpacing: CGFloat = 32
    private let rowSpacing: CGFloat = 32
    private let labelAreaHeight: CGFloat = 60

    private var displayedWindows: [WindowItem] {
        guard let selectedSpaceId else {
            return windowDiscoveryService.windows
        }
        return windowDiscoveryService.windows.filter { $0.spaceId == selectedSpaceId }
    }

    private var windowCountBySpaceId: [Int: Int] {
        var counts: [Int: Int] = [:]
        for window in windowDiscoveryService.windows {
            if let spaceId = window.spaceId {
                counts[spaceId, default: 0] += 1
            }
        }
        return counts
    }

    var body: some View {
        VStack(spacing: 0) {
            topBarView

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
                            onSelect: {
                                onSelectWindow(windowItem)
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

    private var topBarView: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Atlas")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)

                Text("· \(displayedWindows.count) ventanas")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))

                Spacer()

                Text("Esc para salir")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }

            if !windowDiscoveryService.spaces.isEmpty {
                SpacesStripView(
                    spaces: windowDiscoveryService.spaces,
                    totalWindowCount: windowDiscoveryService.windows.count,
                    windowCountBySpaceId: windowCountBySpaceId,
                    selectedSpaceId: $selectedSpaceId
                )
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, 46)
        .padding(.bottom, 12)
    }
}

private struct GridLayoutMetrics {
    let columns: Int
    let thumbnailWidth: CGFloat
    let thumbnailHeight: CGFloat
    let needsScrolling: Bool
}
