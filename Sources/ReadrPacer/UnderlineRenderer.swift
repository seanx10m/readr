import AppKit
import QuartzCore
import ReadrKit

/// Draws one rounded bar on whichever screen it belongs to. Shared by the hand-driven
/// pacer and the read-along underline, so both look identical.
@MainActor
final class UnderlineRenderer {
    private static var overlays: [OverlayWindow] = []
    /// Holds the mark; its frame moves (and glides), the shape inside is redrawn to size.
    private let bar = CALayer()
    private let shape = CAShapeLayer()
    private var shapeKey = ""
    /// Whole-line treatments behind the bar: a tinted band, or a dim with a hole cut out.
    private let band = CALayer()
    private let dim = CAShapeLayer()
    /// Chunk jump's faint grey dots above every stop; holds one sublayer per dot.
    private let dots = CALayer()
    /// What the dots were last laid out for, so they are only touched when the text changes.
    private var dotsKey: [CGRect] = []
    private weak var host: OverlayWindow?
    private(set) var isVisible = false

    /// Shows the bar with its top-left at global point (x, y).
    /// `glide` animates the move (seconds); nil moves instantly. `pop` (with no glide) makes
    /// the mark blink in at its new spot instead, so a jump reads as "now here" with no motion.
    /// `line` (global rect of the current line) with a guide other than `.underline` also
    /// draws the band or the spotlight around it.
    func show(x: CGFloat, y: CGFloat, width: CGFloat, weight: CGFloat, colorHex: String,
              glide: TimeInterval? = nil, pop: Bool = false, hop: Bool = false,
              stops: [CGRect] = [], opacity: Float = 0.92,
              line: CGRect? = nil, focus: CGRect? = nil, guide: PacerGuide = .underline, mark: PacerMark = .underline,
              markSize: CGFloat = 1) {
        guard let overlay = Self.overlay(for: CGPoint(x: x + width / 2, y: y)) else { return }
        let appearing = !isVisible
        CATransaction.begin()
        if overlay !== host {
            [dim, band, dots, bar].forEach { $0.removeFromSuperlayer() }
            overlay.canvas.addSublayer(dim)
            overlay.canvas.addSublayer(band)
            overlay.canvas.addSublayer(dots)
            overlay.canvas.addSublayer(bar)
            host = overlay
            dotsKey = []   // canvas coordinates differ per screen
            overlay.orderFrontRegardless()
        }
        if shape.superlayer !== bar { bar.addSublayer(shape) }
        let o = overlay.canvasPoint(fromGlobal: CGPoint(x: x, y: y))
        if let glide, !appearing {
            CATransaction.setAnimationDuration(glide)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.3, 1))
        } else {
            CATransaction.setDisableActions(true)
        }
        let lineTop = line.map { overlay.canvasPoint(fromGlobal: $0.origin).y }
        let frame = Self.markFrame(mark, x: o.x, y: o.y, width: width, weight: weight,
                                   lineTop: lineTop, lineHeight: line?.height, size: markSize)
        let from = (bar.presentation() ?? bar).position
        bar.frame = frame
        if hop, let glide, !appearing {
            // Overrides the implicit straight move with an arc that peaks above the line.
            let to = bar.position
            let rise = min(abs(to.x - from.x) * 0.35, max(8, (line?.height ?? 16) * 0.9))
            let path = CGMutablePath()
            path.move(to: from)
            path.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2, y: min(from.y, to.y) - rise * 2))
            let arc = CAKeyframeAnimation(keyPath: "position")
            arc.path = path
            arc.duration = glide
            arc.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(arc, forKey: "position")
        }
        let key = "\(mark.rawValue) \(colorHex) \(weight) \(frame.size)"
        if key != shapeKey {
            shapeKey = key
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            Self.drawMark(mark, in: shape, size: frame.size, weight: weight * markSize, color: NSColor(hex: colorHex))
            CATransaction.commit()
        }
        layoutLine(focus ?? line, lineHeight: line?.height ?? 0, guide: guide, colorHex: colorHex, on: overlay)
        layoutDots(stops, weight: weight, size: markSize, on: overlay)
        if appearing { [bar, band, dim].forEach { $0.opacity = 0 } }
        let popping = pop && glide == nil && !appearing
        if popping { bar.opacity = 0 }
        CATransaction.commit()
        let bandOpacity: Float = guide == .band && line != nil ? 1 : 0
        let dimOpacity: Float = guide == .spotlight && line != nil ? 1 : 0
        if appearing || bar.opacity != opacity || band.opacity != bandOpacity || dim.opacity != dimOpacity {
            CATransaction.begin()
            CATransaction.setAnimationDuration(appearing ? 0.12 : popping ? Self.popIn : 0.2)
            bar.opacity = opacity
            band.opacity = bandOpacity
            dim.opacity = dimOpacity
            CATransaction.commit()
        }
        isVisible = true
    }

    /// How fast a popped mark fades in at its new stop.
    static let popIn: TimeInterval = 0.07

    func hide() {
        guard isVisible else { return }
        isVisible = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        [bar, band, dim, dots].forEach { $0.opacity = 0 }
        CATransaction.commit()
    }

    /// A small faint grey dot above the middle of each stop (`stops` are global rects: the
    /// stop's x-extent and its line's top and height), so the reader sees every place the mark
    /// will land. Grey and fixed on purpose: they are a map of the page, not a second mark,
    /// so nothing about them changes as the hand moves.
    private func layoutDots(_ stops: [CGRect], weight: CGFloat, size: CGFloat, on overlay: OverlayWindow) {
        dots.opacity = stops.isEmpty ? 0 : Self.dotOpacity
        guard stops != dotsKey else { return }
        dotsKey = stops
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var pool = dots.sublayers ?? []
        while pool.count < stops.count { let l = CALayer(); dots.addSublayer(l); pool.append(l) }
        let color = Self.dotColor
        for (i, l) in pool.enumerated() {
            guard i < stops.count else { l.isHidden = true; continue }
            let r = CGRect(origin: overlay.canvasPoint(fromGlobal: stops[i].origin), size: stops[i].size)
            l.frame = Self.dotFrame(above: r, weight: weight, size: size)
            l.cornerRadius = l.frame.width / 2
            l.backgroundColor = color
            l.isHidden = false
        }
    }

    /// The dot over a stop (both in the same coordinates, y down): centered, just above the line.
    static func dotFrame(above stop: CGRect, weight: CGFloat, size: CGFloat) -> CGRect {
        let d = max(4, weight * 1.3) * size
        let gap = max(2, stop.height * 0.12)
        return CGRect(x: stop.midX - d / 2, y: stop.minY - gap - d, width: d, height: d)
    }

    static let dotOpacity: Float = 0.55
    /// Mid grey reads on light and dark pages alike.
    static let dotColor = NSColor(white: 0.55, alpha: 1).cgColor

    /// Where the mark sits, in canvas points. (x, y) is the underline's top-left; the
    /// line's top and height place the marks that sit above or around the words.
    static func markFrame(_ mark: PacerMark, x: CGFloat, y: CGFloat, width: CGFloat, weight: CGFloat,
                          lineTop: CGFloat?, lineHeight: CGFloat?, size: CGFloat = 1) -> CGRect {
        let h = lineHeight ?? max(12, weight * 5)
        let top = lineTop ?? (y - h)
        let cx = x + width / 2
        switch mark {
        case .underline:
            return CGRect(x: x, y: y, width: max(2, width), height: weight * size)
        case .dot:
            let d = max(6, weight * 2.2) * size
            return CGRect(x: cx - d / 2, y: y, width: d, height: d)
        case .pointer:
            // Sized to the gap between lines, so it never covers the line above.
            let th = max(5, h * 0.36) * size, w = th * 1.5
            return CGRect(x: cx - w / 2, y: top - th - 1, width: w, height: th)
        case .highlight:
            let p = 2 * size
            return CGRect(x: x - p, y: top - p / 2, width: max(4, width + p * 2), height: h + p)
        case .box:
            let p = max(3, weight) * size
            return CGRect(x: x - p, y: top - p, width: max(4, width + p * 2), height: h + p * 2)
        case .driver:
            // Square frame; the tip sits at its bottom-left corner, just above the word.
            let side = DriverArt.side(lineHeight: h * size)
            let pad = DriverArt.pad(lineHeight: h * size)
            return CGRect(x: cx - pad, y: top - side + pad - 1, width: side, height: side)
        }
    }

    private static func drawMark(_ mark: PacerMark, in layer: CAShapeLayer, size: CGSize, weight: CGFloat,
                                 color: NSColor) {
        let r = CGRect(origin: .zero, size: size)
        let path = CGMutablePath()
        layer.frame = r
        layer.lineJoin = .round
        layer.strokeColor = nil
        layer.lineWidth = 0
        layer.fillColor = color.cgColor
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        layer.shadowOpacity = 0
        switch mark {
        case .underline:
            path.addRoundedRect(in: r, cornerWidth: min(weight / 2, r.width / 2), cornerHeight: min(weight / 2, r.height / 2))
        case .dot:
            path.addEllipse(in: r)
        case .pointer:
            // Flipped canvas: y grows downward, so the tip is at the bottom.
            path.move(to: CGPoint(x: r.minX, y: r.minY))
            path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            path.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            path.closeSubpath()
            layer.strokeColor = color.cgColor
            layer.lineWidth = 2   // rounds the corners
        case .highlight:
            layer.fillColor = color.withAlphaComponent(0.32).cgColor
            path.addRoundedRect(in: r, cornerWidth: 3, cornerHeight: 3)
        case .box:
            let lw = max(1.5, weight * 0.6)
            layer.fillColor = nil
            layer.strokeColor = color.cgColor
            layer.lineWidth = lw
            let c = min(5, r.height / 3)
            path.addRoundedRect(in: r.insetBy(dx: lw / 2, dy: lw / 2), cornerWidth: c, cornerHeight: c)
        case .driver:
            layer.fillColor = nil
            DriverArt.install(in: layer, side: size.width, accent: color)
        }
        layer.path = path
    }

    /// The clear rect for a line (or a block of lines, for Spotlight's line window), padded by a
    /// single line's height (not the block's) so
    /// ascenders and descenders stay inside. One rect, so a multi-line hole is one smooth shape.
    static func holeRect(_ r: CGRect, lineHeight: CGFloat) -> CGRect {
        r.insetBy(dx: -max(3, lineHeight * 0.35), dy: -max(3, lineHeight * 0.35))
    }

    static func holeRadius(_ r: CGRect) -> CGFloat { min(6, r.height / 4) }

    /// Places the band and the spotlight's hole on `line`, padded so ascenders and
    /// descenders stay inside. Both follow the bar's animation, so line changes glide.
    private func layoutLine(_ line: CGRect?, lineHeight: CGFloat, guide: PacerGuide, colorHex: String, on overlay: OverlayWindow) {
        guard let line, guide != .underline else { return }
        let o = overlay.canvasPoint(fromGlobal: line.origin)
        let r = Self.holeRect(CGRect(origin: o, size: line.size), lineHeight: lineHeight)
        switch guide {
        case .band:
            band.backgroundColor = NSColor(hex: colorHex).withAlphaComponent(0.22).cgColor
            band.cornerRadius = min(6, r.height / 4)
            band.frame = r
        case .spotlight:
            dim.frame = overlay.canvas.bounds
            dim.fillRule = .evenOdd
            dim.fillColor = NSColor.black.withAlphaComponent(0.55).cgColor
            let path = CGMutablePath()
            path.addRect(overlay.canvas.bounds)
            let radius = Self.holeRadius(r)
            path.addRoundedRect(in: r, cornerWidth: radius, cornerHeight: radius)
            dim.path = path
        case .underline:
            break
        }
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
