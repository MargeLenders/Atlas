import SwiftUI

struct SpacesStripView: View {
    let spaces: [SpaceInfo]
    let totalWindowCount: Int
    let windowCountBySpaceId: [Int: Int]
    @Binding var selectedSpaceId: Int?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                allSpacesChip

                if !spaces.isEmpty {
                    Divider()
                        .frame(height: 22)
                        .overlay(Color.white.opacity(0.2))
                }

                ForEach(spaces) { space in
                    spaceChip(for: space)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
    }

    private var allSpacesChip: some View {
        let isSelected = (selectedSpaceId == nil)

        return Button {
            selectedSpaceId = nil
        } label: {
            HStack(spacing: 6) {
                Text("Todos")
                    .font(.subheadline.weight(.medium))

                Text("\(totalWindowCount)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(isSelected ? 0.25 : 0.12))
                    )
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.white.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
    }

    private func spaceChip(for space: SpaceInfo) -> some View {
        let isSelected = (selectedSpaceId == space.id)
        let windowCount = windowCountBySpaceId[space.id] ?? 0

        return Button {
            selectedSpaceId = isSelected ? nil : space.id
        } label: {
            HStack(spacing: 7) {
                if space.isCurrent {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                }

                Text(space.name)
                    .font(.subheadline.weight(.medium))

                Text("\(windowCount)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(isSelected ? 0.25 : 0.12))
                    )
            }
            .foregroundStyle(.white.opacity(windowCount > 0 || space.isCurrent || isSelected ? 1.0 : 0.6))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.white.opacity(space.isCurrent ? 0.16 : 0.08))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        space.isCurrent && !isSelected ? Color.white.opacity(0.35) : Color.clear,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
