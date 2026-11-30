import AppKit
import Foundation
import Testing
@testable import ReadrKit

/// Region reads on real rendered pixels: OCR a two-column page and check the spoken
/// order, with the document request (macOS 26+) and with the classic line request.
@Suite struct RegionOCRTests {
    private let left = [
        "Alpha one reads first in the left column",
        "and the left column keeps going down the",
        "page until its last line is finished.",
    ]
    private let right = [
        "Bravo two reads second in the right column",
        "and the right column keeps going down the",
        "page until its last line is finished.",
    ]

    @Test func documentRequestReadsColumnOneThenColumnTwo() async throws {
        guard #available(macOS 26, *) else { return }
        let image = try #require(render(columns: [left, right], size: CGSize(width: 1100, height: 260)))
        let paragraphs = try #require(await OCR.recognizeParagraphs(image))
        let flow = TextFlow.proseWithWords(fromParagraphs: paragraphs)
        let a = try #require(flow.text.range(of: "Alpha"))
        let b = try #require(flow.text.range(of: "Bravo"))
        let leftEnd = try #require(flow.text.range(of: "finished."))
        #expect(a.lowerBound < leftEnd.lowerBound)
        #expect(leftEnd.lowerBound < b.lowerBound)   // all of column 1 before column 2
        // Word boxes still line up with the spoken text for the read-along underline.
        let ns = flow.text as NSString
        #expect(flow.words.count >= 20)
        for w in flow.words { #expect(ns.substring(with: w.range) == w.text) }
        let alpha = try #require(flow.words.first { $0.text == "Alpha" })
        let bravo = try #require(flow.words.first { $0.text == "Bravo" })
        #expect(alpha.box.midX < 0.5)
        #expect(bravo.box.midX > 0.5)
    }

    @Test func classicRequestStillReadsTheText() throws {
        let image = try #require(render(columns: [left], size: CGSize(width: 600, height: 260)))
        let flow = TextFlow.proseWithWords(from: OCR.recognize(image, words: true))
        #expect(flow.text.contains("Alpha one reads first"))
        #expect(!flow.words.isEmpty)
        let ns = flow.text as NSString
        for w in flow.words { #expect(ns.substring(with: w.range) == w.text) }
    }

    @Test func blankLineBetweenParagraphsIsAParagraphBreak() async throws {
        guard #available(macOS 26, *) else { return }
        let p1 = ["The first paragraph talks about eyes and how", "they hop across a line of printed text."]
        let p2 = ["The second paragraph talks about fingers and", "how they guide the eye along the line."]
        let image = try #require(render(columns: [p1 + ["", ""] + p2], size: CGSize(width: 700, height: 300)))
        let paragraphs = try #require(await OCR.recognizeParagraphs(image))
        let flow = TextFlow.proseWithWords(fromParagraphs: paragraphs)
        let parts = flow.text.components(separatedBy: "\n\n")
        #expect(parts.count == 2)
        #expect(parts.first?.contains("first paragraph") == true)
        #expect(parts.last?.contains("second paragraph") == true)
    }

    @Test func paragraphProseJoinsLinesAndBreaksParagraphs() {
        func l(_ t: String, _ x: CGFloat) -> OCRLine {
            OCRLine(text: t, box: CGRect(x: x, y: 0.5, width: 0.4, height: 0.03),
                    words: [OCRWord(text: t.components(separatedBy: " ")[0], box: CGRect(x: x, y: 0.5, width: 0.1, height: 0.03))])
        }
        let flow = TextFlow.proseWithWords(fromParagraphs: [
            OCRParagraph(lines: [l("one two exam-", 0.05), l("ple three", 0.05)]),
            OCRParagraph(lines: [l("four five", 0.55)]),
        ])
        #expect(flow.text == "one two example three\n\nfour five")
        #expect(TextFlow.proseWithWords(fromParagraphs: []).text == "")
    }

    /// Draws each column of lines side by side, top down, in black on white.
    private func render(columns: [[String]], size: CGSize) -> CGImage? {
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(.white); ctx.fill(CGRect(origin: .zero, size: size))
        let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
        let colWidth = size.width / CGFloat(columns.count)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black]
        for (ci, col) in columns.enumerated() {
            for (i, line) in col.enumerated() {
                NSAttributedString(string: line, attributes: attrs)
                    .draw(at: CGPoint(x: CGFloat(ci) * colWidth + 30, y: size.height - 40 - CGFloat(i) * 32))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
