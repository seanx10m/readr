import CoreGraphics
import Foundation

/// Turns text grabbed off the screen into prose that reads well aloud: wrapped lines
/// are joined, paragraph and list breaks are kept, and words hyphenated across a line
/// break are mended.
public enum TextFlow {
    /// Prose from OCR lines (Vision reading order, normalized bottom-left boxes).
    /// Paragraphs are found from geometry: a vertical gap, a jump back up (new column),
    /// or a short line that ends a sentence.
    public static func prose(from lines: [OCRLine]) -> String {
        proseWithWords(from: lines).text
    }

    /// A word of `proseWithWords` output: where it sits in the prose (UTF-16 range, the
    /// unit NSString and AVSpeechSynthesizer use) and its OCR box.
    public struct PlacedWord: Sendable, Equatable {
        public let text: String
        public let range: NSRange
        /// Vision's normalized image space, as in `OCRWord`.
        public let box: CGRect
    }

    /// `prose(from:)` plus the position of every OCR word inside the prose, so a spoken
    /// range can be traced back to a box on screen. Lines need OCR word boxes
    /// (`OCR.recognize(_:words: true)`); lines without them contribute text only.
    public static func proseWithWords(from lines: [OCRLine]) -> (text: String, words: [PlacedWord]) {
        guard let first = lines.first else { return ("", []) }
        let heights = lines.map(\.box.height).sorted()
        let h = max(heights[heights.count / 2], 0.0001)
        let right = lines.map(\.box.maxX).max() ?? 1

        var out = clean(first.text)
        var words = place(first, in: out)
        for (prev, line) in zip(lines, lines.dropFirst()) {
            let text = clean(line.text)
            let gap = prev.box.minY - line.box.maxY
            let jumpedUp = line.box.midY > prev.box.maxY
            let shortSentenceEnd = prev.box.maxX < right - 3 * h && endsSentence(prev.text)
            if isListItem(text) {
                out += "\n" + text
            } else if gap > 0.75 * h || jumpedUp || shortSentenceEnd {
                out += "\n\n" + text
            } else {
                out = join(out, text)
            }
            words += place(line, in: out)
        }
        return (out, words)
    }

    /// Prose from Vision's document paragraphs (already in reading order, columns
    /// separated): lines inside a paragraph are joined, list items keep their own line,
    /// and every paragraph break becomes a blank line, which the speaker pauses on.
    public static func proseWithWords(fromParagraphs paragraphs: [OCRParagraph]) -> (text: String, words: [PlacedWord]) {
        var out = ""
        var words: [PlacedWord] = []
        for para in paragraphs {
            var started = false
            for line in para.lines {
                let text = clean(line.text)
                guard !text.isEmpty else { continue }
                if out.isEmpty {
                    out = text
                } else if !started {
                    out += "\n\n" + text
                } else if isListItem(text) {
                    out += "\n" + text
                } else {
                    out = join(out, text)
                }
                started = true
                words += place(line, in: out)
            }
        }
        return (out, words)
    }

    /// Ranges of `line`'s OCR words, given that the cleaned line text is the tail of `out`.
    private static func place(_ line: OCRLine, in out: String) -> [PlacedWord] {
        let outNS = out as NSString
        let lineNS = clean(line.text) as NSString
        let start = outNS.length - lineNS.length
        var cursor = 0
        var placed: [PlacedWord] = []
        for w in line.words {
            let r = lineNS.range(of: w.text, range: NSRange(location: cursor, length: lineNS.length - cursor))
            guard r.location != NSNotFound else { continue }
            placed.append(PlacedWord(text: w.text, range: NSRange(location: start + r.location, length: r.length), box: w.box))
            cursor = NSMaxRange(r)
        }
        return placed
    }

    /// Maps a box in Vision's normalized image space (origin bottom-left) onto the screen
    /// rect the image was captured from (global points, origin top-left, y down).
    public static func screenRect(of box: CGRect, in captured: CGRect) -> CGRect {
        CGRect(x: captured.minX + box.minX * captured.width,
               y: captured.minY + (1 - box.maxY) * captured.height,
               width: box.width * captured.width,
               height: box.height * captured.height)
    }

    /// Reflows hard-wrapped text (a selection out of a PDF or a terminal) while leaving
    /// intentional short lines alone: blank lines stay paragraph breaks, list items and
    /// indented lines keep their own line, and only a long line that does not end a
    /// sentence is joined to the next.
    public static func reflow(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out = ""
        var prevRaw: String? = nil   // nil at the start and after a blank line
        for raw in lines {
            let line = clean(raw)
            if line.isEmpty {
                if prevRaw != nil { out += "\n\n" }
                prevRaw = nil
                continue
            }
            guard let prev = prevRaw else {
                out += line
                prevRaw = raw
                continue
            }
            let indented = raw.first == " " || raw.first == "\t"
            let wraps = clean(prev).count >= 40 && !endsSentence(prev) && !isListItem(line) && !indented
            out = wraps ? join(out, line) : out + "\n" + line
            prevRaw = raw
        }
        // Collapse the paragraph breaks a run of blank lines leaves behind.
        while out.contains("\n\n\n") { out = out.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Helpers

    /// Joins `next` onto `text` across a line break, mending "exam-" + "ple" into "example".
    static func join(_ text: String, _ next: String) -> String {
        if text.count >= 2, text.hasSuffix("-"),
           let beforeHyphen = text.dropLast().last, beforeHyphen.isLetter,
           let firstNext = next.first, firstNext.isLowercase {
            return String(text.dropLast()) + next
        }
        return text + " " + next
    }

    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func endsSentence(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let last = t.last else { return true }
        return ".!?:;\"\u{201D}')".contains(last)
    }

    static func isListItem(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let c = t.first, "\u{2022}\u{25E6}\u{25AA}\u{2013}\u{2014}-*".contains(c),
           t.dropFirst().first == " " {
            return true
        }
        return t.range(of: #"^(\d{1,3}|[a-zA-Z])[.)] "#, options: .regularExpression) != nil
    }
}
