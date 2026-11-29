import CoreGraphics

protocol SpacesProviding: Sendable {
    func fetchSpaces() -> [SpaceInfo]
    func spaceIds(for windowId: CGWindowID) -> [Int]
    func moveWindow(windowId: CGWindowID, toSpaceId targetSpaceId: Int) -> Bool
}
