import AppKit
import QuartzCore
import ReadrKit

/// Draws one rounded bar on whichever screen it belongs to. Shared by the hand-driven
/// pacer and the read-along underline, so both look identical.
@MainActor
final class UnderlineRenderer {
    private static var overlays: [OverlayWindow] = []
    private let bar = CALayer()
    private weak var host: OverlayWindow?
    private(set) var isVisible = false

    /// Shows the bar with its top-left at global point (x, y).
    /// `glide` animates the move (seconds); nil moves instantly.
    func show(x: CGFloat, y: CGFloat, width: CGFloat, weight: CGFloat, colorHex: String,
              glide: TimeInterval? = nil, opacity: Float = 0.92) {
        guard let overlay = Self.overlay(for: CGPoint(x: x + width / 2, y: y)) else { return }
        let appearing = !isVisible
        CATransaction.begin()
        if overlay !== host {
            bar.removeFromSuperlayer()
            overlay.canvas.addSublayer(bar)
            host = overlay
            overlay.orderFrontRegardless()
        }
        bar.backgroundColor = NSColor(hex: colorHex).cgColor
        bar.cornerRadius = weight / 2
        let o = overlay.canvasPoint(fromGlobal: CGPoint(x: x, y: y))
        if let glide, !appearing {
            CATransaction.setAnimationDuration(glide)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.3, 1))
        } else {
            CATransaction.setDisableActions(true)
        }
        bar.frame = CGRect(x: o.x, y: o.y, width: max(2, width), height: weight)
        if appearing { bar.opacity = 0 }
        CATransaction.commit()
        if appearing || bar.opacity != opacity {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            bar.opacity = opacity
            CATransaction.commit()
        }
        isVisible = true
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        bar.opacity = 0
        CATransaction.commit()
    }

    private static func overlay(for p: CGPoint) -> OverlayWindow? {
        if overlays.count != NSScreen.screens.count
            || zip(overlays, NSScreen.screens).contains(where: { $0.globalFrame != OverlayWindow.globalFrame(of: $1) }) {
            overlays.forEach { $0.orderOut(nil) }
            overlays = NSScreen.screens.map { OverlayWindow(screen: $0) }
        }
        return overlays.first { $0.globalFrame.contains(p) } ?? overlays.first
    }
}
