import CoreGraphics
import Foundation
import Testing
@testable import ReadrPacer

@MainActor
struct StepFocusTests {
    func engine(_ style: PacerStyle, at p: CGPoint = CGPoint(x: 5, y: 40), count: Int = 10) -> PacerEngine {
        var t = PacerTuning()
        t.style = style
        return PacerEngine(lines: PacerEngineTests.page(count: count), at: p, tuning: t, time: 0)!
    }

    // MARK: Step: chunk and word

    @Test func chunkStepForwardAndBackOneStop() {
        var e = engine(.chunk)
        #expect(e.underline.stop == 0)
        let ok1 = e.step(forward: true)
        #expect(ok1)
        #expect(e.underline.stop == 1)
        let ok2 = e.step(forward: true)
        #expect(ok2)
        #expect(e.underline.stop == 2)
        let ok3 = e.step(forward: false)
        #expect(ok3)
        #expect(e.underline.stop == 1)
    }

    @Test func chunkBackAtLineStartGoesToPreviousLineEnd() {
        var e = engine(.chunk)   // line 1, stop 0
        let line = e.lock
        let ok4 = e.step(forward: false)
        #expect(ok4)
        #expect(e.lock == line - 1)
        #expect(e.underline.stop == e.stops(on: e.lock).count - 1)
    }

    @Test func chunkForwardAtLineEndGoesToNextLineStart() {
        var e = engine(.chunk, at: CGPoint(x: 595, y: 40))
        let last = e.stops(on: e.lock).count - 1
        #expect(e.underline.stop == last)
        let line = e.lock
        let ok5 = e.step(forward: true)
        #expect(ok5)
        #expect(e.lock == line + 1)
        #expect(e.underline.stop == 0)
    }

    @Test func wordStepsOneWord() {
        var e = engine(.word, at: CGPoint(x: 130, y: 40))
        let x = e.underline.x
        let ok6 = e.step(forward: true)
        #expect(ok6)
        #expect(e.underline.x == x + 60)
        let ok7 = e.step(forward: false)
        #expect(ok7)
        #expect(e.underline.x == x)
    }

    @Test func wordBackAtLineStartGoesToPreviousLineLastWord() {
        var e = engine(.word)
        let ok8 = e.step(forward: false)
        #expect(ok8)
        #expect(e.lock == 0)
        #expect(e.underline.x == 540)
    }

    @Test func noStepPastFirstOrLastLine() {
        var top = engine(.word, at: CGPoint(x: 5, y: 10))
        let ok9 = top.step(forward: false)
        #expect(!ok9)
        #expect(top.lock == 0)
        var bottom = engine(.word, at: CGPoint(x: 595, y: 9 * 31 + 10))
        let ok10 = bottom.step(forward: true)
        #expect(!ok10)
        #expect(bottom.lock == 9)
    }

    // MARK: Step: smooth

    @Test func smoothStepsAboutOneWordWidth() {
        var e = engine(.finger, at: CGPoint(x: 300, y: 40))
        let before = e.underline
        let mid = before.x + before.width / 2
        let ok11 = e.step(forward: true)
        #expect(ok11)
        let after = e.underline.x + e.underline.width / 2
        // 600 wide, 10 words: 60 per word.
        #expect(abs((after - mid) - 60) < 1)
    }

    @Test func smoothBackClampsToStartThenWrapsToPreviousLineEnd() {
        var e = engine(.finger, at: CGPoint(x: 20, y: 40))
        let ok12 = e.step(forward: false)
        #expect(ok12)
        #expect(e.lock == 1)
        #expect(e.underline.x == 0)           // clamped to the line start, same line
        let ok13 = e.step(forward: false)
        #expect(ok13)
        #expect(e.lock == 0)                  // now at start: goes to previous line's end
        #expect(e.underline.x + e.underline.width == 600)
    }

    // MARK: Step: continuity

    @Test func handContinuesFromSteppedSpot() {
        var e = engine(.word, at: CGPoint(x: 130, y: 40))
        e.step(forward: true)
        let x = e.underline.x
        // A tiny motion keeps the mark on the same word instead of snapping back.
        let u = e.move(dx: 0.5, dy: 0, time: 0.01)
        #expect(u.x == x)
        #expect(u.lineIndex == e.lock)
    }

    @Test func steppingBackOntoLineEndDoesNotArmLineReturn() {
        var e = engine(.finger, at: CGPoint(x: 20, y: 40))
        e.step(forward: false); e.step(forward: false)   // previous line, at its end
        let line = e.lock
        var t = 0.01
        // Re-read by swinging left: must stay on this line.
        for _ in 0..<60 { t += 0.008; e.move(dx: -3, dy: 0, time: t) }
        #expect(e.lock == line)
    }

    // MARK: Step keys

    @Test func stepKeyFilter() {
        #expect(PacerController.isStepKey(code: 123, flags: [], holdKey: .option))
        #expect(PacerController.isStepKey(code: 124, flags: .maskAlternate, holdKey: .option))
        #expect(!PacerController.isStepKey(code: 123, flags: [.maskAlternate, .maskShift], holdKey: .option))
        #expect(!PacerController.isStepKey(code: 123, flags: .maskCommand, holdKey: .option))
        #expect(!PacerController.isStepKey(code: 0, flags: [], holdKey: .option))
        #expect(!PacerController.isStepKey(code: 53, flags: [], holdKey: .option))
    }

    // MARK: Focus window

    @Test func focusOneLineIsTheLine() {
        let e = engine(.finger)
        let r = e.focusRect(extra: 0)
        #expect(r == CGRect(x: 0, y: 31, width: 600, height: 20))
    }

    @Test func focusUsesRealNeighbors() {
        let e = engine(.finger)   // line 1
        let r = e.focusRect(extra: 1)
        #expect(r.minY == 0 && r.maxY == 62 + 20)
        let five = e.focusRect(extra: 2)
        // One real line above (top 0), then one pitch of fallback; two real lines below.
        #expect(five.minY == -e.lineHeight)
        #expect(abs(five.maxY - 113) < 0.001)
    }

    @Test func focusFallsBackToLineHeightMultiplesAtTheEdge() {
        let e = engine(.finger, at: CGPoint(x: 5, y: 10))   // line 0, nothing above
        let r = e.focusRect(extra: 1)
        #expect(r.minY == -e.lineHeight)
        #expect(abs(r.maxY - 51) < 0.001)
    }

    @Test func holeIsOneRoundedRectPaddedByOneLine() {
        let focus = CGRect(x: 0, y: 0, width: 600, height: 82)
        let hole = UnderlineRenderer.holeRect(focus, lineHeight: 20)
        #expect(hole == CGRect(x: -7, y: -7, width: 614, height: 96))
        #expect(UnderlineRenderer.holeRadius(hole) == 6)
    }

    @Test func focusLinesSettingSnapsToOneThreeFive() {
        #expect(PacerSettings.clampFocusLines(0) == 1)
        #expect(PacerSettings.clampFocusLines(2) == 1)
        #expect(PacerSettings.clampFocusLines(3) == 3)
        #expect(PacerSettings.clampFocusLines(4) == 3)
        #expect(PacerSettings.clampFocusLines(9) == 5)
        #expect(PacerSettings.defaults[PacerSettings.Key.focusLines] as? Int == 1)
    }
}
