import AppKit
import Foundation

/// Dispara vibración táctil en trackpads con Force Touch / Taptic Engine.
@MainActor
final class HapticFeedbackService {
    func perform(style: HapticFeedbackStyle) {
        switch style {
        case .off:
            return
        case .subtle:
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .firm:
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }
}
