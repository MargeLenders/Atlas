import CoreGraphics
import Darwin
import Foundation
import OSLog

/// Implementación aislada que consulta y mueve ventanas entre Spaces mediante símbolos privados de SkyLight.
/// Si Apple cambia o elimina algún símbolo en una actualización de macOS, falla en silencio
/// registrando el problema en el log para que Atlas siga funcionando sin crashear.
final class SkyLightSpacesProvider: SpacesProviding, @unchecked Sendable {
    private typealias MainConnectionIdFunction = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFunction = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindowsFunction = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias MoveWindowsToManagedSpaceFunction = @convention(c) (Int32, CFArray, Int) -> Void
    private typealias ModifyWindowsSpacesFunction = @convention(c) (Int32, CFArray, CFArray) -> Void

    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "PrivateAPI.Spaces")
    private let allSpacesMask: Int32 = 0x7

    private let skyLightHandle: UnsafeMutableRawPointer?
    private let mainConnectionIdFn: MainConnectionIdFunction?
    private let copyManagedDisplaySpacesFn: CopyManagedDisplaySpacesFunction?
    private let copySpacesForWindowsFn: CopySpacesForWindowsFunction?
    private let moveWindowsToManagedSpaceFn: MoveWindowsToManagedSpaceFunction?
    private let addWindowsToSpacesFn: ModifyWindowsSpacesFunction?
    private let removeWindowsFromSpacesFn: ModifyWindowsSpacesFunction?

    init() {
        let frameworkPath = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        let handle = dlopen(frameworkPath, RTLD_LAZY)
        self.skyLightHandle = handle

        guard let handle else {
            logger.error("No se pudo abrir SkyLight.framework; Atlas continuará sin indicador de Space.")
            self.mainConnectionIdFn = nil
            self.copyManagedDisplaySpacesFn = nil
            self.copySpacesForWindowsFn = nil
            self.moveWindowsToManagedSpaceFn = nil
            self.addWindowsToSpacesFn = nil
            self.removeWindowsFromSpacesFn = nil
            return
        }

        self.mainConnectionIdFn = Self.loadSymbol(
            named: "SLSMainConnectionID",
            fallback: "CGSMainConnectionID",
            from: handle,
            as: MainConnectionIdFunction.self,
            logger: logger
        )
        self.copyManagedDisplaySpacesFn = Self.loadSymbol(
            named: "SLSCopyManagedDisplaySpaces",
            fallback: "CGSCopyManagedDisplaySpaces",
            from: handle,
            as: CopyManagedDisplaySpacesFunction.self,
            logger: logger
        )
        self.copySpacesForWindowsFn = Self.loadSymbol(
            named: "SLSCopySpacesForWindows",
            fallback: "CGSCopySpacesForWindows",
            from: handle,
            as: CopySpacesForWindowsFunction.self,
            logger: logger
        )
        self.moveWindowsToManagedSpaceFn = Self.loadSymbol(
            named: "SLSMoveWindowsToManagedSpace",
            fallback: "CGSMoveWindowsToManagedSpace",
            from: handle,
            as: MoveWindowsToManagedSpaceFunction.self,
            logger: logger
        )
        self.addWindowsToSpacesFn = Self.loadSymbol(
            named: "SLSAddWindowsToSpaces",
            fallback: "CGSAddWindowsToSpaces",
            from: handle,
            as: ModifyWindowsSpacesFunction.self,
            logger: logger
        )
        self.removeWindowsFromSpacesFn = Self.loadSymbol(
            named: "SLSRemoveWindowsFromSpaces",
            fallback: "CGSRemoveWindowsFromSpaces",
            from: handle,
            as: ModifyWindowsSpacesFunction.self,
            logger: logger
        )
    }

    deinit {
        if let skyLightHandle {
            dlclose(skyLightHandle)
        }
    }

    func fetchSpaces() -> [SpaceInfo] {
        guard let mainConnectionIdFn, let copyManagedDisplaySpacesFn else {
            logger.warning("Símbolos de Spaces no disponibles; devolviendo lista vacía.")
            return []
        }

        let connectionId = mainConnectionIdFn()
        guard let rawDisplays = copyManagedDisplaySpacesFn(connectionId)?.takeRetainedValue() as? [[String: Any]] else {
            logger.warning("SLSCopyManagedDisplaySpaces no devolvió datos válidos.")
            return []
        }

        var result: [SpaceInfo] = []
        var desktopCounter = 0

        for displayEntry in rawDisplays {
            let displayIdentifier = displayEntry["Display Identifier"] as? String ?? "Main"
            let currentSpaceDict = displayEntry["Current Space"] as? [String: Any]
            let currentSpaceId = (currentSpaceDict?["ManagedSpaceID"] as? NSNumber)?.intValue
            let rawSpaces = displayEntry["Spaces"] as? [[String: Any]] ?? []

            for spaceDict in rawSpaces {
                guard let managedSpaceId = (spaceDict["ManagedSpaceID"] as? NSNumber)?.intValue else {
                    continue
                }

                let spaceType = (spaceDict["type"] as? NSNumber)?.intValue ?? 0
                let isFullScreen = (spaceType == 4)

                let spaceIndex: Int
                let spaceName: String
                if isFullScreen {
                    spaceIndex = result.count + 1
                    spaceName = "Pantalla completa"
                } else {
                    desktopCounter += 1
                    spaceIndex = desktopCounter
                    spaceName = "Escritorio \(desktopCounter)"
                }

                let info = SpaceInfo(
                    id: managedSpaceId,
                    index: spaceIndex,
                    name: spaceName,
                    isCurrent: managedSpaceId == currentSpaceId,
                    isFullScreen: isFullScreen,
                    displayIdentifier: displayIdentifier
                )
                result.append(info)
            }
        }

        return result
    }

    func spaceIds(for windowId: CGWindowID) -> [Int] {
        guard let mainConnectionIdFn, let copySpacesForWindowsFn else {
            return []
        }

        let connectionId = mainConnectionIdFn()
        let windowArray = [NSNumber(value: windowId)] as CFArray
        guard let rawSpaces = copySpacesForWindowsFn(connectionId, allSpacesMask, windowArray)?.takeRetainedValue() as? [NSNumber] else {
            return []
        }

        return rawSpaces.map(\.intValue)
    }

    func moveWindow(windowId: CGWindowID, toSpaceId targetSpaceId: Int) -> Bool {
        guard let mainConnectionIdFn else {
            return false
        }

        let connectionId = mainConnectionIdFn()
        let previousSpaces = spaceIds(for: windowId)
        if previousSpaces == [targetSpaceId] {
            return true
        }

        let windowArray = [NSNumber(value: windowId)] as CFArray

        if let moveWindowsToManagedSpaceFn {
            moveWindowsToManagedSpaceFn(connectionId, windowArray, targetSpaceId)
            if spaceIds(for: windowId).contains(targetSpaceId) {
                print("[Atlas] Ventana \(windowId) movida al Space \(targetSpaceId) vía SLSMoveWindowsToManagedSpace.")
                logger.info("Ventana \(windowId, privacy: .public) movida al Space \(targetSpaceId, privacy: .public) vía SLSMoveWindowsToManagedSpace.")
                return true
            }
        }

        if let addWindowsToSpacesFn, let removeWindowsFromSpacesFn {
            let targetArray = [NSNumber(value: targetSpaceId)] as CFArray
            addWindowsToSpacesFn(connectionId, windowArray, targetArray)

            let oldSpaces = previousSpaces.filter { $0 != targetSpaceId }
            if !oldSpaces.isEmpty {
                let oldArray = oldSpaces.map { NSNumber(value: $0) } as CFArray
                removeWindowsFromSpacesFn(connectionId, windowArray, oldArray)
            }

            if spaceIds(for: windowId).contains(targetSpaceId) {
                print("[Atlas] Ventana \(windowId) movida al Space \(targetSpaceId) vía SLSAdd/RemoveWindowsToSpaces.")
                logger.info("Ventana \(windowId, privacy: .public) movida al Space \(targetSpaceId, privacy: .public) vía SLSAdd/RemoveWindowsToSpaces.")
                return true
            }
        }

        print("[Atlas] macOS bloqueó mover la ventana \(windowId) al Space \(targetSpaceId) (spaces actuales: \(spaceIds(for: windowId))).")
        logger.warning("macOS bloqueó mover la ventana \(windowId, privacy: .public) al Space \(targetSpaceId, privacy: .public).")
        return false
    }

    private static func loadSymbol<T>(
        named primaryName: String,
        fallback fallbackName: String,
        from handle: UnsafeMutableRawPointer,
        as type: T.Type,
        logger: Logger
    ) -> T? {
        if let pointer = dlsym(handle, primaryName) {
            return unsafeBitCast(pointer, to: type)
        }
        if let fallbackPointer = dlsym(handle, fallbackName) {
            return unsafeBitCast(fallbackPointer, to: type)
        }
        logger.warning("Símbolo privado no encontrado: \(primaryName, privacy: .public) / \(fallbackName, privacy: .public)")
        return nil
    }
}
