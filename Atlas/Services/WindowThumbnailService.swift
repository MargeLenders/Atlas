import AppKit
import CoreGraphics
import OSLog
import ScreenCaptureKit

struct WindowThumbnailService {
    private let logger = Logger(subsystem: "com.jadeOsprey.Atlas", category: "WindowThumbnail")
    private let maxThumbnailWidth: CGFloat = 1100
    private let maxThumbnailHeight: CGFloat = 760

    func captureThumbnail(for scWindow: SCWindow) async -> CGImage? {
        let contentFilter = SCContentFilter(desktopIndependentWindow: scWindow)
        let configuration = makeConfiguration(for: scWindow.frame.size)

        do {
            let output = try await SCScreenshotManager.captureScreenshot(
                contentFilter: contentFilter,
                configuration: configuration
            )
            return output.sdrImage
        } catch {
            logger.debug(
                "No se pudo capturar miniatura de ventana \(scWindow.windowID, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    private func makeConfiguration(for windowSize: CGSize) -> SCScreenshotConfiguration {
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        configuration.ignoreShadows = true
        configuration.dynamicRange = .sdr

        let safeWidth = max(windowSize.width, 1)
        let safeHeight = max(windowSize.height, 1)
        let widthScale = maxThumbnailWidth / safeWidth
        let heightScale = maxThumbnailHeight / safeHeight
        let scale = min(widthScale, heightScale, 2.0)

        configuration.width = max(Int((safeWidth * scale).rounded()), 1)
        configuration.height = max(Int((safeHeight * scale).rounded()), 1)
        return configuration
    }
}
