#!/usr/bin/env swift
// Renders Readr's app icon into an .iconset folder (argument 1). build.sh turns it
// into AppIcon.icns with iconutil.
import Cocoa

func icon(_ px: Int) -> NSImage {
    let s = CGFloat(px)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    defer { img.unlockFocus() }

    // Teal gradient squircle.
    let rect = NSRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
    let shape = NSBezierPath(roundedRect: rect, xRadius: s * 0.19, yRadius: s * 0.19)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.56, blue: 0.64, alpha: 1),
               ending: NSColor(srgbRed: 0.00, green: 0.38, blue: 0.47, alpha: 1))?
        .draw(in: shape, angle: -90)

    // Three lines of "text", the middle one carrying the reading underline.
    let left = rect.minX + s * 0.17, right = rect.maxX - s * 0.17
    let lineH = s * 0.055
    let ys = [rect.midY + s * 0.17, rect.midY, rect.midY - s * 0.17]
    let widths: [CGFloat] = [1.0, 0.82, 0.6]
    for (i, y) in ys.enumerated() {
        let w = (right - left) * widths[i]
        NSColor(white: 1, alpha: i == 1 ? 1 : 0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: left, y: y - lineH / 2, width: w, height: lineH),
                     xRadius: lineH / 2, yRadius: lineH / 2).fill()
    }
    // The pacer underline under the middle line, in pink.
    let ul = NSRect(x: left, y: ys[1] - lineH / 2 - s * 0.05, width: (right - left) * 0.45, height: s * 0.028)
    NSColor(srgbRed: 1.0, green: 0.28, blue: 0.46, alpha: 1).setFill()
    NSBezierPath(roundedRect: ul, xRadius: ul.height / 2, yRadius: ul.height / 2).fill()
    return img
}

let dir = CommandLine.arguments.dropFirst().first ?? "build/Readr.iconset"
try? FileManager.default.removeItem(atPath: dir)
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        guard let tiff = icon(size * scale).tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try! png.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
    }
}
