import CoreGraphics
import Foundation
import Testing
@testable import ReadrPacer

/// Mirrors the real-input Playwright checks that the HTML prototype passed, so the native
/// engine keeps the behavior Sean tested and liked.
@MainActor
struct PacerEngineTests {
    // Ten lines 600pt wide, 20pt tall, 31pt apart; a word every 60pt.
    static func page(x0: CGFloat = 0, width: CGFloat = 600, count: Int = 10) -> [PacerLine] {
        (0..<count).map { i in
            let top = CGFloat(i) * 31
            let words = stride(from: x0, to: x0 + width, by: 60).map { $0...($0 + 50) }
            return PacerLine(top: top, bottom: top + 20, x0: x0, x1: x0 + width, words: words)
        }
    }

    /// Plays a stroke as ~120 Hz events.
    struct Hand {
        var engine: PacerEngine
        var t: TimeInterval = 0
        mutating func stroke(dx: CGFloat, dy: CGFloat, steps: Int, ms: Double = 8, wobble: CGFloat = 0) {
            for i in 1...steps {
                t += ms / 1000
                let w = wobble == 0 ? 0 : sin(CGFloat(i)) * wobble
                engine.move(dx: dx / CGFloat(steps), dy: dy / CGFloat(steps) + w, time: t)
            }
        }
        mutating func wait(_ s: Double) { t += s }
        var lock: Int { engine.lock }
    }

    func hand(at p: CGPoint = CGPoint(x: 5, y: 10), tuning: PacerTuning = PacerTuning()) -> Hand {
        Hand(engine: PacerEngine(lines: Self.page(), at: p, tuning: tuning, time: 0)!)
    }

    @Test func startsOnNearestLine() {
        let e = PacerEngine(lines: Self.page(), at: CGPoint(x: 100, y: 75), tuning: PacerTuning(), time: 0)!
        #expect(e.lock == 2)
    }

    @Test func noLinesNoEngine() {
        #expect(PacerEngine(lines: [], at: .zero, tuning: PacerTuning(), time: 0) == nil)
    }

    @Test func slowReadMovesForwardWithFineControl() {
        var h = hand()
        let x0 = h.engine.underline.x
        h.stroke(dx: 40, dy: 0, steps: 60, ms: 10)
        let moved = h.engine.underline.x - x0
        #expect(moved > 30 && moved < 40 * 2.2 * 1.4)
    }

    @Test func wobblySwipeStaysOnLine() {
        var h = hand()
        h.stroke(dx: 180, dy: 0, steps: 30, wobble: 5)
        #expect(h.lock == 0)
    }

    @Test func carriageReturnDropsToNextLine() {
        var h = hand()
        h.stroke(dx: 300, dy: 0, steps: 30)
        h.stroke(dx: -300, dy: 0, steps: 20)
        #expect(h.lock == 1)
    }

    @Test func downwardDriftAfterReturnIsAbsorbed() {
        var h = hand()
        h.stroke(dx: 300, dy: 0, steps: 30)
        h.stroke(dx: -300, dy: 0, steps: 20)
        h.stroke(dx: 0, dy: 30, steps: 6)
        #expect(h.lock == 1)
    }

    @Test func deliberateVerticalPushChangesLine() {
        var h = hand(at: CGPoint(x: 100, y: 75))
        h.stroke(dx: 0, dy: 64, steps: 8, ms: 12)
        #expect(h.lock == 3)
        h.stroke(dx: 0, dy: -64, steps: 8, ms: 12)
        #expect(h.lock == 2)
    }

    @Test func sidewaysStrokeWithDriftStays() {
        var h = hand(at: CGPoint(x: 100, y: 75))
        h.stroke(dx: 160, dy: 40, steps: 20, ms: 10)
        #expect(h.lock == 2)
    }

    @Test func slowRereadBackwardDoesNotJump() {
        var h = hand(at: CGPoint(x: 400, y: 75))
        h.stroke(dx: -60, dy: 0, steps: 40, ms: 15)
        #expect(h.lock == 2)
    }

    @Test func flickLeftJumpsToNextLineStart() {
        var h = hand(at: CGPoint(x: 300, y: 75))
        h.wait(0.2)
        h.stroke(dx: -70, dy: 0, steps: 6, ms: 17)
        #expect(h.lock == 3)
        #expect(h.engine.underline.x == 0)
    }

    @Test func pushingPastTheEndWrapsToNextLineStart() {
        var h = hand()
        h.stroke(dx: 190, dy: 0, steps: 30)   // reach the end
        #expect(h.lock == 0)
        h.stroke(dx: 100, dy: 0, steps: 16)   // keep pushing right
        #expect(h.lock == 1)
        #expect(h.engine.underline.x < 150)
    }

    @Test func restingAtTheEndDoesNotWrap() {
        var h = hand()
        h.stroke(dx: 190, dy: 0, steps: 30)
        h.stroke(dx: 15, dy: 0, steps: 4)     // small nudge at the end
        #expect(h.lock == 0)
    }

    @Test func keepGoingRightReadsLineAfterLine() {
        var h = hand()
        h.stroke(dx: 900, dy: 0, steps: 90)   // one long, steady swipe
        #expect(h.lock >= 2)
    }

    @Test func aWrapNeedsTheNewLineReadBeforeTheNextOne() {
        var h = hand()
        h.stroke(dx: 240, dy: 0, steps: 36)   // reach the end
        h.stroke(dx: 45, dy: 0, steps: 8)     // wrap
        #expect(h.lock == 1)
        h.stroke(dx: 40, dy: 0, steps: 8)     // only part way into the new line
        #expect(h.lock == 1)
    }

    @Test func pushToNextLineIsShort() {
        var h = hand()
        h.stroke(dx: 240, dy: 0, steps: 36)   // reach the end
        #expect(h.lock == 0)
        h.stroke(dx: 45, dy: 0, steps: 8)     // a short push
        #expect(h.lock == 1)
    }

    @Test func pushCanBeTurnedOff() {
        var t = PacerTuning(); t.pushToNextLine = false
        var h = hand(tuning: t)
        h.stroke(dx: 400, dy: 0, steps: 40)
        #expect(h.lock == 0)
    }

    @Test func flickCanBeTurnedOff() {
        var t = PacerTuning(); t.flickToNextLine = false
        var h = hand(at: CGPoint(x: 300, y: 75), tuning: t)
        h.wait(0.2)
        h.stroke(dx: -70, dy: 0, steps: 6, ms: 17)
        #expect(h.lock == 2)
    }

    @Test func higherLineLockNeedsMoreTravel() {
        var t = PacerTuning(); t.lineLock = 3
        var h = hand(at: CGPoint(x: 100, y: 75), tuning: t)
        h.stroke(dx: 0, dy: 64, steps: 8, ms: 12)
        #expect(h.lock == 2)
    }

    @Test func wordStyleSnapsToWholeWord() {
        var t = PacerTuning(); t.style = .word
        let e = PacerEngine(lines: Self.page(), at: CGPoint(x: 140, y: 10), tuning: t, time: 0)!
        #expect(e.underline.x == 120)
        #expect(e.underline.width == 50)
    }

    @Test func chunkStyleJumpsBetweenThreeStopsPerLine() {
        var t = PacerTuning(); t.style = .chunk; t.chunkWords = 3.5
        t.pushToNextLine = false; t.autoLineReturn = false
        var h = hand(at: CGPoint(x: 5, y: 10), tuning: t)
        var seen: [Int] = []
        var spans: [Int: (CGFloat, CGFloat)] = [:]
        for _ in 0..<250 {   // well past the end of the 600pt line
            h.stroke(dx: 2, dy: 0, steps: 1)
            let u = h.engine.underline
            #expect(u.lineIndex == 0)
            if seen.last != u.stop { seen.append(u.stop) }
            if let s = spans[u.stop] { #expect(s == (u.x, u.width)) }   // no drift within a stop
            spans[u.stop] = (u.x, u.width)
        }
        #expect(seen == [0, 1, 2])
        // Stops start and end on word edges (a word every 60pt, 50pt wide).
        for (x, w) in spans.values {
            #expect(x.truncatingRemainder(dividingBy: 60) == 0)
            #expect((x + w - 50).truncatingRemainder(dividingBy: 60) == 0)
        }
    }

    @Test func stopRectsCoverEveryLineAndNeverMoveWithTheHand() {
        var t = PacerTuning(); t.style = .chunk; t.chunkWords = 3.5
        var h = hand(at: CGPoint(x: 5, y: 10), tuning: t)
        let before = h.engine.stopRects
        #expect(before.count == 10 * 3)                               // 3 stops on each of 10 lines
        #expect(Set(before.map(\.minY)).count == 10)                  // every line has dots
        h.stroke(dx: 300, dy: 0, steps: 40)
        h.stroke(dx: 0, dy: 80, steps: 10)
        #expect(h.engine.stopRects == before)                         // the hand never moves them
        // Only chunk jump has stops.
        #expect(PacerEngine(lines: Self.page(), at: CGPoint(x: 5, y: 10), tuning: PacerTuning(), time: 0)!.stopRects.isEmpty)
    }

    @Test func stopDotsSitAboveTheLine() {
        let stop = CGRect(x: 100, y: 200, width: 120, height: 20)
        let dot = UnderlineRenderer.dotFrame(above: stop, weight: 3, size: 1)
        #expect(dot.maxY < stop.minY)
        #expect(abs(dot.midX - stop.midX) < 0.01)
    }

    @Test func columnsStepDownTheirOwnColumn() {
        let left = Self.page(x0: 0, width: 300, count: 5)
        let right = Self.page(x0: 400, width: 300, count: 5)
        let e = PacerEngine(lines: left + right, at: CGPoint(x: 450, y: 10), tuning: PacerTuning(), time: 0)!
        #expect(e.lock == 5)
        #expect(e.neighbor(of: 5, below: true) == 6)
        #expect(e.neighbor(of: 4, below: true) == nil)
    }

    @Test func replaceLinesKeepsScreenHeight() {
        var h = hand(at: CGPoint(x: 100, y: 75))
        let shifted = Self.page().map { var l = $0; l.top -= 31; l.bottom -= 31; return l }
        h.engine.replaceLines(shifted, keepingY: 72)
        #expect(h.lock == 3)
    }

    @Test func holdKeyMatchesExactly() {
        #expect(HoldKey.option.matches(.maskAlternate))
        #expect(HoldKey.option.matches([.maskAlternate, .maskShift]))
        #expect(!HoldKey.option.matches([.maskAlternate, .maskCommand]))
        #expect(HoldKey.controlOption.matches([.maskControl, .maskAlternate]))
    }

    @Test func settingsSnapshotUsesDefaults() {
        let store = UserDefaults(suiteName: "readr.pacer.tests.\(UUID().uuidString)")!
        let s = PacerSettings.snapshot(store)
        #expect(s.holdKey == .option)
        #expect(s.tuning.reach == 2.2)
        #expect(s.tuning.lineLock == 1.6)
        #expect(s.colorHex == "#F5A524")
        #expect(s.tuning.chunkWords == 3.5)
        #expect(s.chunkMotion == .slide)
        #expect(s.showStops)
    }
}
