import CoreGraphics
import Darwin
import Foundation
import OSLog

/// Implementación aislada que consulta Spaces mediante símbolos privados de SkyLight.
/// Si Apple cambia o elimina algún símbolo en una actualización de macOS, falla en silencio
/// registrando el problema en el log para que Atlas siga funcionando sin indicador de Space.
final class SkyLightSpacesProvider: SpacesProviding, @unchecked Sendable {
    private typealias MainConnectionIdFunction = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFunction = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindowsFunction = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let logger = Logger(subsystem: "com.miguel.Atlas", category: "PrivateAPI.Spaces")
    private let allSpacesMask: Int32 = 0x7

    private let skyLightHandle: UnsafeMutableRawPointer?
    private let mainConnectionIdFn: MainConnectionIdFunction?
    private let copyManagedDisplaySpacesFn: CopyManagedDisplaySpacesFunction?
    private let copySpacesForWindowsFn: CopySpacesForWindowsFunction?

    init() {
        let frameworkPath = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        let handle = dlopen(frameworkPath, RTLD_LAZY)
        self.skyLightHandle = handle

        guard let handle else {
            logger.error("No se pudo abrir SkyLight.framework; Atlas continuará sin indicador de Space.")
            self.mainConnectionIdFn = nil
            self.copyManagedDisplaySpacesFn = nil
            self.copySpacesForWindowsFn = nil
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
