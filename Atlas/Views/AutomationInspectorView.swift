import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Inspector derecho unificado para editar una `AtlasAutomation`:
/// Nombre, Disparador (Teclado | Gesto | Esquina), App, Pasos y botón Probar.
struct AutomationInspectorView: View {
    @Binding var automation: AtlasAutomation
    let conflictingAutomation: AtlasAutomation?
    let menuWaitTimeoutSeconds: Int
    let availableApps: [AppScope]
    let onTest: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onOpenTrackpadSettings: () -> Void
    let onRecordingStateChanged: (Bool) -> Void

    @State private var editingMenuStepId: UUID?
    @State private var isAddingMenuStep = false
    @State private var isShowingExcludeAppSheet = false
    @State private var expandedStepIds: Set<UUID> = []
    @State private var draggedStepId: UUID?

    private var triggerCategory: AutomationTriggerCategory {
        automation.trigger.category
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    nameHeaderRow
                    triggerSection
                    appScopeSection
                    stepsSection
                }
                .padding(20)
            }

            Divider()

            bottomTestBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $isAddingMenuStep) {
            LiveMenuPickerSheet(
                appScope: automation.appScope,
                initialPath: []
            ) { selectedPath in
                automation.steps.append(SequenceStep(kind: .menuAction(menuPath: selectedPath)))
            }
        }
        .sheet(
            isPresented: Binding(
                get: { editingMenuStepId != nil },
                set: { isPresented in
                    if !isPresented { editingMenuStepId = nil }
                }
            )
        ) {
            if let stepId = editingMenuStepId,
               let idx = automation.steps.firstIndex(where: { $0.id == stepId }),
               case .menuAction(let currentPath) = automation.steps[idx].kind {
                LiveMenuPickerSheet(
                    appScope: automation.appScope,
                    initialPath: currentPath
                ) { updatedPath in
                    automation.steps[idx].kind = .menuAction(menuPath: updatedPath)
                    editingMenuStepId = nil
                }
            }
        }
        .sheet(isPresented: $isShowingExcludeAppSheet) {
            AddAppPickerSheet(
                existingAppBundleIds: Set(automation.excludedApps.map(\.bundleIdentifier)),
                title: String(localized: "Excluir app"),
                subtitle: String(localized: "Elige una app donde esta regla global NO debe dispararse."),
                confirmButtonVerb: String(localized: "Excluir"),
                infoBannerOverride: String(localized: "Cuando esta app esté en primer plano, Atlas ignorará esta automatización.")
            ) { chosenScope in
                if case .specificApp(let bundleId, let appName) = chosenScope,
                   !automation.excludedApps.contains(where: { $0.bundleIdentifier == bundleId }) {
                    automation.excludedApps.append(
                        ExcludedApp(bundleIdentifier: bundleId, appName: appName)
                    )
                    automation.excludedApps.sort {
                        $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
                    }
                }
            }
        }
    }

    // MARK: - Nombre y menú contextual

    private var nameHeaderRow: some View {
        HStack(spacing: 8) {
            TextField("Nombre de la automatización", text: $automation.name)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(.background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
                )

            Menu {
                Button {
                    onDuplicate()
                } label: {
                    Label("Duplicar", systemImage: "plus.square.on.square")
                }

                Divider()

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background(.background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    // MARK: - Disparador

    private var triggerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Disparador")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            Picker(
                "Tipo de disparador",
                selection: Binding(
                    get: { triggerCategory },
                    set: { newCategory in
                        guard newCategory != triggerCategory else { return }
                        automation.trigger = .defaultTrigger(for: newCategory)
                    }
                )
            ) {
                ForEach(AutomationTriggerCategory.allCases) { category in
                    Text(category.tabTitle).tag(category)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch automation.trigger {
            case .keyboard:
                keyboardTriggerContent
            case .gesture(let gesture, let modifiers):
                gestureTriggerContent(gesture, modifiers: modifiers)
            case .corner(let corner, let action, let modifiers):
                cornerTriggerContent(corner: corner, action: action, modifiers: modifiers)
            }

            if let conflictingAutomation {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Choca con «\(conflictingAutomation.name)» (\(conflictingAutomation.appScope.displayName)).")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 1)
                )
            }
        }
    }

    private var keyboardTriggerContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ShortcutRecorderView(
                keyCombo: Binding(
                    get: { automation.trigger.keyCombo },
                    set: { newCombo in
                        automation.trigger = .keyboard(keyCombo: newCombo)
                    }
                ),
                placeholder: "Pulsa para grabar atajo…",
                requireModifier: true,
                allowClear: true,
                onRecordingStateChanged: onRecordingStateChanged
            )

            if automation.trigger.keyCombo != nil && conflictingAutomation == nil {
                Label("Sin conflictos con otras automatizaciones de Atlas", systemImage: "checkmark")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            }
        }
    }

    private func gestureTriggerContent(
        _ gesture: TrackpadGestureKind,
        modifiers: KeyModifiers
    ) -> some View {
        let visual = gesture.visualComponents
        let fingerCounts = visual.family.supportedFingerCounts
        let directions = visual.family.supportedDirections(forFingerCount: visual.fingerCount)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tipo")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 4) {
                        ForEach(GestureVisualFamily.allCases) { family in
                            let isSelected = visual.family == family
                            Button {
                                let updated = TrackpadGestureKind.fromVisual(
                                    family: family,
                                    fingerCount: visual.fingerCount,
                                    direction: visual.direction
                                )
                                automation.trigger = .gesture(gesture: updated, modifiers: modifiers)
                            } label: {
                                Text(family.displayName)
                                    .font(.caption.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? Color.accentColor : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Dedos")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 6) {
                            ForEach(fingerCounts, id: \.self) { count in
                                let isSelected = visual.fingerCount == count
                                Button {
                                    let updated = TrackpadGestureKind.fromVisual(
                                        family: visual.family,
                                        fingerCount: count,
                                        direction: visual.direction
                                    )
                                    automation.trigger = .gesture(gesture: updated, modifiers: modifiers)
                                } label: {
                                    Text("\(count)")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(isSelected ? .white : .primary)
                                        .frame(width: 32, height: 30)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !directions.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Dirección")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 6) {
                                ForEach(directions) { direction in
                                    let isSelected = visual.direction == direction
                                    Button {
                                        let updated = TrackpadGestureKind.fromVisual(
                                            family: visual.family,
                                            fingerCount: visual.fingerCount,
                                            direction: direction
                                        )
                                        automation.trigger = .gesture(gesture: updated, modifiers: modifiers)
                                    } label: {
                                        Text(direction.symbol)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(isSelected ? .white : .primary)
                                            .padding(.horizontal, directions.count <= 2 && direction.symbol.count > 1 ? 10 : 0)
                                            .frame(minWidth: 32, minHeight: 30)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Divider()

                trackpadModifierPickerRow(modifiers: modifiers) { updatedModifiers in
                    automation.trigger = .gesture(gesture: gesture, modifiers: updatedModifiers)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
            )

            if let systemWarning = automation.trigger.macOSSystemConflictWarning {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .padding(.top, 1)
                        Text(systemWarning)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button("Abrir Ajustes del Sistema") {
                        onOpenTrackpadSettings()
                    }
                    .controlSize(.small)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 1)
                )
            }
        }
    }

    private func cornerTriggerContent(
        corner: TrackpadCorner,
        action: TrackpadCornerAction,
        modifiers: KeyModifiers
    ) -> some View {
        let binding = Binding<TrackpadGestureKind>(
            get: { action == .tap ? corner.tapGesture : corner.clickGesture },
            set: { newGesture in
                automation.trigger = .fromTrackpadGesture(newGesture, modifiers: modifiers)
            }
        )
        return VStack(alignment: .leading, spacing: 12) {
            MiniTrackpadCornerPickerView(gesture: binding)

            trackpadModifierPickerRow(modifiers: modifiers) { updatedModifiers in
                automation.trigger = .corner(corner: corner, action: action, modifiers: updatedModifiers)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    private func trackpadModifierPickerRow(
        modifiers: KeyModifiers,
        onChange: @escaping (KeyModifiers) -> Void
    ) -> some View {
        let options: [(symbol: String, name: String, flag: KeyModifiers)] = [
            ("⌃", "Control", .control),
            ("⌥", "Option", .option),
            ("⇧", "Shift", .shift),
            ("⌘", "Command", .command)
        ]

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Modificador opcional (mantener pulsado)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if !modifiers.isEmpty {
                    Button("Quitar") {
                        onChange([])
                    }
                    .font(.caption2.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }

            HStack(spacing: 6) {
                ForEach(options, id: \.symbol) { option in
                    let isSelected = modifiers.contains(option.flag)
                    Button {
                        var next = modifiers
                        if isSelected {
                            next.remove(option.flag)
                        } else {
                            next.insert(option.flag)
                        }
                        onChange(next)
                    } label: {
                        Text(option.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .frame(width: 34, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(option.name)
                }

                Spacer()

                Text(modifiers.isEmpty ? String(localized: "Sin modificador") : modifiers.displaySymbols)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(modifiers.isEmpty ? .tertiary : .secondary)
            }
        }
    }

    // MARK: - Se aplica en

    private var appScopeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Se aplica en")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            Menu {
                Button {
                    automation.appScope = .allApps
                } label: {
                    Label("Todas las apps", systemImage: "globe")
                }

                if !knownSpecificApps.isEmpty {
                    Divider()
                    ForEach(knownSpecificApps, id: \.groupKey) { scope in
                        Button(scope.displayName) {
                            automation.appScope = scope
                        }
                    }
                }

                Divider()

                Button("Elegir otra app…") {
                    chooseAppFromDisk()
                }
            } label: {
                HStack(spacing: 8) {
                    AtlasAppScopeIcon(appScope: automation.appScope, size: 18)
                    Text(automation.appScope.displayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(.background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)

            if case .allApps = automation.appScope {
                excludedAppsSection
            }
        }
    }

    private var excludedAppsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Excepto en estas apps")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    isShowingExcludeAppSheet = true
                } label: {
                    Label("Excluir app…", systemImage: "plus")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }

            if automation.excludedApps.isEmpty {
                Text("Se dispara en cualquier app activa.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 6) {
                    ForEach(automation.excludedApps) { excluded in
                        HStack(spacing: 8) {
                            AtlasAppScopeIcon(
                                appScope: .specificApp(
                                    bundleIdentifier: excluded.bundleIdentifier,
                                    appName: excluded.appName
                                ),
                                size: 16
                            )

                            Text(excluded.appName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)

                            Spacer()

                            Button {
                                automation.excludedApps.removeAll { $0.bundleIdentifier == excluded.bundleIdentifier }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .help("Quitar exclusión")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.primary.opacity(0.09), lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private var knownSpecificApps: [AppScope] {
        var result: [String: AppScope] = [:]
        for scope in availableApps {
            if case .specificApp = scope {
                result[scope.groupKey] = scope
            }
        }
        if case .specificApp = automation.appScope {
            result[automation.appScope.groupKey] = automation.appScope
        }
        let ownBundleId = Bundle.main.bundleIdentifier
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
            guard let bundleId = running.bundleIdentifier,
                  bundleId != ownBundleId,
                  let name = running.localizedName else { continue }
            if result[bundleId] == nil {
                result[bundleId] = .specificApp(bundleIdentifier: bundleId, appName: name)
            }
        }
        return result.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    // MARK: - Pasos

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pasos")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Menu {
                    Button {
                        isAddingMenuStep = true
                    } label: {
                        Label("Opción de menú de la app", systemImage: "menubar.rectangle")
                    }

                    Menu("Acción del sistema") {
                        ForEach(SystemActionKind.groupedCategories, id: \.title) { category in
                            Section(category.title) {
                                ForEach(category.actions) { action in
                                    Button {
                                        automation.steps.append(
                                            SequenceStep(kind: .systemAction(action: action))
                                        )
                                    } label: {
                                        Label(action.displayName, systemImage: action.systemImage)
                                    }
                                }
                            }
                        }
                    }

                    Button {
                        let newStep = SequenceStep(
                            kind: .keystroke(keyCombo: KeyCombo(keyCode: 13, modifiers: [.command]))
                        )
                        automation.steps.append(newStep)
                        expandedStepIds.insert(newStep.id)
                    } label: {
                        Label("Atajo de teclado", systemImage: "keyboard")
                    }

                    Button {
                        addLaunchAppStep()
                    } label: {
                        Label("Abrir / Alternar app…", systemImage: "app.badge")
                    }

                    Button {
                        let newStep = SequenceStep(kind: .delay(milliseconds: 300))
                        automation.steps.append(newStep)
                        expandedStepIds.insert(newStep.id)
                    } label: {
                        Label("Pausa manual", systemImage: "timer")
                    }
                } label: {
                    Label("Añadir paso", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if automation.steps.isEmpty {
                VStack(spacing: 6) {
                    Text("Aún no hay pasos")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Pulsa «+ Añadir paso» para elegir un menú, acción del sistema o atajo.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(automation.steps.enumerated()), id: \.element.id) { index, step in
                        if index > 0 && isMenuStep(step.kind) {
                            menuWaitConnector
                        } else if index > 0 {
                            Spacer().frame(height: 8)
                        }

                        stepCard(step: step, index: index)
                            .onDrag {
                                draggedStepId = step.id
                                return NSItemProvider(object: step.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [.text],
                                delegate: StepReorderDropDelegate(
                                    targetStepId: step.id,
                                    steps: $automation.steps,
                                    draggedStepId: $draggedStepId
                                )
                            )
                    }
                }
            }
        }
    }

    private func isMenuStep(_ kind: SequenceStepKind) -> Bool {
        if case .menuAction = kind { return true }
        return false
    }

    private var menuWaitConnector: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(.primary.opacity(0.14))
                .frame(width: 1.5, height: 26)
                .padding(.leading, 18)

            Text("Espera a que el menú esté listo · máx. \(menuWaitTimeoutSeconds) s")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stepCard(step: SequenceStep, index: Int) -> some View {
        let isExpanded = expandedStepIds.contains(step.id)
        let isBeingDragged = draggedStepId == step.id

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if automation.steps.count > 1 {
                    Image(systemName: "line.3.horizontal")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .help("Arrastra para reordenar")
                }

                Text("\(index + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(.quaternary.opacity(0.7), in: Circle())

                Text(step.kind.typeLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(stepBadgeColor(step.kind))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(stepBadgeColor(step.kind).opacity(0.14), in: Capsule())

                VStack(alignment: .leading, spacing: 1) {
                    Text(primaryTitle(for: step))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if let subtitle = secondarySubtitle(for: step) {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    handleStepEditTap(step)
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "slider.horizontal.3")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Editar paso")

                Button {
                    automation.steps.removeAll { $0.id == step.id }
                    expandedStepIds.remove(step.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Eliminar paso")
            }

            if isExpanded {
                Divider()
                stepInlineEditor(stepId: step.id, index: index)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isBeingDragged ? Color.accentColor.opacity(0.55) : .primary.opacity(0.1),
                    lineWidth: isBeingDragged ? 1.5 : 1
                )
        )
        .opacity(isBeingDragged ? 0.5 : 1.0)
    }

    @ViewBuilder
    private func stepInlineEditor(stepId: UUID, index: Int) -> some View {
        if let idx = automation.steps.firstIndex(where: { $0.id == stepId }) {
            VStack(alignment: .leading, spacing: 10) {
                switch automation.steps[idx].kind {
                case .menuAction:
                    Button("Elegir opción de menú…") {
                        editingMenuStepId = stepId
                    }
                    .controlSize(.small)

                case .keystroke(let combo):
                    ShortcutRecorderView(
                        keyCombo: Binding(
                            get: { combo },
                            set: { newCombo in
                                if let newCombo {
                                    automation.steps[idx].kind = .keystroke(keyCombo: newCombo)
                                }
                            }
                        ),
                        placeholder: "Grabar atajo…",
                        requireModifier: false,
                        allowClear: false,
                        onRecordingStateChanged: onRecordingStateChanged
                    )

                case .delay(let ms):
                    HStack {
                        Text("Duración:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Stepper(
                            "\(ms) ms",
                            value: Binding(
                                get: { ms },
                                set: { automation.steps[idx].kind = .delay(milliseconds: $0) }
                            ),
                            in: 50...10_000,
                            step: 50
                        )
                        .controlSize(.small)
                    }

                case .systemAction(let currentAction):
                    Picker(
                        "Acción del sistema",
                        selection: Binding(
                            get: { currentAction },
                            set: { automation.steps[idx].kind = .systemAction(action: $0) }
                        )
                    ) {
                        ForEach(SystemActionKind.allCases) { action in
                            Text(action.displayName).tag(action)
                        }
                    }
                    .controlSize(.small)

                case .launchOrToggleApp:
                    Button("Cambiar app…") {
                        pickAppForStep(at: idx)
                    }
                    .controlSize(.small)
                }

                HStack {
                    Toggle(
                        "Opcional (continuar si falla)",
                        isOn: Binding(
                            get: { automation.steps[idx].continueOnFailure },
                            set: { automation.steps[idx].continueOnFailure = $0 }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    Spacer()

                    if index > 0 {
                        Button {
                            automation.steps.swapAt(index, index - 1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .buttonStyle(.borderless)
                        .help("Subir paso")
                    }

                    if index < automation.steps.count - 1 {
                        Button {
                            automation.steps.swapAt(index, index + 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .buttonStyle(.borderless)
                        .help("Bajar paso")
                    }
                }
            }
        }
    }

    private func handleStepEditTap(_ step: SequenceStep) {
        if case .menuAction = step.kind, !expandedStepIds.contains(step.id) {
            editingMenuStepId = step.id
            return
        }
        if expandedStepIds.contains(step.id) {
            expandedStepIds.remove(step.id)
        } else {
            expandedStepIds.insert(step.id)
        }
    }

    private func primaryTitle(for step: SequenceStep) -> String {
        switch step.kind {
        case .menuAction(let path):
            return path.last ?? String(localized: "Sin ruta de menú")
        case .keystroke(let combo):
            return String(localized: "Pulsar \(combo.displayString)")
        case .delay(let ms):
            return String(localized: "Esperar \(ms) ms")
        case .systemAction(let action):
            return action.displayName
        case .launchOrToggleApp(_, let appName):
            return String(localized: "Abrir / Alternar \(appName)")
        }
    }

    private func secondarySubtitle(for step: SequenceStep) -> String? {
        switch step.kind {
        case .menuAction(let path) where path.count >= 2:
            return path.dropLast().joined(separator: " → ")
        default:
            return step.continueOnFailure ? String(localized: "Opcional") : nil
        }
    }

    private func stepBadgeColor(_ kind: SequenceStepKind) -> Color {
        switch kind {
        case .menuAction: return .blue
        case .systemAction: return .blue
        case .keystroke: return .purple
        case .launchOrToggleApp: return .green
        case .delay: return .orange
        }
    }

    // MARK: - Botón inferior Probar

    private var bottomTestBar: some View {
        Button {
            onTest()
        } label: {
            Label(
                triggerCategory == .gesture ? "Probar gesto" : "Probar automatización",
                systemImage: "play.fill"
            )
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(automation.steps.isEmpty)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers de apps

    private func chooseAppFromDisk() {
        let panel = NSOpenPanel()
        panel.title = "Elegir aplicación"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let appUrl = panel.url else { return }
        let bundle = Bundle(url: appUrl)
        let bundleId = bundle?.bundleIdentifier ?? appUrl.path
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appUrl.deletingPathExtension().lastPathComponent
        automation.appScope = .specificApp(bundleIdentifier: bundleId, appName: appName)
    }

    private func addLaunchAppStep() {
        let panel = NSOpenPanel()
        panel.title = "Elegir app para abrir o alternar"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let appUrl = panel.url else { return }
        let bundle = Bundle(url: appUrl)
        let bundleId = bundle?.bundleIdentifier ?? appUrl.path
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appUrl.deletingPathExtension().lastPathComponent
        automation.steps.append(
            SequenceStep(kind: .launchOrToggleApp(bundleIdentifier: bundleId, appName: appName))
        )
    }

    private func pickAppForStep(at index: Int) {
        let panel = NSOpenPanel()
        panel.title = "Elegir app"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let appUrl = panel.url else { return }
        let bundle = Bundle(url: appUrl)
        let bundleId = bundle?.bundleIdentifier ?? appUrl.path
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appUrl.deletingPathExtension().lastPathComponent
        automation.steps[index].kind = .launchOrToggleApp(bundleIdentifier: bundleId, appName: appName)
    }
}

/// Ícono reutilizable para representar `AppScope` (globo para todas las apps o ícono real de la app).
struct AtlasAppScopeIcon: View {
    let appScope: AppScope
    var size: CGFloat = 18

    var body: some View {
        switch appScope {
        case .allApps:
            Image(systemName: "globe")
                .font(.system(size: size * 0.78, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        case .specificApp(let bundleId, _):
            if let icon = appIcon(for: bundleId) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
            }
        }
    }

    private func appIcon(for bundleIdentifier: String) -> NSImage? {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first,
           let icon = running.icon {
            return icon
        }
        if let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: appUrl.path)
        }
        return nil
    }
}

/// Delegado de arrastrar y soltar para reordenar pasos en vivo dentro del inspector.
private struct StepReorderDropDelegate: DropDelegate {
    let targetStepId: UUID
    @Binding var steps: [SequenceStep]
    @Binding var draggedStepId: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggedId = draggedStepId,
              draggedId != targetStepId,
              let fromIndex = steps.firstIndex(where: { $0.id == draggedId }),
              let toIndex = steps.firstIndex(where: { $0.id == targetStepId }) else {
            return
        }

        withAnimation(.snappy(duration: 0.2)) {
            steps.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedStepId = nil
        return true
    }

    func dropExited(info: DropInfo) {
        // Se mantiene `draggedStepId` mientras el usuario sigue arrastrando entre tarjetas
    }
}
