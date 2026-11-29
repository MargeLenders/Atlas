import SwiftUI

struct WindowGridView: View {
    let windowDiscoveryService: WindowDiscoveryService
    let onSelectWindow: (WindowItem) -> Void

    @State private var selectedSpaceId: Int?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 28)
    ]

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
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 30) {
                        ForEach(displayedWindows) { windowItem in
                            WindowCardView(
                                windowItem: windowItem,
                                appIcon: windowDiscoveryService.icon(for: windowItem.processId),
                                thumbnail: windowDiscoveryService.thumbnail(for: windowItem.id),
                                onSelect: {
                                    onSelectWindow(windowItem)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 44)
                    .padding(.vertical, 24)
                }
            }
        }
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
        .padding(.horizontal, 44)
        .padding(.top, 46)
        .padding(.bottom, 12)
    }
}
