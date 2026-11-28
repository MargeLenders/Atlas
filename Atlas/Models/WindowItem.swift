import CoreGraphics
import Foundation

struct WindowItem: Identifiable, Sendable {
    let id: CGWindowID
    let appName: String
    let bundleIdentifier: String
    let processId: pid_t
    let title: String
    let frame: CGRect
    let isOnScreen: Bool
    let spaceId: Int?
    let spaceLabel: String?
}
