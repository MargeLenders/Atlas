import CoreGraphics

protocol WindowFocusing: Sendable {
    func raiseWindow(windowId: CGWindowID, processId: pid_t) -> Bool
}
