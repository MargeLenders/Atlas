import SwiftUI

/// Modal con galería de plantillas listas para usar, filtrable por categoría y búsqueda.
struct AutomationTemplatesSheet: View {
    let targetAppScope: AppScope?
    let onSelectTemplate: (AutomationTemplate) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: AutomationTemplateCategory? = nil
    @State private var searchText = ""

    private var filteredTemplates: [AutomationTemplate] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return AutomationTemplate.catalog.filter { template in
            if let selectedCategory, template.category != selectedCategory {
                return false
            }
            guard !query.isEmpty else { return true }
            return template.localizedName.localizedCaseInsensitiveContains(query)
                || template.localizedSubtitle.localizedCaseInsensitiveContains(query)
                || template.trigger.badgeText.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Plantillas base")
                    .font(.title2.weight(.semibold))
                Text(headerSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Buscador
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Buscar plantilla…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
            )

            // Filtro de categorías
            HStack(spacing: 6) {
                categoryChip(title: String(localized: "Todas"), isSelected: selectedCategory == nil) {
                    selectedCategory = nil
                }
                ForEach(AutomationTemplateCategory.allCases) { category in
                    categoryChip(title: category.displayName, isSelected: selectedCategory == category) {
                        selectedCategory = category
                    }
                }
            }

            // Lista de plantillas
            ScrollView {
                LazyVStack(spacing: 8) {
                    if filteredTemplates.isEmpty {
                        Text("No hay plantillas que coincidan con tu búsqueda.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                    } else {
                        ForEach(filteredTemplates) { template in
                            templateRow(template)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 280, maxHeight: 360)

            HStack {
                Text("Después de añadirla puedes ajustar el disparador, la app o sus pasos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Cerrar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }

    private var headerSubtitle: String {
        if let targetAppScope, case .specificApp(_, let appName) = targetAppScope {
            return String(localized: "Elige una plantilla lista para usar en \(appName).")
        }
        return String(localized: "Elige una plantilla lista para usar y personalízala a tu gusto.")
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
    }

    private func templateRow(_ template: AutomationTemplate) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: template.category.systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(template.localizedName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(template.trigger.badgeText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }

                Text(template.localizedSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button("Usar") {
                onSelectTemplate(template)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
        )
    }
}

#if DEBUG
#Preview("Plantillas base") {
    AutomationTemplatesSheet(targetAppScope: nil, onSelectTemplate: { _ in })
}
#endif
