import CoreGraphics

/// Splits a line into the stops the chunk-jump pacer jumps between.
///
/// Stops are planned by character count, not by word: a line gets about one stop per
/// `charsPerStop` characters (at the default 3.5 Readr words, a typical ~60-character book
/// line gets 3 stops, a wide web line more, a paragraph's short last line one), the breaks fall on the
/// word boundaries nearest an even split, and no stop is smaller than `minChars`, so a
/// short word never gets a stop of its own. See docs/research/2026-11-28-chunk-jump-pacer.md.
public enum ChunkPlanner {
    /// A "Readr word": 6 characters, the average English word (4.8 letters) plus its space.
    /// Like typing's 5-character "standard word", it lets chunk size be said in words
    /// while long and short words still count for what they are.
    public static let charsPerWord: CGFloat = 6

    /// Characters per stop for a chunk of `words` Readr words.
    public static func charsPerStop(words: CGFloat) -> CGFloat { charsPerWord * max(1, words) }

    /// The floor: a stop never covers fewer characters than this (unless the whole line does).
    public static func minChars(charsPerStop c: CGFloat) -> Int { max(6, Int((c * 0.45).rounded())) }

    /// Groups words into stops. `chars[i]` is word i's length in characters.
    /// Returns contiguous, non-empty index ranges covering every word, left to right.
    public static func plan(chars: [Int], charsPerStop: CGFloat) -> [Range<Int>] {
        guard !chars.isEmpty else { return [] }
        let lens = chars.map { max(1, $0) }
        // Word i ends at cumulative character `ends[i]`, counting one space between words.
        var ends: [Int] = []
        var total = 0
        for (i, n) in lens.enumerated() { total += n + (i == 0 ? 0 : 1); ends.append(total) }
        let stops = max(1, min(lens.count, Int((CGFloat(total) / max(1, charsPerStop)).rounded())))

        // Break after the word whose end is nearest each even split point.
        var breaks: [Int] = []   // index of the last word in each stop but the final one
        for k in 1..<stops {
            let target = CGFloat(total) * CGFloat(k) / CGFloat(stops)
            var best = -1, bestD = CGFloat.infinity
            for i in 0..<(lens.count - 1) where i > (breaks.last ?? -1) {
                let d = abs(CGFloat(ends[i]) - target)
                if d < bestD { bestD = d; best = i }
            }
            if best >= 0 { breaks.append(best) }
        }
        var chunks: [Range<Int>] = []
        var start = 0
        for b in breaks { chunks.append(start..<(b + 1)); start = b + 1 }
        chunks.append(start..<lens.count)

        // Enforce the floor: fold any too-small stop into its smaller neighbor.
        let floor = minChars(charsPerStop: charsPerStop)
        func size(_ r: Range<Int>) -> Int { r.map { lens[$0] }.reduce(0, +) + (r.count - 1) }
        while chunks.count > 1, let i = chunks.indices.min(by: { size(chunks[$0]) < size(chunks[$1]) }),
              size(chunks[i]) < floor {
            let left = i > 0 ? size(chunks[i - 1]) : Int.max
            let right = i < chunks.count - 1 ? size(chunks[i + 1]) : Int.max
            let j = left <= right ? i - 1 : i + 1
            let merged = min(chunks[i].lowerBound, chunks[j].lowerBound)..<max(chunks[i].upperBound, chunks[j].upperBound)
            chunks[min(i, j)] = merged
            chunks.remove(at: max(i, j))
        }
        return chunks
    }

    /// The stops of `line` as horizontal extents, left to right.
    public static func stops(of line: PacerLine, charsPerStop: CGFloat) -> [ClosedRange<CGFloat>] {
        plan(chars: line.chars, charsPerStop: charsPerStop).map {
            line.words[$0.lowerBound].lowerBound...line.words[$0.upperBound - 1].upperBound
        }
    }
}
