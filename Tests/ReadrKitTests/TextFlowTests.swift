import CoreGraphics
import Foundation
import Testing
@testable import ReadrKit

/// Builds an OCR line at a given top edge (normalized, origin bottom-left) with
/// standard line height, the way Vision reports a block of text.
private func line(_ text: String, top: CGFloat, x: CGFloat = 0.05, width: CGFloat = 0.9,
                  height: CGFloat = 0.03) -> OCRLine {
    OCRLine(text: text, box: CGRect(x: x, y: top - height, width: width, height: height))
}

@Suite struct ProseFromOCR {
    @Test func joinsWrappedLinesIntoOneParagraph() {
        let lines = [
            line("The quick brown fox jumps over", top: 0.90),
            line("the lazy dog and keeps running", top: 0.86),
            line("until the end of the line.", top: 0.82, width: 0.5),
        ]
        #expect(TextFlow.prose(from: lines) ==
            "The quick brown fox jumps over the lazy dog and keeps running until the end of the line.")
    }

    @Test func verticalGapStartsANewParagraph() {
        let lines = [
            line("First paragraph runs across the whole width", top: 0.90),
            line("Second paragraph after a blank line", top: 0.80),
        ]
        #expect(TextFlow.prose(from: lines) ==
            "First paragraph runs across the whole width\n\nSecond paragraph after a blank line")
    }

    @Test func shortLineEndingASentenceEndsTheParagraph() {
        let lines = [
            line("A full width line that keeps on going and", top: 0.90),
            line("then stops short.", top: 0.86, width: 0.3),
            line("Next paragraph with no vertical gap at all", top: 0.82),
        ]
        #expect(TextFlow.prose(from: lines) ==
            "A full width line that keeps on going and then stops short.\n\nNext paragraph with no vertical gap at all")
    }

    @Test func mendsWordsHyphenatedAcrossLines() {
        let lines = [
            line("this is an exam-", top: 0.90),
            line("ple of mending", top: 0.86),
        ]
        #expect(TextFlow.prose(from: lines) == "this is an example of mending")
    }

    @Test func keepsRealHyphenBeforeCapital() {
        let lines = [
            line("the anti-", top: 0.90),
            line("Bot rule", top: 0.86),
        ]
        #expect(TextFlow.prose(from: lines) == "the anti- Bot rule")
    }

    @Test func listItemsKeepTheirOwnLines() {
        let lines = [
            line("Shopping list", top: 0.90, width: 0.3),
            line("\u{2022} eggs", top: 0.86, width: 0.2),
            line("\u{2022} milk", top: 0.82, width: 0.2),
            line("1. first step", top: 0.78, width: 0.3),
        ]
        #expect(TextFlow.prose(from: lines) == "Shopping list\n\u{2022} eggs\n\u{2022} milk\n1. first step")
    }

    @Test func jumpBackUpIsANewColumn() {
        let lines = [
            line("left column bottom line of text here", top: 0.20, width: 0.4),
            line("right column top line of text here", top: 0.90, x: 0.55, width: 0.4),
        ]
        #expect(TextFlow.prose(from: lines) ==
            "left column bottom line of text here\n\nright column top line of text here")
    }

    @Test func emptyInputIsEmpty() {
        #expect(TextFlow.prose(from: []) == "")
    }
}

/// A line whose words carry boxes, splitting the line box evenly per word.
private func wordLine(_ text: String, top: CGFloat) -> OCRLine {
    let base = line(text, top: top)
    let parts = text.split(separator: " ").map(String.init)
    let w = base.box.width / CGFloat(parts.count)
    let words = parts.enumerated().map { i, p in
        OCRWord(text: p.trimmingCharacters(in: .punctuationCharacters),
                box: CGRect(x: base.box.minX + CGFloat(i) * w, y: base.box.minY, width: w, height: base.box.height))
    }
    return OCRLine(text: text, box: base.box, words: words)
}

@Suite struct ProseWords {
    @Test func everyWordMapsBackToItsTextAndBox() {
        let lines = [
            wordLine("Reading with a pacer", top: 0.90),
            wordLine("is faster.", top: 0.86),
        ]
        let (text, words) = TextFlow.proseWithWords(from: lines)
        #expect(text == "Reading with a pacer is faster.")
        let ns = text as NSString
        #expect(words.map { ns.substring(with: $0.range) } == ["Reading", "with", "a", "pacer", "is", "faster"])
        #expect(words[4].box == lines[1].words[0].box)
    }

    @Test func rangesSurviveParagraphBreaksAndHyphenMending() {
        let lines = [
            wordLine("an exam-", top: 0.90),
            wordLine("ple here", top: 0.86),
            wordLine("New paragraph", top: 0.70),
        ]
        let (text, words) = TextFlow.proseWithWords(from: lines)
        #expect(text == "an example here\n\nNew paragraph")
        let ns = text as NSString
        #expect(words.map { ns.substring(with: $0.range) } == ["an", "exam", "ple", "here", "New", "paragraph"])
    }

    @Test func screenRectFlipsVisionSpaceOntoTheCapture() {
        let captured = CGRect(x: 100, y: 200, width: 400, height: 100)
        let r = TextFlow.screenRect(of: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25), in: captured)
        #expect(r == CGRect(x: 200, y: 225, width: 200, height: 25))
    }
}

@Suite struct ReflowSelection {
    @Test func joinsHardWrappedPDFLines() {
        let pdf = """
        Reading with a visual pacer can increase speed because
        the eye follows a moving guide instead of jumping back.
        """
        #expect(TextFlow.reflow(pdf) ==
            "Reading with a visual pacer can increase speed because the eye follows a moving guide instead of jumping back.")
    }

    @Test func keepsShortLinesAndParagraphs() {
        let text = "Roses are red\nViolets are blue\n\n\n\nNew stanza here"
        #expect(TextFlow.reflow(text) == "Roses are red\nViolets are blue\n\nNew stanza here")
    }

    @Test func doesNotJoinAfterSentenceEnd() {
        let text = "This long line is a complete sentence that ends here.\nAnd this is the next one."
        #expect(TextFlow.reflow(text) == text)
    }

    @Test func keepsListsAndIndentedLines() {
        let text = """
        These are the things we need to remember for the trip
        - passport
        - charger
            indented continuation stays on its own line
        """
        #expect(TextFlow.reflow(text) == """
        These are the things we need to remember for the trip
        - passport
        - charger
        indented continuation stays on its own line
        """)
    }

    @Test func mendsHyphenationAndNormalizesSpaces() {
        let text = "The   committee   reached   a   decision   about   the   recon-\nciliation plan"
        #expect(TextFlow.reflow(text) == "The committee reached a decision about the reconciliation plan")
    }

    @Test func handlesWindowsLineEndings() {
        #expect(TextFlow.reflow("one\r\ntwo") == "one\ntwo")
    }
}
