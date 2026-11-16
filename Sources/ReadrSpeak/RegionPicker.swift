import AppKit

/// Drag a box over the screen and get its rect back.
///
/// Readr draws its own picker instead of using `screencapture -i` because it needs to
/// know WHERE the box is: the read-along underline puts each spoken word back on the
/// real screen. One borderless, non-activating panel covers each display, so the
/// frontmost app keeps focus. Esc or a right click cancels; a click without a drag
/// cancels too.
@MainActor
final class RegionPicker {
    /// The picked rect in global CoreGraphics points (origin top-left, y down), or nil.
    static func pick() async -> CGRect? {
        await withCheckedContinuation { cont in
            let picker = RegionPicker { cont.resume(returning: $0) }
            active = picker
            picker.show()
        }
    }

    private static var active: RegionPicker?   // keeps the picker alive while it is up

    private let done: (CGRect?) -> Void
    private var windows: [PickerWindow] = []
    private var start: NSPoint?
    /// The selection in AppKit global coordinates (origin bottom-left of the main display).
    private(set) var selection: NSRect?

    private init(done: @escaping (CGRect?) -> Void) {
        self.done = done
    }

    private func show() {
        for screen in NSScreen.screens {
            let w = PickerWindow(screen: screen, picker: self)
            windows.append(w)
            w.orderFrontRegardless()
        }
        let mouse = NSEvent.mouseLocation
        (windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    func began(at p: NSPoint) {
        start = p
        selection = NSRect(origin: p, size: .zero)
        redraw()
    }

    func dragged(to p: NSPoint) {
        guard let s = start else { return }
        selection = NSRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
        redraw()
    }

    func ended() {
        guard let sel = selection, sel.width >= 4, sel.height >= 4 else { return finish(nil) }
        // AppKit global (y up from the main display's bottom) -> CoreGraphics global (y down from its top).
        let mainHeight = NSScreen.screens.first?.frame.height ?? sel.maxY
        finish(CGRect(x: sel.minX, y: mainHeight - sel.maxY, width: sel.width, height: sel.height))
    }

    func cancel() { finish(nil) }

    private func redraw() { windows.forEach { $0.contentView?.needsDisplay = true } }

    private func finish(_ rect: CGRect?) {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        Self.active = nil
        NSCursor.arrow.set()
        done(rect)
    }
}

private final class PickerWindow: NSPanel {
    init(screen: NSScreen, picker: RegionPicker) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        setFrame(screen.frame, display: false)
        contentView = PickerView(picker: picker)
    }

    override var canBecomeKey: Bool { true }
}

private final class PickerView: NSView {
    private weak var picker: RegionPicker?

    init(picker: RegionPicker) {
        self.picker = picker
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseDown(with event: NSEvent) { picker?.began(at: NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { picker?.dragged(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { picker?.ended() }
    override func rightMouseDown(with event: NSEvent) { picker?.cancel() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { picker?.cancel() }   // Esc
    }

    override func draw(_ dirty: NSRect) {
        guard let window else { return }
        // The selection in this view's coordinates.
        let sel = picker?.selection.map { window.convertFromScreen($0) }.map { convert($0, from: nil) }

        let dim = NSBezierPath(rect: bounds)
        if let sel { dim.append(NSBezierPath(rect: sel)); dim.windingRule = .evenOdd }
        NSColor(white: 0, alpha: 0.22).setFill()
        dim.fill()

        guard let sel, sel.width > 0 || sel.height > 0 else { return }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: sel.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()

        // Size label under the bottom-right corner, kept inside the screen.
        let label = "\(Int(sel.width)) \u{00D7} \(Int(sel.height))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attrs)
        var box = NSRect(x: sel.maxX - size.width - 10, y: sel.minY - size.height - 10,
                         width: size.width + 10, height: size.height + 4)
        box.origin.x = max(bounds.minX + 4, min(box.origin.x, bounds.maxX - box.width - 4))
        if box.minY < bounds.minY + 4 { box.origin.y = sel.minY + 6 }
        NSColor(white: 0, alpha: 0.7).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        label.draw(at: NSPoint(x: box.minX + 5, y: box.minY + 2), withAttributes: attrs)
    }
}
