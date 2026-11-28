import SwiftUI

struct WindowGridView: View {
    let windowDiscoveryService: WindowDiscoveryService

    private let gridColumns = [
        GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 28)
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerView

            if windowDiscoveryService.isLoading && windowDiscoveryService.windows.isEmpty {
                Spacer()
                ProgressView("Cargando ventanas…")
                    .tint(.white)
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
            } else if windowDiscoveryService.windows.isEmpty {
                Spacer()
                Text("No se encontraron ventanas abiertas")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 30) {
                        ForEach(windowDiscoveryService.windows) { windowItem in
                            WindowCardView(
                                windowItem: windowItem,
                                appIcon: windowDiscoveryService.icon(for: windowItem.processId),
                                thumbnail: windowDiscoveryService.thumbnail(for: windowItem.id)
                            )
                        }
                    }
                    .padding(.horizontal, 44)
                    .padding(.vertical, 28)
                }
            }
        }
    }

    private var headerView: some View {
        HStack {
            Text("Atlas")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)

            Text("· \(windowDiscoveryService.windows.count) ventanas")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))

            Spacer()

            Text("Esc para salir")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 44)
        .padding(.top, 28)
        .padding(.bottom, 12)
    }
}
