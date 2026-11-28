import Foundation

struct SpaceInfo: Identifiable, Hashable, Sendable {
    let id: Int
    let index: Int
    let name: String
    let isCurrent: Bool
    let isFullScreen: Bool
    let displayIdentifier: String
}
