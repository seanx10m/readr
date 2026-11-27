import AppKit
import ReadrKit
import Testing
@testable import ReadrPacer

struct TextLocatorTests {
    @Test func convertsNormalizedBoxesToGlobalYDown() {
        // A line in the top quarter of a 1000x400 band starting at (100, 200).
        let ocr = [OCRLine(text: "hello world", box: CGRect(x: 0.1, y: 0.75, width: 0.5, height: 0.05),
                           words: [OCRWord(text: "hello", box: CGRect(x: 0.1, y: 0.75, width: 0.2, height: 0.05)),
                                   OCRWord(text: "world", box: CGRect(x: 0.35, y: 0.75, width: 0.25, height: 0.05))])]
        let lines = TextLocator.lines(from: ocr, in: CGRect(x: 100, y: 200, width: 1000, height: 400))
        #expect(lines.count == 1)
        let l = lines[0]
        #expect(abs(l.top - 280) < 0.01)      // 200 + (1 - 0.8) * 400
        #expect(abs(l.bottom - 300) < 0.01)   // 200 + (1 - 0.75) * 400
        #expect(abs(l.x0 - 200) < 0.01)
        #expect(l.words.count == 2)
    }

    @Test func stitchesSplitFragmentsButKeepsColumns() {
        let a = PacerLine(top: 0, bottom: 20, x0: 0, x1: 200, words: [])
        let b = PacerLine(top: 1, bottom: 21, x0: 230, x1: 400, words: [])   // same line, small gap
        let col = PacerLine(top: 0, bottom: 20, x0: 600, x1: 900, words: []) // far away: another column
        let merged = TextLocator.merged([a, b, col])
        #expect(merged.count == 2)
        #expect(merged[0].x1 == 400)
    }

    /// End to end without the screen: render a paragraph, OCR it, build pacer lines, and
    /// check the guide reads it line by line with a swipe and a carriage return.
    @Test func ocrOfRenderedTextDrivesTheEngine() throws {
        let text = """
        Your eyes do not glide across a line of text.
        They hop in short jumps and rest on a word.
        A finger under the line gives the eye an anchor.
        You set the pace and the eye follows along.
        """
        let size = CGSize(width: 900, height: 260)
        let image = try #require(render(text, size: size))
        let ocr = OCR.recognize(image, words: true, fast: true)
        let lines = TextLocator.lines(from: ocr, in: CGRect(origin: .zero, size: size))
        #expect(lines.count == 4)
        #expect(lines.allSatisfy { $0.words.count >= 8 })

        let first = try #require(lines.first)
        var tuning = PacerTuning(); tuning.pushToNextLine = false  // this checks the swing-back return
        var e = try #require(PacerEngine(lines: lines, at: CGPoint(x: first.x0 + 2, y: first.mid),
                                         tuning: tuning, time: 0))
        var t = 0.0
        func stroke(_ dx: CGFloat, _ steps: Int) {
            for _ in 0..<steps { t += 0.008; e.move(dx: dx / CGFloat(steps), dy: 0, time: t) }
        }
        stroke(500, 40)
        #expect(e.lock == 0)
        stroke(-500, 25)
        #expect(e.lock == 1)
    }

    private func render(_ text: String, size: CGSize) -> CGImage? {
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(.white); ctx.fill(CGRect(origin: .zero, size: size))
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
        let style = NSMutableParagraphStyle(); style.lineSpacing = 12
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black, .paragraphStyle: style,
        ]).draw(in: CGRect(x: 20, y: 10, width: size.width - 40, height: size.height - 20))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
