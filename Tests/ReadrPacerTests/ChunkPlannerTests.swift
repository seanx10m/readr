import CoreGraphics
import Testing
@testable import ReadrPacer

struct ChunkPlannerTests {
    /// Word lengths of a real ~60-character book line:
    /// "It was the best of times, it was the worst of times, it was"
    static let bookLine = [2, 3, 3, 4, 2, 6, 2, 3, 3, 5, 2, 6, 2, 3]

    static func chars(_ r: Range<Int>, _ w: [Int]) -> Int { r.map { w[$0] }.reduce(0, +) + r.count - 1 }

    @Test func typicalBookLineGetsThreeStops() {
        let c = ChunkPlanner.charsPerStop(stopsPerTypicalLine: 3)
        let plan = ChunkPlanner.plan(chars: Self.bookLine, charsPerStop: c)
        #expect(plan.count == 3)
        // Covers every word once, in order.
        #expect(plan.first?.lowerBound == 0 && plan.last?.upperBound == Self.bookLine.count)
        #expect(zip(plan, plan.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        // Balanced: each stop within a word or so of 20 characters.
        #expect(plan.allSatisfy { abs(Self.chars($0, Self.bookLine) - 20) <= 6 })
    }

    @Test func adaptsToLineLength() {
        let c = ChunkPlanner.charsPerStop(stopsPerTypicalLine: 3)
        let wide = Array(repeating: 5, count: 17)          // ~100 characters, a web line
        #expect(ChunkPlanner.plan(chars: wide, charsPerStop: c).count == 5)
        let short = [4, 3, 6]                               // a paragraph's last line
        #expect(ChunkPlanner.plan(chars: short, charsPerStop: c).count == 1)
    }

    @Test func moreStopsPerLineMeansSmallerStops() {
        let five = ChunkPlanner.plan(chars: Self.bookLine, charsPerStop: ChunkPlanner.charsPerStop(stopsPerTypicalLine: 5))
        #expect(five.count == 5)
    }

    @Test func shortWordNeverStandsAlone() {
        // A long word, then "a", then a long word: an even split would isolate "a".
        let w = [12, 1, 12, 1, 12]
        let c = ChunkPlanner.charsPerStop(stopsPerTypicalLine: 6)   // 10 chars per stop
        let plan = ChunkPlanner.plan(chars: w, charsPerStop: c)
        let floor = ChunkPlanner.minChars(charsPerStop: c)
        #expect(plan.allSatisfy { Self.chars($0, w) >= floor })
        #expect(!plan.contains { $0.count == 1 && w[$0.lowerBound] == 1 })
    }

    @Test func singleWordAndEmpty() {
        #expect(ChunkPlanner.plan(chars: [], charsPerStop: 20).isEmpty)
        #expect(ChunkPlanner.plan(chars: [30], charsPerStop: 20) == [0..<1])
    }

    @Test func charsAreEstimatedFromWidthWhenTextIsUnknown() {
        // 20pt tall line: about 10pt per character.
        let l = PacerLine(top: 0, bottom: 20, x0: 0, x1: 100, words: [0...50, 60...100])
        #expect(l.chars == [5, 4])
        let known = PacerLine(top: 0, bottom: 20, x0: 0, x1: 100, words: [0...50, 60...100], chars: [7, 3])
        #expect(known.chars == [7, 3])
    }
}
