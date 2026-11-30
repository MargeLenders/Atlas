import AppKit
import SwiftUI

/// Hoja modal para elegir una opción de menú en vivo desde la app abierta o escribir la ruta manualmente.
struct LiveMenuPickerSheet: View {
    let appScope: AppScope
    let initialPath: [String]
    let onSelectPath: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss

    private let menuInspector = AppMenuInspectorService()

    @State private var mode: PickerMode = .live
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var menuItems: [MenuBarItemInfo] = []
    @State private var statusMessage: String?
    @State private var manualPathText = ""

    private enum PickerMode: CaseIterable {
        case live
        case manual

        var title: String {
            switch self {
            case .live: return String(localized: "Menús en vivo")
            case .manual: return String(localized: "Escribir ruta")
            }
        }
    }

    private var filteredItems: [MenuBarItemInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return menuItems }

        let normalizedQuery = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return menuItems.filter { item in
            item.displayPath
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .contains(normalizedQuery)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(initialPath.isEmpty ? "Agregar opción de menú" : "Editar opción de menú")
                        .font(.headline)
                    Text("App: \(appScope.displayName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("", selection: $mode) {
                    ForEach(PickerMode.allCases, id: \.self) { pickerMode in
                        Text(pickerMode.title).tag(pickerMode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            if mode == .live {
                livePickerContent
            } else {
                manualPickerContent
            }

            HStack {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                if mode == .manual {
                    Button("Guardar ruta") {
                        let parsed = parseManualPath(manualPathText)
                        guard parsed.count >= 2 else { return }
                        onSelectPath(parsed)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(parseManualPath(manualPathText).count < 2)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18)
        .frame(width: 560, height: 470)
        .onAppear {
            if !initialPath.isEmpty {
                manualPathText = initialPath.joined(separator: " > ")
            }
            if case .allApps = appScope {
                mode = .manual
            } else {
                Task {
                    await loadLiveMenus()
                }
            }
        }
    }

    private var livePickerContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Buscar menú (ej. leído, trasladar, carpeta…)", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))

                Button {
                    Task {
                        await loadLiveMenus()
                    }
                } label: {
                    Label("Recargar", systemImage: "arrow.clockwise")
                }
                .disabled(isLoading)
            }

            if isLoading {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView()
                    Text("Leyendo barra de menús de \(appScope.displayName)…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if let statusMessage {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                    Text(statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                    Button("Escribir ruta manualmente") {
                        mode = .manual
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No hay opciones que coincidan con «\(searchText)».")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(filteredItems) { item in
                    Button {
                        onSelectPath(item.path)
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.leafTitle)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(item.displayPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if !item.isEnabled {
                                Text("Deshabilitada ahora")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                )

                Text("Tip: si una opción aparece «Deshabilitada ahora» (por ejemplo sin un correo seleccionado), igual puedes elegirla.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var manualPickerContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Escribe la ruta separando cada nivel con `>` o `→`:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField(
                "Ejemplo: Mensaje > Trasladar a > Carpeta sin seguimiento",
                text: $manualPathText
            )
            .textFieldStyle(.roundedBorder)

            let preview = parseManualPath(manualPathText)
            if preview.count >= 2 {
                HStack(spacing: 6) {
                    Text("Vista previa:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(preview.joined(separator: " → "))
                        .font(.caption.weight(.medium))
                }
                .padding(.top, 4)
            } else {
                Text("Incluye al menos 2 niveles: Menú superior > Opción.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Spacer()
        }
        .padding(.top, 6)
    }

    private func loadLiveMenus() async {
        guard case .specificApp(let bundleIdentifier, let appName) = appScope else {
            statusMessage = "Para leer menús en vivo, elige una app específica en lugar de «Todas las apps»."
            menuItems = []
            return
        }

        isLoading = true
        statusMessage = nil

        let isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
        if !isRunning {
            isLoading = false
            menuItems = []
            statusMessage = "\(appName) no está abierta ahora mismo. Ábrela y pulsa «Recargar», o escribe la ruta manualmente."
            return
        }

        let items = await menuInspector.fetchMenuItems(for: bundleIdentifier)
        isLoading = false
        menuItems = items

        if items.isEmpty {
            statusMessage = "No se pudieron leer los menús de \(appName). Verifica que Atlas tenga permiso de Accesibilidad y que la app esté abierta."
        }
    }

    private func parseManualPath(_ rawText: String) -> [String] {
        rawText
            .replacingOccurrences(of: "→", with: ">")
            .split(separator: ">")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
