import AppKit

/// A small, non-activating, click-through notice in the bottom-right of the active screen.
@MainActor
public enum Toast {
    private static var window: NSWindow?
    private static var generation = 0

    public static func show(_ message: String, success: Bool = true, duration: TimeInterval = 1.6) {
        window?.orderOut(nil)
        generation += 1
        let gen = generation

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
        guard let screen else { return }

        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let pad: CGFloat = 14, glyphW: CGFloat = 22, height: CGFloat = 40, margin: CGFloat = 20
        let textW = ceil((message as NSString).size(withAttributes: [.font: font]).width)
        let width = min(560, max(160, pad + glyphW + textW + pad))

        let frame = NSRect(x: screen.visibleFrame.maxX - width - margin,
                           y: screen.visibleFrame.minY + margin, width: width, height: height)
        let w = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.level = .floating
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]

        let box = NSView(frame: NSRect(origin: .zero, size: frame.size))
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.layer?.backgroundColor = NSColor(white: 0.13, alpha: 0.94).cgColor

        let glyph = NSTextField(labelWithString: success ? "\u{2713}" : "\u{26A0}\u{FE0E}")
        glyph.font = .systemFont(ofSize: 15, weight: .semibold)
        glyph.textColor = success ? NSColor(srgbRed: 0.30, green: 0.85, blue: 0.45, alpha: 1)
                                  : NSColor(srgbRed: 0.98, green: 0.72, blue: 0.25, alpha: 1)
        glyph.frame = NSRect(x: pad, y: (height - 20) / 2, width: glyphW, height: 20)
        box.addSubview(glyph)

        let label = NSTextField(labelWithString: message)
        label.font = font
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: pad + glyphW, y: (height - 18) / 2, width: width - pad * 2 - glyphW, height: 18)
        box.addSubview(label)

        w.contentView = box
        w.alphaValue = 0
        w.orderFrontRegardless()
        window = w
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; w.animator().alphaValue = 1 }

        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard gen == generation else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; w.animator().alphaValue = 0 }) {
                MainActor.assumeIsolated {
                    w.orderOut(nil)
                    if window === w { window = nil }
                }
            }
        }
    }
}
