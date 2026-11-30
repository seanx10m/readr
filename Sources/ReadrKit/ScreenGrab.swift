import AppKit
import ScreenCaptureKit

/// Non-interactive screen capture of a region, with Readr's own windows left out so
/// overlays never end up in what we read. Needs Screen Recording permission.
public enum ScreenGrab {
    /// Window numbers of Readr windows that must stay in captures, so the pacer can read
    /// the first-run tutorial's practice text. Readr's overlays stay excluded.
    nonisolated(unsafe) public static var keptWindowNumbers: Set<Int> = []

    public enum Failure: Error { case noDisplay, emptyRegion }

    /// Captures `globalRect` (CoreGraphics global points, y down), clipped to the display
    /// that contains its center. Returns the image and the rect it actually covers.
    /// `includingReadr` keeps Readr's overlays in the picture (demo recordings only).
    public static func capture(globalRect: CGRect, includingReadr: Bool = false) async throws -> (image: CGImage, rect: CGRect) {
        let content = try await shareableContent()
        let center = CGPoint(x: globalRect.midX, y: globalRect.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(center) }) ?? content.displays.first else {
            throw Failure.noDisplay
        }
        let rect = globalRect.intersection(display.frame)
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { throw Failure.emptyRegion }

        let pid = ProcessInfo.processInfo.processIdentifier
        let mine = includingReadr ? [] : content.applications.filter { $0.processID == pid }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: includingReadr ? [] : content.windows.filter { keptWindowNumbers.contains(Int($0.windowID)) })
        let scale = CGFloat(filter.pointPixelScale)

        let config = SCStreamConfiguration()
        config.sourceRect = rect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        config.width = Int(rect.width * scale)
        config.height = Int(rect.height * scale)
        config.showsCursor = false
        config.captureResolution = .best

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return (image, rect)
    }

    // Listing shareable content costs tens of milliseconds; reuse it briefly.
    nonisolated(unsafe) private static var cached: (content: SCShareableContent, at: Date)?

    private static func shareableContent() async throws -> SCShareableContent {
        if let c = cached, Date().timeIntervalSince(c.at) < 5 { return c.content }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        cached = (content, Date())
        return content
    }
}
