import AppKit
import Foundation
import Testing
@testable import ReadrSpeak

/// Lays out the karaoke panel offscreen (no window on screen, no speech) in both modes.
/// Set READR_SNAPSHOT_DIR to also write PNGs of each mode there for a visual check:
///   READR_SNAPSHOT_DIR=/tmp/readr-shots swift test --filter PanelLayout
@MainActor @Suite(.serialized) struct PanelLayout {
    static let sample = """
        Readr reads the selection aloud and underlines each word on screen as it goes. \
        Click any word in the panel to read from there, or use the arrows to jump a sentence.
        """

    /// The visible controls in `view`, in its coordinates.
    private func controls(in view: NSView) -> [(view: NSView, frame: NSRect)] {
        var out: [(NSView, NSRect)] = []
        func walk(_ v: NSView) {
            for s in v.subviews where !s.isHidden {
                if s is NSButton || s is NSImageView || s is NSTextField {
                    out.append((s, s.convert(s.bounds, to: view)))
                } else {
                    walk(s)
                }
            }
        }
        walk(view)
        return out
    }

    private func render(_ view: NSView, to name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["READR_SNAPSHOT_DIR"] else { return }
        view.display()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    /// The test process has no Readr icon, so borrow the one ./build.sh made, if any.
    private func useBuiltAppIcon() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let icns = root.appendingPathComponent("build/Readr.app/Contents/Resources/AppIcon.icns")
        if let icon = NSImage(contentsOf: icns) { NSApplication.shared.applicationIconImage = icon }
    }

    @Test(arguments: [false, true])
    func controlsFitInsideThePanelWithoutOverlapping(compact: Bool) throws {
        useBuiltAppIcon()
        // The argument domain wins over saved values and never touches disk.
        UserDefaults.standard.setVolatileDomain([SpeakSettings.compactKey: compact],
                                                forName: UserDefaults.argumentDomain)
        defer {
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            for key in [SpeakSettings.panelFrameKey, SpeakSettings.compactFrameKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        let panel = ReaderPanel()
        panel.load(Self.sample, title: "Selection", source: "T3 Code")
        let view = try #require(panel.contentView)
        view.layoutSubtreeIfNeeded()

        let found = controls(in: view)
        #expect(found.count >= (compact ? 8 : 10))
        for c in found {
            #expect(view.bounds.contains(c.frame), "\(type(of: c.view)) at \(c.frame) leaves \(view.bounds)")
            #expect(c.frame.width > 0 && c.frame.height > 0, "\(type(of: c.view)) has no size")
        }
        for (i, a) in found.enumerated() {
            for b in found[(i + 1)...] {
                #expect(!a.frame.intersects(b.frame),
                        "\(type(of: a.view)) \(a.frame) overlaps \(type(of: b.view)) \(b.frame)")
            }
        }
        try render(view, to: compact ? "panel-compact.png" : "panel-full.png")
    }
}
