import CoreGraphics
import Foundation
import ReadrKit
import Testing
@testable import ReadrPacer

struct ReadAlongTests {
    func screen(_ words: [String]) -> [ReadAlongAligner.ScreenWord] {
        words.enumerated().map { ReadAlongAligner.ScreenWord(text: $1, rect: CGRect(x: CGFloat($0) * 50, y: 0, width: 40, height: 20)) }
    }

    @Test func alignsExactText() {
        let s = ["The", "quick", "brown", "fox"]
        let r = ReadAlongAligner.align(spoken: s, screen: screen(["menu", "The", "quick", "brown", "fox", "footer"]))
        #expect(r.map { $0?.minX } == [50, 100, 150, 200])
    }

    @Test func toleratesOcrMisreadsAndPunctuation() {
        let s = ["Readers", "don't", "glide,", "they", "hop."]
        let r = ReadAlongAligner.align(spoken: s, screen: screen(["Readars", "dont", "glide", "they", "hop"]))
        #expect(r.allSatisfy { $0 != nil })
    }

    @Test func skipsWordsOcrDropped() {
        let s = ["one", "two", "three", "four", "five"]
        let r = ReadAlongAligner.align(spoken: s, screen: screen(["one", "two", "four", "five"]))
        #expect(r[0] != nil && r[1] != nil && r[3] != nil && r[4] != nil)
        #expect(r[2] == nil)
    }

    @Test func repeatedTextPicksTheCopyNearTheHint() {
        // The same sentence in a chat pane (y = 0) and a terminal (y = 500).
        let words = ["make", "sure", "the", "build", "passes"]
        let chat = words.enumerated().map { ReadAlongAligner.ScreenWord(text: $1, rect: CGRect(x: CGFloat($0) * 50, y: 0, width: 40, height: 20)) }
        let term = words.enumerated().map { ReadAlongAligner.ScreenWord(text: $1, rect: CGRect(x: CGFloat($0) * 50, y: 500, width: 40, height: 20)) }
        let r = ReadAlongAligner.align(spoken: words, screen: chat + term, near: CGPoint(x: 100, y: 480))
        #expect(r.first??.minY == 500)
        let r2 = ReadAlongAligner.align(spoken: words, screen: chat + term, near: CGPoint(x: 100, y: 10))
        #expect(r2.first??.minY == 0)
    }

    @Test func oneStrayWordIsNotAnAnchor() {
        // Only "the" matches: not enough evidence to start underlining.
        let r = ReadAlongAligner.align(spoken: ["the", "migration", "goes", "first"], screen: screen(["open", "the", "menu"]))
        #expect(r.allSatisfy { $0 == nil })
    }

    @Test func noAnchorMeansNoGuesses() {
        let r = ReadAlongAligner.align(spoken: ["alpha", "beta", "gamma"], screen: screen(["x", "y", "z"]))
        #expect(r.allSatisfy { $0 == nil })
    }

    @Test func resumesFromALaterWord() {
        let s = ["a1", "a2", "b1", "b2", "b3"]
        let r = ReadAlongAligner.align(spoken: s, screen: screen(["b1", "b2", "b3"]), from: 2)
        #expect(r[0] == nil && r[1] == nil)
        #expect(r[2]?.minX == 0)
    }

    @Test func synthesizerRangesMapToWords() {
        let text = "Don't stop - 42 words."
        let w = ReadAlongUnderline.tokenize(text)
        #expect(w.map(\.text) == ["Don't", "stop", "42", "words"])
        #expect(ReadAlongUnderline.index(of: NSRange(location: 0, length: 5), in: w) == 0)
        #expect(ReadAlongUnderline.index(of: NSRange(location: 6, length: 4), in: w) == 1)
        #expect(ReadAlongUnderline.index(of: NSRange(location: 13, length: 2), in: w) == 2)
        #expect(ReadAlongUnderline.index(of: NSRange(location: 16, length: 6), in: w) == 3)
    }

    @MainActor @Test func busDeliversEventsInOrder() {
        let bus = ReadAlong()
        var got: [ReadAlong.Event] = []
        let token = bus.observe { got.append($0) }
        bus.begin(text: "hi there", words: [], source: .other)
        bus.spoke(range: NSRange(location: 0, length: 2))
        bus.pause(); bus.resume()
        bus.begin(text: "next", words: [], source: .other) // implicit end
        bus.end()
        #expect(got == [.began(text: "hi there", words: [], source: .other), .spoke(NSRange(location: 0, length: 2)),
                        .paused, .resumed, .ended, .began(text: "next", words: [], source: .other), .ended])
        _ = token
    }
}
