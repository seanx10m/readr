import CoreGraphics
import Foundation
import Testing
@testable import ReadrKit

/// Fake AX: a monospace "page", 10pt per UTF-16 unit, one line.
struct FakeBounds: WordBoundsProvider {
    var override: ((Int, Int) -> CGRect?)? = nil
    func bounds(location: Int, length: Int) -> CGRect? {
        if let o = override { return o(location, length) }
        return CGRect(x: 100 + CGFloat(location) * 10, y: 50, width: CGFloat(length) * 10, height: 16)
    }
}

struct AXWordGeometryTests {
    @Test func tokensHaveUTF16Ranges() {
        let t = AXWordGeometry.tokens(of: "Hi there, you")
        #expect(t.map(\.text) == ["Hi", "there", "you"])
        #expect(t.map(\.range.location) == [0, 3, 10])
    }

    @Test func validatesRects() {
        #expect(AXWordGeometry.isValid(CGRect(x: 0, y: 0, width: 30, height: 16)))
        #expect(!AXWordGeometry.isValid(.zero))
        #expect(!AXWordGeometry.isValid(CGRect(x: CGFloat.nan, y: 0, width: 30, height: 16)))
        #expect(!AXWordGeometry.isValid(CGRect(x: 0, y: 0, width: 30, height: 900)))
        let sel = CGRect(x: 100, y: 50, width: 200, height: 16)
        #expect(AXWordGeometry.isValid(CGRect(x: 110, y: 50, width: 30, height: 16), within: sel))
        #expect(!AXWordGeometry.isValid(CGRect(x: 900, y: 50, width: 30, height: 16), within: sel))
    }

    @Test func identicalRectsForEveryWordAreRejected() {
        let r = CGRect(x: 0, y: 0, width: 500, height: 200)
        #expect(AXWordGeometry.sanitize(Array(repeating: r, count: 6), within: nil).allSatisfy { $0 == nil })
    }

    @Test func placesEveryWordAtItsOffset() {
        let text = "one two three"
        let words = AXWordGeometry.words(spoken: text, selectedText: text, selectionStart: 5,
                                         selectionBounds: nil, provider: FakeBounds())
        #expect(words?.map { $0.screenRect?.minX } == [150, 190, 230])
        #expect(words?.map(\.text) == ["one", "two", "three"])
    }

    @Test func reflowedTextStillMapsAndMendedWordTakesFirstHalf() {
        let selected = "an exam-\nple of text"
        let spoken = "an example of text"
        let words = AXWordGeometry.words(spoken: spoken, selectedText: selected, selectionStart: 0,
                                         selectionBounds: nil, provider: FakeBounds())
        #expect(words?.count == 4)
        #expect(words?[1].text == "example")
        #expect(words?[1].screenRect?.minX == 130)   // "exam" starts at offset 3
        #expect(words?[3].screenRect?.minX == 100 + CGFloat(selected.utf16.count - 4) * 10)
    }

    @Test func fallsBackWhenAXGivesNothingOrGarbage() {
        let t = "a few words here to read"
        #expect(AXWordGeometry.words(spoken: t, selectedText: t, selectionStart: 0, selectionBounds: nil,
                                     provider: FakeBounds(override: { _, _ in nil })) == nil)
        #expect(AXWordGeometry.words(spoken: t, selectedText: t, selectionStart: 0, selectionBounds: nil,
                                     provider: FakeBounds(override: { _, _ in .zero })) == nil)
    }

    @Test func capsWordCount() {
        let t = (0..<50).map { "w\($0)" }.joined(separator: " ")
        let words = AXWordGeometry.words(spoken: t, selectedText: t, selectionStart: 0, selectionBounds: nil,
                                         provider: FakeBounds(), maxWords: 30)
        // 30 queried of 50 spoken is 60 percent, still above the trust threshold.
        #expect(words?.filter { $0.screenRect != nil }.count == 30)
    }

    @Test func timeBoxKeepsPartialResult() {
        let t = (0..<40).map { "w\($0)" }.joined(separator: " ")
        var clock = Date(timeIntervalSince1970: 0)
        let words = AXWordGeometry.words(spoken: t, selectedText: t, selectionStart: 0, selectionBounds: nil,
                                         provider: FakeBounds(), budget: 1, now: { clock.addTimeInterval(0.05); return clock })
        let placed = words?.filter { $0.screenRect != nil }.count ?? 0
        #expect(placed > 10 && placed < 25)
    }

    @Test func knownNonAXApps() {
        #expect(AXWordGeometry.isKnownNonAX(bundleID: "com.google.Chrome.beta"))
        #expect(!AXWordGeometry.isKnownNonAX(bundleID: "com.apple.TextEdit"))
        #expect(!AXWordGeometry.isKnownNonAX(bundleID: nil))
    }
}
