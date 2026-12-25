import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Ventana principal unificada de Atlas: barra superior con interruptor maestro,
/// barra lateral con filtros y apps, lista central de automatizaciones e inspector derecho (o Ajustes).
struct AtlasSettingsView: View {
    enum SidebarDestination: Hashable {
        case all
        case category(AutomationTriggerCategory)
        case app(AppScope)
        case settings
    }

    @Bindable var controller: AtlasMenuBarController

    @State private var selectedDestination: SidebarDestination
    @State private var selectedAutomationId: UUID?
    @State private var searchText = ""
    @State private var isShowingAddAppSheet = false
    @State private var isShowingTemplatesSheet = false
    @State private var duplicatingToAppAutomationId: UUID?

    init(
        controller: AtlasMenuBarController,
        initialDestination: SidebarDestination = .all
    ) {
        self.controller = controller
        self._selectedDestination = State(initialValue: initialDestination)
    }

    private var store: AutomationStore {
        controller.automationStore
    }

    private var specificAppScopes: [AppScope] {
        var uniqueByKey: [String: AppScope] = [:]
        for automation in store.automations {
            if case .specificApp = automation.appScope {
                uniqueByKey[automation.appScope.groupKey] = automation.appScope
            }
        }
        return uniqueByKey.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private var existingAppBundleIds: Set<String> {
        Set(specificAppScopes.compactMap(\.bundleIdentifier))
    }

    private var filteredAutomations: [AtlasAutomation] {
        let base: [AtlasAutomation]
        switch selectedDestination {
        case .all, .settings:
            base = store.automations
        case .category(let category):
            base = store.automations.filter { $0.trigger.category == category }
        case .app(let appScope):
            base = store.automations.filter { $0.appScope.groupKey == appScope.groupKey }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }

        return base.filter { automation in
            automation.name.localizedCaseInsensitiveContains(query)
                || automation.appScope.displayName.localizedCaseInsensitiveContains(query)
                || automation.trigger.badgeText.localizedCaseInsensitiveContains(query)
        }
    }

    private struct AutomationAppGroup: Identifiable {
        let id: String
        let appScope: AppScope
        let items: [AtlasAutomation]
    }

    private var groupedAutomations: [AutomationAppGroup] {
        let grouped = Dictionary(grouping: filteredAutomations) { $0.appScope.groupKey }
        return grouped.compactMap { key, items -> AutomationAppGroup? in
            guard let scope = items.first?.appScope else { return nil }
            let sorted = items.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return AutomationAppGroup(id: key, appScope: scope, items: sorted)
        }
        .sorted { lhs, rhs in
            switch (lhs.appScope, rhs.appScope) {
            case (.allApps, .allApps): return false
            case (.allApps, _): return false
            case (_, .allApps): return true
            default:
                return lhs.appScope.displayName.localizedCaseInsensitiveCompare(rhs.appScope.displayName) == .orderedAscending
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            Divider()

            HStack(spacing: 0) {
                sidebarColumn
                    .frame(width: 220)
                    .clipped()

                Divider()

                if selectedDestination == .settings {
                    AtlasGeneralSettingsView(controller: controller)
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                } else {
                    middleListColumn
                        .frame(minWidth: 310, idealWidth: 360, maxWidth: 420)
                        .clipped()

                    Divider()

                    rightInspectorColumn
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            controller.refreshPermissions()
            ensureValidSelection()
        }
        .onChange(of: selectedDestination) { _, _ in
            ensureValidSelection()
        }
        .onChange(of: searchText) { _, _ in
            ensureValidSelection()
        }
        .sheet(isPresented: $isShowingAddAppSheet) {
            AddAppPickerSheet(existingAppBundleIds: existingAppBundleIds) { chosenAppScope in
                let created = store.addAutomation(triggerCategory: .keyboard, appScope: chosenAppScope)
                selectedDestination = .app(chosenAppScope)
                selectedAutomationId = created.id
            }
        }
        .sheet(isPresented: $isShowingTemplatesSheet) {
            let currentAppScope: AppScope? = {
                if case .app(let scope) = selectedDestination { return scope }
                return nil
            }()
            AutomationTemplatesSheet(targetAppScope: currentAppScope) { template in
                let created = store.addAutomation(from: template, appScope: currentAppScope)
                if case .category(let category) = selectedDestination,
                   category != created.trigger.category {
                    selectedDestination = .all
                }
                selectedAutomationId = created.id
            }
        }
        .sheet(
            isPresented: Binding(
                get: { duplicatingToAppAutomationId != nil },
                set: { isPresented in
                    if !isPresented { duplicatingToAppAutomationId = nil }
                }
            )
        ) {
            if let sourceId = duplicatingToAppAutomationId {
                AddAppPickerSheet(
                    existingAppBundleIds: existingAppBundleIds,
                    title: String(localized: "Duplicar en otra app"),
                    subtitle: String(localized: "Elige la app destino para esta copia de la automatización."),
                    confirmButtonVerb: String(localized: "Duplicar en"),
                    infoBannerOverride: String(localized: "La copia conservará el mismo disparador y pasos, pero aplicada solo a la app elegida.")
                ) { targetScope in
                    if let copy = store.duplicateAutomation(id: sourceId, targetAppScope: targetScope) {
                        selectedDestination = .app(targetScope)
                        selectedAutomationId = copy.id
                    }
                    duplicatingToAppAutomationId = nil
                }
            }
        }
        .background {
            Button("") {
                guard selectedDestination != .settings,
                      let selectedId = selectedAutomationId,
                      let copy = store.duplicateAutomation(id: selectedId) else {
                    return
                }
                selectedAutomationId = copy.id
            }
            .keyboardShortcut("d", modifiers: .command)
            .opacity(0)
        }
    }

    // MARK: - Barra superior

    private var topHeaderBar: some View {
        ZStack {
            Text("Atlas")
                .font(.headline)

            HStack {
                Spacer()
                HStack(spacing: 8) {
                    Text(controller.isAtlasActive ? "Atlas activo" : "Atlas pausado")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(controller.isAtlasActive ? .primary : .secondary)

                    Toggle(
                        "Atlas activo",
                        isOn: Binding(
                            get: { controller.isAtlasActive },
                            set: { controller.setAtlasActive($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
        }
        .padding(.leading, 76)
        .padding(.trailing, 16)
        .frame(height: 38)
        .background(.bar)
    }

    // MARK: - Columna 1: Sidebar

    private var sidebarColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Buscador
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Buscar", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sidebarRow(
                        title: String(localized: "Todas"),
                        count: store.automations.count,
                        destination: .all
                    )

                    ForEach(AutomationTriggerCategory.allCases) { category in
                        sidebarRow(
                            title: category.sidebarTitle,
                            count: store.count(for: category),
                            destination: .category(category)
                        )
                    }

                    Text("Apps")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.top, 16)
                        .padding(.bottom, 4)

                    sidebarRow(
                        title: String(localized: "Todas las apps"),
                        count: store.automations.filter { $0.appScope == .allApps }.count,
                        destination: .app(.allApps)
                    )

                    ForEach(specificAppScopes, id: \.groupKey) { appScope in
                        sidebarRow(
                            title: appScope.displayName,
                            count: store.automations.filter { $0.appScope.groupKey == appScope.groupKey }.count,
                            destination: .app(appScope)
                        )
                    }

                    Button {
                        isShowingAddAppSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.caption.weight(.semibold))
                            Text("Añadir app")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .padding(.horizontal, 10)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Button {
                    selectedDestination = .settings
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: controller.hasAccessibilityPermission ? "checkmark" : "exclamationmark.triangle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(controller.hasAccessibilityPermission ? .green : .orange)
                        Text(controller.hasAccessibilityPermission ? "Permisos al día" : "Falta Accesibilidad")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(controller.hasAccessibilityPermission ? .green : .orange)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    selectedDestination = .settings
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline)
                        Text("Ajustes")
                            .font(.subheadline.weight(selectedDestination == .settings ? .semibold : .medium))
                        Spacer()
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selectedDestination == .settings ? Color.primary.opacity(0.09) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func sidebarRow(
        title: String,
        count: Int,
        destination: SidebarDestination
    ) -> some View {
        let isSelected = selectedDestination == destination
        return Button {
            selectedDestination = destination
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Columna 2: Lista central

    private var middleListColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            middleHeader
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if selectedDestination == .category(.gesture) {
                        liveTrackpadDetectorCard
                    }

                    if filteredAutomations.isEmpty {
                        emptyListState
                    } else if shouldGroupByApp {
                        ForEach(groupedAutomations) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    AtlasAppScopeIcon(appScope: group.appScope, size: 15)
                                    Text(group.appScope.displayName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 4)

                                ForEach(group.items) { automation in
                                    automationRow(automation)
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 8) {
                            ForEach(filteredAutomations.sorted {
                                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                            }) { automation in
                                automationRow(automation)
                            }
                        }
                    }

                    if selectedDestination == .category(.gesture) {
                        Button {
                            createAutomation(category: .gesture)
                        } label: {
                            Label("Nuevo gesto", systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                                        )
                                        .foregroundStyle(.primary.opacity(0.2))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var shouldGroupByApp: Bool {
        if case .app = selectedDestination {
            return false
        }
        if selectedDestination == .category(.gesture) || selectedDestination == .category(.corner) {
            return false
        }
        return true
    }

    private var middleHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            if case .app(let appScope) = selectedDestination {
                AtlasAppScopeIcon(appScope: appScope, size: 26)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(middleTitle)
                    .font(.title3.weight(.bold))

                if let subtitle = middleSubtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            newAutomationButton
        }
    }

    private var middleTitle: String {
        switch selectedDestination {
        case .all:
            return String(localized: "Automatizaciones")
        case .category(let category):
            return category.sidebarTitle
        case .app(let appScope):
            return appScope.displayName
        case .settings:
            return String(localized: "Ajustes")
        }
    }

    private var middleSubtitle: String? {
        if case .app = selectedDestination {
            let total = filteredAutomations.count
            let active = filteredAutomations.filter(\.isEnabled).count
            let totalLabel = total == 1
                ? String(localized: "1 automatización")
                : String(localized: "\(total) automatizaciones")
            let activeLabel = active == 1
                ? String(localized: "1 activa")
                : String(localized: "\(active) activas")
            return "\(totalLabel) · \(activeLabel)"
        }
        return nil
    }

    @ViewBuilder
    private var newAutomationButton: some View {
        switch selectedDestination {
        case .category(let category):
            Button {
                createAutomation(category: category)
            } label: {
                Label("Nueva", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

        default:
            Menu {
                ForEach(AutomationTriggerCategory.allCases) { category in
                    Button {
                        createAutomation(category: category)
                    } label: {
                        Label(category.sidebarTitle, systemImage: category.systemImage)
                    }
                }

                Divider()

                Button {
                    isShowingTemplatesSheet = true
                } label: {
                    Label("Desde plantilla…", systemImage: "sparkles.rectangle.stack")
                }
            } label: {
                Label("Nueva", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
            }
            .menuStyle(.borderedButton)
            .tint(Color.accentColor)
            .fixedSize()
        }
    }

    private var liveTrackpadDetectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: controller.isTrackpadAvailable ? "rectangle.and.hand.point.up.left" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(controller.isTrackpadAvailable ? Color.accentColor : .orange)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.isTrackpadAvailable ? "Detector multitouch" : "Trackpad no disponible")
                        .font(.subheadline.weight(.semibold))
                    Text(controller.isTrackpadAvailable
                         ? "Escucha swipes de 3, 4 y 5 dedos, taps, TipTap y pinch en segundo plano."
                         : "Conecta un Magic Trackpad o usa el trackpad integrado del MacBook.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(controller.isAtlasActive ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)

                if let lastGesture = controller.lastDetectedGesture {
                    Text("Detectado: \(lastGesture.displayName)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                } else {
                    Text(controller.isAtlasActive ? "Esperando un gesto en el trackpad…" : "Atlas está pausado")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func automationRow(_ automation: AtlasAutomation) -> some View {
        let isSelected = selectedAutomationId == automation.id
        let hasConflict = store.conflictingAutomation(for: automation) != nil

        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hasConflict ? Color.orange.opacity(0.16) : Color.primary.opacity(0.06))
                    .frame(width: 30, height: 30)

                Image(systemName: hasConflict ? "exclamationmark.triangle" : automation.trigger.category.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hasConflict ? .orange : .secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(automation.name.isEmpty ? "Sin nombre" : automation.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(automation.isEnabled ? .primary : .secondary)
                    .lineLimit(2)

                if hasConflict {
                    Text("En conflicto con otra automatización")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if !automation.isEnabled {
                    Text("\(automation.stepsCountLabel) · desactivada")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if selectedDestination == .category(.gesture) || selectedDestination == .category(.corner) {
                    Text("\(automation.stepsCountLabel) · \(automation.appScope.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(automation.stepsCountLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            triggerBadge(for: automation.trigger)

            Toggle(
                "Activar",
                isOn: Binding(
                    get: { automation.isEnabled },
                    set: { isEnabled in
                        if let idx = store.automations.firstIndex(where: { $0.id == automation.id }) {
                            store.automations[idx].isEnabled = isEnabled
                        }
                    }
                )
            )
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.11) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.28) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedAutomationId = automation.id
        }
        .contextMenu {
            Button("Duplicar") {
                if let copy = store.duplicateAutomation(id: automation.id) {
                    selectedAutomationId = copy.id
                }
            }
            Button("Duplicar en otra app…") {
                duplicatingToAppAutomationId = automation.id
            }
            Divider()
            Button("Eliminar", role: .destructive) {
                deleteAutomation(id: automation.id)
            }
        }
    }

    @ViewBuilder
    private func triggerBadge(for trigger: AutomationTrigger) -> some View {
        switch trigger {
        case .keyboard(let keyCombo):
            if let keyCombo {
                KeycapBadgeView(keyCombo: keyCombo, size: .compact)
            } else {
                Text("Sin atajo")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.6), in: Capsule())
            }
        case .gesture, .corner:
            Text(trigger.badgeText)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
                )
        }
    }

    private var emptyListState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("Sin automatizaciones aquí")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Pulsa «+ Nueva» para crear una automatización o arranca desde una plantilla.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)

            Button {
                isShowingTemplatesSheet = true
            } label: {
                Label("Explorar plantillas", systemImage: "sparkles.rectangle.stack")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
    }

    // MARK: - Columna 3: Inspector

    @ViewBuilder
    private var rightInspectorColumn: some View {
        if let selectedId = selectedAutomationId,
           let currentAutomation = store.automations.first(where: { $0.id == selectedId }) {
            AutomationInspectorView(
                automation: Binding(
                    get: {
                        store.automations.first(where: { $0.id == selectedId }) ?? currentAutomation
                    },
                    set: { updated in
                        if let idx = store.automations.firstIndex(where: { $0.id == selectedId }) {
                            store.automations[idx] = updated
                        }
                    }
                ),
                conflictingAutomation: store.conflictingAutomation(for: currentAutomation),
                menuWaitTimeoutSeconds: store.executionSettings.menuWaitTimeoutSeconds,
                availableApps: specificAppScopes,
                onTest: {
                    if let current = store.automations.first(where: { $0.id == selectedId }) {
                        controller.testAutomation(current)
                    }
                },
                onDuplicate: {
                    if let copy = store.duplicateAutomation(id: selectedId) {
                        selectedAutomationId = copy.id
                    }
                },
                onDelete: {
                    deleteAutomation(id: selectedId)
                },
                onOpenTrackpadSettings: {
                    controller.openTrackpadSettings()
                },
                onRecordingStateChanged: { isRecording in
                    controller.setRecordingShortcut(isRecording)
                }
            )
            .id(selectedId)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "sidebar.right")
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
                Text("Selecciona una automatización")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("Elige una de la lista o crea una nueva para editar su disparador y pasos.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 260)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    // MARK: - Acciones auxiliares

    private func createAutomation(category: AutomationTriggerCategory) {
        let targetScope: AppScope
        if case .app(let scope) = selectedDestination {
            targetScope = scope
        } else {
            targetScope = .allApps
        }
        let created = store.addAutomation(triggerCategory: category, appScope: targetScope)
        selectedAutomationId = created.id
    }

    private func deleteAutomation(id: UUID) {
        store.deleteAutomation(id: id)
        if selectedAutomationId == id {
            selectedAutomationId = filteredAutomations.first?.id
        }
    }

    private func ensureValidSelection() {
        guard selectedDestination != .settings else { return }
        if let selectedId = selectedAutomationId,
           filteredAutomations.contains(where: { $0.id == selectedId }) {
            return
        }
        selectedAutomationId = filteredAutomations.first?.id
    }
}

// MARK: - Pantalla de Ajustes (Mockup 5)

private struct AtlasGeneralSettingsView: View {
    @Bindable var controller: AtlasMenuBarController

    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false
    @State private var launchAtLoginMessage: String?
    @State private var pendingRestorePayload: AtlasUnifiedBackupPayload?
    @State private var isShowingRestoreConfirmation = false

    private var store: AutomationStore {
        controller.automationStore
    }

    private var appVersionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Atlas \(version) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ajustes")
                        .font(.title2.weight(.bold))
                    Text("Arranque, tiempos de ejecución, copias de seguridad y permisos de Atlas.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .top, spacing: 16) {
                    // Columna izquierda: Arranque + Ejecución de secuencias
                    VStack(spacing: 16) {
                        startupCard
                        executionSettingsCard
                    }
                    .frame(maxWidth: .infinity)

                    // Columna derecha: Copia de seguridad + Permisos + Footer
                    VStack(spacing: 16) {
                        backupCard
                        permissionsCard

                        HStack {
                            Text(appVersionLabel)
                            Spacer()
                            Text("macOS · Apple Silicon")
                        }
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            controller.refreshPermissions()
            controller.refreshLaunchAtLoginStatus()
        }
        .alert("¿Restaurar copia de seguridad?", isPresented: $isShowingRestoreConfirmation) {
            Button("Cancelar", role: .cancel) {
                pendingRestorePayload = nil
            }
            Button("Restaurar", role: .destructive) {
                if let payload = pendingRestorePayload {
                    controller.applyBackup(payload)
                    feedbackIsError = false
                    feedbackMessage = "Respaldo restaurado: \(payload.automations.count) automatizaciones."
                }
                pendingRestorePayload = nil
            }
        } message: {
            if let payload = pendingRestorePayload {
                Text("Se guardará una copia automática de tu configuración actual y luego se restaurarán las \(payload.automations.count) automatizaciones del respaldo.")
            }
        }
    }

    private var startupCard: some View {
        settingsCard(title: "Arranque") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Abrir Atlas al iniciar sesión")
                            .font(.subheadline.weight(.semibold))
                        Text("Arranca en segundo plano al encender el Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(
                        "Abrir al iniciar sesión",
                        isOn: Binding(
                            get: { controller.isLaunchAtLoginEnabled },
                            set: { enabled in
                                launchAtLoginMessage = controller.setLaunchAtLogin(enabled: enabled)
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }

                if let launchAtLoginMessage {
                    Text(launchAtLoginMessage)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Divider()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mostrar ícono en la barra de menús")
                            .font(.subheadline.weight(.semibold))
                        Text("Si lo ocultas, vuelve a abrir Atlas desde Aplicaciones o Spotlight para entrar a Ajustes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle(
                        "Mostrar ícono en la barra de menús",
                        isOn: Binding(
                            get: { controller.isMenuBarIconVisible },
                            set: { controller.setMenuBarIconVisible($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
            }
        }
    }

    private var trackpadHapticsCard: some View {
        settingsCard(title: "Trackpad") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vibración háptica")
                            .font(.subheadline.weight(.semibold))
                        Text("Toque táctil del Taptic Engine al disparar gestos o esquinas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Probar") {
                        controller.testHapticFeedback()
                    }
                    .controlSize(.small)
                    .disabled(store.executionSettings.trackpadHapticStyle == .off)
                }

                Picker(
                    "Vibración háptica",
                    selection: Binding(
                        get: { store.executionSettings.trackpadHapticStyle },
                        set: { newStyle in
                            store.executionSettings.trackpadHapticStyle = newStyle
                            if newStyle != .off {
                                controller.testHapticFeedback(style: newStyle)
                            }
                        }
                    )
                ) {
                    ForEach(HapticFeedbackStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var executionSettingsCard: some View {
        settingsCard(title: "Ejecución de secuencias") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pausa mínima entre pasos")
                            .font(.subheadline.weight(.semibold))
                        Text("Tiempo breve para que la app actualice sus menús.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    inlineNumericControl(
                        valueText: "\(store.executionSettings.minimumInterStepDelayMs) ms",
                        canDecrement: store.executionSettings.minimumInterStepDelayMs > 20,
                        canIncrement: store.executionSettings.minimumInterStepDelayMs < 1_000,
                        onDecrement: {
                            store.executionSettings.minimumInterStepDelayMs = max(20, store.executionSettings.minimumInterStepDelayMs - 20)
                        },
                        onIncrement: {
                            store.executionSettings.minimumInterStepDelayMs = min(1_000, store.executionSettings.minimumInterStepDelayMs + 20)
                        }
                    )
                }

                Divider()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Espera máxima por un menú")
                            .font(.subheadline.weight(.semibold))
                        Text("Si el menú no aparece a tiempo, el paso falla.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    inlineNumericControl(
                        valueText: "\(store.executionSettings.menuWaitTimeoutSeconds) s",
                        canDecrement: store.executionSettings.menuWaitTimeoutSeconds > 1,
                        canIncrement: store.executionSettings.menuWaitTimeoutSeconds < 10,
                        onDecrement: {
                            store.executionSettings.menuWaitTimeoutSeconds = max(1, store.executionSettings.menuWaitTimeoutSeconds - 1)
                        },
                        onIncrement: {
                            store.executionSettings.menuWaitTimeoutSeconds = min(10, store.executionSettings.menuWaitTimeoutSeconds + 1)
                        }
                    )
                }

                Divider()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Detener al primer fallo")
                            .font(.subheadline.weight(.semibold))
                        Text("Los pasos marcados como opcionales no detienen la secuencia.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(
                        "Detener al primer fallo",
                        isOn: Binding(
                            get: { store.executionSettings.stopOnFirstFailure },
                            set: { store.executionSettings.stopOnFirstFailure = $0 }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
            }
        }
    }

    private var backupSummaryText: String {
        let automationCount = store.automations.count
        let automationLabel = automationCount == 1
            ? String(localized: "1 automatización")
            : String(localized: "\(automationCount) automatizaciones")
        let appsCount = store.uniqueAppsCount
        if appsCount == 0 {
            return String(localized: "Incluye \(automationLabel) y tus ajustes. Formato JSON con número de versión.")
        }
        let appsLabel = appsCount == 1
            ? String(localized: "1 app específica")
            : String(localized: "\(appsCount) apps específicas")
        return String(localized: "Incluye \(automationLabel), \(appsLabel) y tus ajustes. Formato JSON con número de versión.")
    }

    private var backupCard: some View {
        settingsCard(title: "Copia de seguridad") {
            VStack(alignment: .leading, spacing: 12) {
                Text(backupSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        exportBackup()
                    } label: {
                        Label("Exportar…", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        selectBackupToRestore()
                    } label: {
                        Label("Restaurar…", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                }

                Text("Antes de restaurar, Atlas guarda una copia de lo actual.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let feedbackMessage {
                    HStack(spacing: 6) {
                        Image(systemName: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(feedbackIsError ? .orange : .green)
                        Text(feedbackMessage)
                            .font(.caption)
                            .foregroundStyle(feedbackIsError ? .orange : .secondary)
                    }
                }
            }
        }
    }

    private var permissionsCard: some View {
        settingsCard(title: "Permisos") {
            HStack(spacing: 12) {
                Image(systemName: controller.hasAccessibilityPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(controller.hasAccessibilityPermission ? .green : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Accesibilidad")
                        .font(.subheadline.weight(.semibold))
                    Text(controller.hasAccessibilityPermission
                         ? "Leer menús de otras apps, escuchar atajos globales y ejecutar secuencias."
                         : "Pendiente. Hace falta para leer menús, escuchar atajos y ejecutar secuencias.")
                        .font(.caption)
                        .foregroundStyle(controller.hasAccessibilityPermission ? Color.secondary : Color.orange)
                }

                Spacer()

                if controller.hasAccessibilityPermission {
                    Button("Abrir") {
                        controller.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                } else {
                    Button("Conceder") {
                        controller.openAccessibilitySettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private func settingsCard<Content: View>(
        title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(0.09), lineWidth: 1)
        )
    }

    private func inlineNumericControl(
        valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Button(action: onDecrement) {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .frame(width: 24, height: 24)
                    .background(.quaternary.opacity(0.6), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)

            Text(valueText)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 54)

            Button(action: onIncrement) {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .frame(width: 24, height: 24)
                    .background(.quaternary.opacity(0.6), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.title = "Exportar respaldo de Atlas"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "Atlas-Backup-\(formatter.string(from: Date())).json"

        guard panel.runModal() == .OK, let destinationUrl = panel.url else { return }

        do {
            let data = try controller.exportBackupData()
            try data.write(to: destinationUrl, options: [.atomic])
            feedbackIsError = false
            feedbackMessage = "Backup guardado en \(destinationUrl.lastPathComponent)."
        } catch {
            feedbackIsError = true
            feedbackMessage = "No se pudo exportar el backup: \(error.localizedDescription)"
        }
    }

    private func selectBackupToRestore() {
        let panel = NSOpenPanel()
        panel.title = "Seleccionar respaldo de Atlas"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let sourceUrl = panel.url else { return }

        do {
            let data = try Data(contentsOf: sourceUrl)
            let payload = try controller.decodeBackupData(data)
            pendingRestorePayload = payload
            isShowingRestoreConfirmation = true
        } catch {
            feedbackIsError = true
            feedbackMessage = "El archivo no es un respaldo válido de Atlas: \(error.localizedDescription)"
        }
    }
}

#if DEBUG
private enum AtlasPreviewFixtures {
    static func makeController() -> AtlasMenuBarController {
        let outlookScope = AppScope.specificApp(
            bundleIdentifier: "com.microsoft.Outlook",
            appName: "Microsoft Outlook"
        )
        let sampleAutomations: [AtlasAutomation] = [
            AtlasAutomation(
                name: "Marcar leídos y mover a Seguridad",
                appScope: outlookScope,
                trigger: .keyboard(keyCombo: KeyCombo(keyCode: 1, modifiers: [.option, .command])),
                isEnabled: true,
                steps: [
                    SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Marcar todos como leídos"])),
                    SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Mover", "Mover a Seguridad"]))
                ]
            ),
            AtlasAutomation(
                name: "Archivar y pasar al siguiente",
                appScope: outlookScope,
                trigger: .keyboard(keyCombo: KeyCombo(keyCode: 0, modifiers: [.option, .command])),
                isEnabled: true,
                steps: [
                    SequenceStep(kind: .menuAction(menuPath: ["Mensaje", "Archivar"])),
                    SequenceStep(kind: .keystroke(keyCombo: KeyCombo(keyCode: 125, modifiers: [])))
                ]
            ),
            AtlasAutomation(
                name: "Mission Control + Escritorios",
                appScope: .allApps,
                trigger: .gesture(gesture: .fourFingerSwipeUp),
                isEnabled: true,
                steps: [
                    SequenceStep(kind: .systemAction(action: .missionControl))
                ]
            ),
            AtlasAutomation(
                name: "Siguiente Space",
                appScope: .allApps,
                trigger: .gesture(gesture: .tipTapTwoFingersRight),
                isEnabled: true,
                steps: [
                    SequenceStep(kind: .systemAction(action: .nextSpace))
                ]
            ),
            AtlasAutomation(
                name: "Bloquear pantalla rápido",
                appScope: .allApps,
                trigger: .corner(corner: .topRight, action: .click),
                isEnabled: true,
                steps: [
                    SequenceStep(kind: .systemAction(action: .lockScreen))
                ]
            )
        ]
        return AtlasMenuBarController(isPreview: true, previewAutomations: sampleAutomations)
    }
}

#Preview("Todas") {
    AtlasSettingsView(
        controller: AtlasPreviewFixtures.makeController(),
        initialDestination: .all
    )
    .frame(width: 1080, height: 680)
}

#Preview("Gestos de trackpad") {
    AtlasSettingsView(
        controller: AtlasPreviewFixtures.makeController(),
        initialDestination: .category(.gesture)
    )
    .frame(width: 1080, height: 680)
}

#Preview("Ajustes") {
    AtlasSettingsView(
        controller: AtlasPreviewFixtures.makeController(),
        initialDestination: .settings
    )
    .frame(width: 1080, height: 680)
}
#endif

