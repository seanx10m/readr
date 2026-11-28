import AppKit
import ReadrKit

/// Finds the lines of text around a point on screen, in any app, by capturing a band of
/// the screen and running on-device OCR. OCR works the same for native apps, browsers,
/// PDFs and Electron apps, which the Accessibility API does not.
enum TextLocator {
    /// Half-height of the band captured around the point, in points.
    static let reach: CGFloat = 360

    static func lines(around p: CGPoint) async -> [PacerLine] {
        guard let screen = await OverlayWindow.screen(containingGlobal: p) else { return [] }
        let display = await OverlayWindow.globalFrame(of: screen)
        let band = CGRect(x: display.minX, y: p.y - reach, width: display.width, height: reach * 2)
        guard let shot = try? await ScreenGrab.capture(globalRect: band) else { return [] }
        let ocr = await Task.detached(priority: .userInitiated) {
            OCR.recognize(shot.image, words: true, fast: true)
        }.value
        return lines(from: ocr, in: shot.rect)
    }

    /// Every word visible in `region` (global points), in OCR reading order, for read-along.
    /// Uses accurate OCR: it runs once per read (and after scrolls), and small UI text
    /// read wrong is exactly what makes alignment miss.
    static func words(in region: CGRect) async -> [ReadAlongAligner.ScreenWord] {
        let shot: (image: CGImage, rect: CGRect)
        do { shot = try await ScreenGrab.capture(globalRect: region) } catch {
            DebugLog.write("read-along", "capture of \(region.integral) failed: \(error)")
            return []
        }
        let ocr = await Task.detached(priority: .userInitiated) {
            OCR.recognize(shot.image, words: true, fast: false)
        }.value
        return ocr.flatMap { line in
            line.words.map { ReadAlongAligner.ScreenWord(text: $0.text, rect: globalRect($0.box, in: shot.rect)) }
        }
    }

    /// The frame (global points) of the frontmost app's frontmost normal window - where the
    /// text being read almost certainly is. Readr's own windows are skipped.
    static func frontmostWindowFrame() -> CGRect? {
        let me = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  front == nil || pid == front,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b), rect.width > 200, rect.height > 100 else { continue }
            return rect
        }
        return nil
    }

    /// A Vision box (normalized, y up) inside capture rect `r`, in global points (y down).
    static func globalRect(_ box: CGRect, in r: CGRect) -> CGRect {
        CGRect(x: r.minX + box.minX * r.width, y: r.minY + (1 - box.maxY) * r.height,
               width: box.width * r.width, height: box.height * r.height)
    }

    /// Converts OCR output (normalized, y up) into pacer lines (global points, y down),
    /// dropping noise and stitching back lines that OCR split at wide gaps.
    static func lines(from ocr: [OCRLine], in r: CGRect) -> [PacerLine] {
        func xr(_ b: CGRect) -> ClosedRange<CGFloat> { (r.minX + b.minX * r.width)...(r.minX + b.maxX * r.width) }
        var out: [PacerLine] = ocr.compactMap { l in
            let top = r.minY + (1 - l.box.maxY) * r.height
            let bottom = r.minY + (1 - l.box.minY) * r.height
            guard bottom - top >= 6, bottom - top <= 90 else { return nil }
            let span = xr(l.box)
            let words = l.words.map { (xr($0.box), $0.text.count) }.sorted { $0.0.lowerBound < $1.0.lowerBound }
            return PacerLine(top: top, bottom: bottom, x0: span.lowerBound, x1: span.upperBound,
                             words: words.map(\.0), chars: words.map(\.1))
        }
        out.sort { $0.mid == $1.mid ? $0.x0 < $1.x0 : $0.mid < $1.mid }
        return merged(out)
    }

    /// Joins fragments on the same baseline separated by less than ~2.5 line heights.
    static func merged(_ lines: [PacerLine]) -> [PacerLine] {
        var result: [PacerLine] = []
        for l in lines {
            if let i = result.lastIndex(where: { abs($0.mid - l.mid) < min($0.height, l.height) * 0.35 }),
               l.x0 > result[i].x1, l.x0 - result[i].x1 < max(result[i].height, l.height) * 2.5 {
                var m = result[i]
                m.top = min(m.top, l.top); m.bottom = max(m.bottom, l.bottom)
                m.x1 = l.x1; m.words += l.words; m.chars += l.chars
                result[i] = m
            } else {
                result.append(l)
            }
        }
        return result
    }
}
