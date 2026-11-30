import AppKit
import ApplicationServices
import Foundation
import OSLog

/// Lee en vivo la jerarquía de la barra de menús de cualquier app abierta mediante Accesibilidad.
struct AppMenuInspectorService: Sendable {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "AppMenuInspector")
    private let maxDepth = 5
    private let maxItems = 2000

    func fetchMenuItems(for bundleIdentifier: String) async -> [MenuBarItemInfo] {
        guard AXIsProcessTrusted() else {
            logger.warning("Sin permiso de Accesibilidad para leer la barra de menús.")
            return []
        }

        let runningApp = await MainActor.run {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
        }

        guard let processId = runningApp?.processIdentifier else {
            return []
        }

        return await fetchMenuItems(processId: processId)
    }

    func fetchMenuItems(processId: pid_t) async -> [MenuBarItemInfo] {
        guard AXIsProcessTrusted() else {
            return []
        }

        return await Task.detached(priority: .userInitiated) {
            self.collectMenuItemsSynchronously(processId: processId)
        }.value
    }

    nonisolated private func collectMenuItemsSynchronously(processId: pid_t) -> [MenuBarItemInfo] {
        let appElement = AXUIElementCreateApplication(processId)
        AXUIElementSetMessagingTimeout(appElement, 0.8)

        guard let menuBar = copyAxElement(from: appElement, attribute: kAXMenuBarAttribute) else {
            return []
        }

        let topLevelItems = copyAxChildren(from: menuBar)
        var collected: [MenuBarItemInfo] = []

        for (index, barItem) in topLevelItems.enumerated() {
            guard collected.count < maxItems else { break }

            let title = copyStringAttribute(from: barItem, attribute: kAXTitleAttribute)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            // Omitir el menú de Apple (primer ítem) o títulos vacíos
            if index == 0 && (title == "Apple" || title == "" || title.isEmpty) {
                continue
            }
            guard !title.isEmpty else { continue }

            let submenus = copyAxChildren(from: barItem)
            for submenu in submenus {
                collectMenuChildren(
                    from: submenu,
                    prefixPath: [title],
                    depth: 1,
                    into: &collected
                )
            }
        }

        return collected
    }

    nonisolated private func collectMenuChildren(
        from menuElement: AXUIElement,
        prefixPath: [String],
        depth: Int,
        into collected: inout [MenuBarItemInfo]
    ) {
        guard depth <= maxDepth, collected.count < maxItems else {
            return
        }

        let children = copyAxChildren(from: menuElement)
        for child in children {
            guard collected.count < maxItems else { break }

            let rawTitle = copyStringAttribute(from: child, attribute: kAXTitleAttribute)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawTitle.isEmpty else { continue }

            let currentPath = prefixPath + [rawTitle]
            let subChildren = copyAxChildren(from: child)
            let submenuElement = subChildren.first { element in
                copyStringAttribute(from: element, attribute: kAXRoleAttribute) == (kAXMenuRole as String)
            }

            if let submenuElement {
                collectMenuChildren(
                    from: submenuElement,
                    prefixPath: currentPath,
                    depth: depth + 1,
                    into: &collected
                )
            } else {
                let isEnabled = copyBoolAttribute(from: child, attribute: kAXEnabledAttribute) ?? true
                collected.append(MenuBarItemInfo(path: currentPath, isEnabled: isEnabled))
            }
        }
    }

    nonisolated private func copyAxElement(from element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    nonisolated private func copyAxChildren(from element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard result == .success, let children = value as? [AXUIElement] else {
            return []
        }
        return children
    }

    nonisolated private func copyStringAttribute(from element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? String
    }

    nonisolated private func copyBoolAttribute(from element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? Bool
    }
}
