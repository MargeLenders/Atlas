import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Modal reutilizable para elegir una app abierta o desde /Applications.
struct AddAppPickerSheet: View {
    let existingAppBundleIds: Set<String>
    var title: String = String(localized: "Añadir app")
    var subtitle: String = String(localized: "Elige la app a la que quieres asignar automatizaciones.")
    var confirmButtonVerb: String = String(localized: "Añadir")
    var infoBannerOverride: String? = nil
    let onSelectApp: (AppScope) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var runningApps: [RunningAppOption] = []
    @State private var selectedBundleId: String?

    private struct RunningAppOption: Identifiable, Hashable {
        let bundleIdentifier: String
        let name: String
        let icon: NSImage?

        var id: String { bundleIdentifier }
    }

    private var filteredApps: [RunningAppOption] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return runningApps }
        return runningApps.filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectedApp: RunningAppOption? {
        runningApps.first { $0.bundleIdentifier == selectedBundleId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.semibold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Buscar entre tus apps", text: $searchText)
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

            Text("Abiertas ahora")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView {
                LazyVStack(spacing: 6) {
                    if filteredApps.isEmpty {
                        Text("No hay apps abiertas que coincidan con tu búsqueda.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(filteredApps) { app in
                            appRow(app)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 210, maxHeight: 260)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                Text(infoBannerText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Button {
                    browseApplicationsFolder()
                } label: {
                    Label("Examinar Aplicaciones…", systemImage: "folder")
                }

                Spacer()

                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(primaryButtonTitle) {
                    if let selectedApp {
                        onSelectApp(.specificApp(bundleIdentifier: selectedApp.bundleIdentifier, appName: selectedApp.name))
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedApp == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 470)
        .onAppear {
            loadRunningApps()
        }
    }

    private var infoBannerText: String {
        if let infoBannerOverride {
            return infoBannerOverride
        }
        if let selectedApp {
            return String(localized: "Atlas leerá los menús de \(selectedApp.name) con el permiso de Accesibilidad que ya diste, para que elijas pasos sin escribirlos.")
        }
        return String(localized: "Atlas leerá los menús de la app con el permiso de Accesibilidad, para que elijas pasos sin escribirlos.")
    }

    private var primaryButtonTitle: String {
        if let selectedApp {
            return "\(confirmButtonVerb) \(selectedApp.name)"
        }
        return String(localized: "\(confirmButtonVerb) app")
    }

    private func appRow(_ app: RunningAppOption) -> some View {
        let isSelected = selectedBundleId == app.bundleIdentifier
        let isAlreadyAdded = existingAppBundleIds.contains(app.bundleIdentifier)

        return Button {
            selectedBundleId = app.bundleIdentifier
        } label: {
            HStack(spacing: 12) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 28, height: 28)
                } else {
                    Image(systemName: "app.dashed")
                        .font(.title3)
                        .frame(width: 28, height: 28)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("Abierta")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                } else if isAlreadyAdded {
                    Text("Ya añadida")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.7), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.09) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loadRunningApps() {
        let ownBundleId = Bundle.main.bundleIdentifier
        var seenBundleIds = Set<String>()

        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningAppOption? in
                guard let bundleId = app.bundleIdentifier,
                      bundleId != ownBundleId,
                      !seenBundleIds.contains(bundleId),
                      let name = app.localizedName,
                      !name.isEmpty else {
                    return nil
                }
                seenBundleIds.insert(bundleId)
                return RunningAppOption(bundleIdentifier: bundleId, name: name, icon: app.icon)
            }
            .sorted { lhs, rhs in
                let lhsAdded = existingAppBundleIds.contains(lhs.bundleIdentifier)
                let rhsAdded = existingAppBundleIds.contains(rhs.bundleIdentifier)
                if lhsAdded != rhsAdded {
                    return !lhsAdded
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

        runningApps = apps
        if selectedBundleId == nil {
            selectedBundleId = apps.first(where: { !existingAppBundleIds.contains($0.bundleIdentifier) })?.bundleIdentifier
                ?? apps.first?.bundleIdentifier
        }
    }

    private func browseApplicationsFolder() {
        guard let chosen = AtlasAppFilePicker.chooseApplication(title: String(localized: "Elegir aplicación")) else {
            return
        }
        onSelectApp(.specificApp(bundleIdentifier: chosen.bundleIdentifier, appName: chosen.appName))
        dismiss()
    }
}

/// Helper reutilizable para seleccionar una aplicación `.app` desde el disco.
@MainActor
enum AtlasAppFilePicker {
    struct PickedApp {
        let bundleIdentifier: String
        let appName: String
    }

    static func chooseApplication(title: String) -> PickedApp? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let appUrl = panel.url else {
            return nil
        }

        let bundle = Bundle(url: appUrl)
        let bundleId = bundle?.bundleIdentifier ?? appUrl.path
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appUrl.deletingPathExtension().lastPathComponent

        return PickedApp(bundleIdentifier: bundleId, appName: appName)
    }
}

#if DEBUG
#Preview("Añadir app") {
    AddAppPickerSheet(
        existingAppBundleIds: ["com.microsoft.Outlook"],
        onSelectApp: { _ in }
    )
}
#endif

