import AppKit
import QuartzCore

/// A slim screwdriver drawn at 45 degrees: black handle up and to the right, silver
/// shaft, tip at the bottom-left pointing down at the word. The ferrule takes the
/// pacer color. One set of paths feeds both the overlay and the Settings preview.
enum DriverArt {
    /// Tip to handle end, in line heights. Long enough to read as a tool, short enough
    /// to stay out of the way.
    static func length(lineHeight h: CGFloat) -> CGFloat { max(30, h * 2.4) }
    static func pad(lineHeight h: CGFloat) -> CGFloat { max(3, h * 0.18) }
    static func side(lineHeight h: CGFloat) -> CGFloat {
        length(lineHeight: h) / 2.squareRoot() + pad(lineHeight: h) * 2
    }

    enum Part { case tip, shaft, shine, ferrule, handle, grip }

    /// The parts in a `side` x `side` square, y DOWN (tip at bottom-left), back to front.
    static func parts(side: CGFloat) -> [(Part, CGPath)] {
        let pad = side * 0.1
        let len = (side - pad * 2) * 2.squareRoot()
        let handleW = max(6, len * 0.2), shaftW = max(2.4, len * 0.07)
        let tipEnd = len * 0.08, shaftEnd = len * 0.5, ferruleEnd = len * 0.56
        // Local x runs tip (0) to handle end (len); rotate 45 degrees up-right, then flip
        // to y-down with the tip at the bottom-left corner.
        var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: side)
            .translatedBy(x: pad, y: pad).rotated(by: .pi / 4)
        func rect(_ r: CGRect, radius: CGFloat = 0) -> CGPath {
            CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: &t)
        }
        let tip = CGMutablePath()
        tip.addLines(between: [CGPoint(x: 0, y: -shaftW * 0.35), CGPoint(x: tipEnd, y: -shaftW / 2),
                               CGPoint(x: tipEnd, y: shaftW / 2), CGPoint(x: 0, y: shaftW * 0.35)],
                     transform: t)
        tip.closeSubpath()
        // Flutes along the handle: rounded slots, like a real driver's grip.
        let grip = CGMutablePath()
        let fluteW = handleW * 0.13
        for k in [-1, 0, 1] {
            let y = CGFloat(k) * handleW * 0.27
            grip.addPath(CGPath(roundedRect: CGRect(x: ferruleEnd + handleW * 0.35, y: y - fluteW / 2,
                                                    width: len - ferruleEnd - handleW * 0.8, height: fluteW),
                                cornerWidth: fluteW / 2, cornerHeight: fluteW / 2, transform: &t))
        }
        return [
            (.tip, tip),
            (.shaft, rect(CGRect(x: tipEnd, y: -shaftW / 2, width: shaftEnd - tipEnd, height: shaftW))),
            (.shine, rect(CGRect(x: tipEnd, y: 0, width: shaftEnd - tipEnd, height: shaftW * 0.3))),
            (.ferrule, rect(CGRect(x: shaftEnd, y: -handleW * 0.36, width: ferruleEnd - shaftEnd,
                                   height: handleW * 0.72), radius: 1)),
            (.handle, rect(CGRect(x: ferruleEnd, y: -handleW / 2, width: len - ferruleEnd, height: handleW),
                           radius: handleW / 2)),
            (.grip, grip),
        ]
    }

    static func style(_ part: Part, accent: NSColor) -> (fill: CGColor?, stroke: CGColor?, width: CGFloat) {
        switch part {
        case .tip: (NSColor(white: 0.78, alpha: 1).cgColor, nil, 0)
        case .shaft: (NSColor(white: 0.82, alpha: 1).cgColor, nil, 0)
        case .shine: (NSColor.white.withAlphaComponent(0.55).cgColor, nil, 0)
        case .ferrule: (accent.cgColor, nil, 0)
        case .handle: (NSColor(white: 0.13, alpha: 1).cgColor, NSColor.white.withAlphaComponent(0.3).cgColor, 0.8)
        case .grip: (NSColor.black.cgColor, NSColor.white.withAlphaComponent(0.32).cgColor, 0.6)
        }
    }

    /// Fills `host` (a y-down layer of size side x side) with one shape layer per part.
    static func install(in host: CALayer, side: CGFloat, accent: NSColor) {
        host.sublayers?.forEach { $0.removeFromSuperlayer() }
        host.shadowColor = NSColor.black.cgColor
        host.shadowOpacity = 0.45
        host.shadowRadius = 1.5
        host.shadowOffset = CGSize(width: 0, height: 1)
        for (part, path) in parts(side: side) {
            let l = CAShapeLayer()
            l.frame = CGRect(x: 0, y: 0, width: side, height: side)
            l.path = path
            let s = style(part, accent: accent)
            l.fillColor = s.fill
            l.strokeColor = s.stroke
            l.lineWidth = s.width
            host.addSublayer(l)
        }
    }

    /// The same art as an image, for SwiftUI.
    static func image(side: CGFloat, accent: NSColor) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            g.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                        color: NSColor.black.withAlphaComponent(0.45).cgColor)
            g.beginTransparencyLayer(auxiliaryInfo: nil)
            for (part, path) in parts(side: side) {
                let s = style(part, accent: accent)
                if let f = s.fill { g.addPath(path); g.setFillColor(f); g.fillPath() }
                if let k = s.stroke { g.addPath(path); g.setStrokeColor(k); g.setLineWidth(s.width); g.strokePath() }
            }
            g.endTransparencyLayer()
            return true
        }
    }
}
