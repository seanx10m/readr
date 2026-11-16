import AppKit
import QuartzCore

/// A transparent, click-through window that covers one screen, floats above everything
/// (full-screen apps included) and follows the user to every Space.
///
/// Draw into `canvas`. Its geometry is flipped so sublayer frames use the same y-down
/// axis as CoreGraphics global coordinates: convert with `canvasPoint(fromGlobal:)`.
@MainActor
public final class OverlayWindow: NSPanel {
    public let canvas = CALayer()
    public private(set) var globalFrame: CGRect = .zero

    public init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Visible to screen recordings on purpose, so bugs can be captured. ScreenGrab
        // leaves Readr's own windows out of OCR captures, so this never pollutes reading.

        // Layer-BACKED view with the canvas as a sublayer. A layer-HOSTING view
        // (`view.layer = canvas`) renders nothing in this borderless transparent panel on
        // macOS 26: the bar was laid out but never drawn.
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        canvas.isGeometryFlipped = true
        canvas.frame = view.bounds
        view.layer?.addSublayer(canvas)
        contentView = view
        place(on: screen)
    }

    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }

    /// Moves the overlay onto `screen` (call again after display changes).
    public func place(on screen: NSScreen) {
        setFrame(screen.frame, display: false)
        canvas.frame = CGRect(origin: .zero, size: screen.frame.size)
        globalFrame = Self.globalFrame(of: screen)
    }

    /// A point in global CoreGraphics coordinates (origin top-left of the main display,
    /// y down) expressed in this overlay's canvas.
    public func canvasPoint(fromGlobal p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - globalFrame.minX, y: p.y - globalFrame.minY)
    }

    /// `screen.frame` (AppKit, y up) converted to global CoreGraphics coordinates (y down).
    public static func globalFrame(of screen: NSScreen) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        return CGRect(x: f.minX, y: mainHeight - f.maxY, width: f.width, height: f.height)
    }

    /// The screen whose global frame contains `p`, falling back to the main screen.
    public static func screen(containingGlobal p: CGPoint) -> NSScreen? {
        NSScreen.screens.first { globalFrame(of: $0).contains(p) } ?? NSScreen.screens.first
    }
}
