import CoreGraphics
import Foundation
import os

/// Matches the words being spoken to the words visible on screen (from OCR), so the
/// read-along underline knows where each spoken word is. OCR misreads and skipped
/// words are expected: the walk tolerates small gaps on either side and leaves
/// unmatched words as nil rather than guessing.
enum ReadAlongAligner {
    struct ScreenWord: Equatable {
        let text: String
        let rect: CGRect
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    static let log = Logger(subsystem: "com.seanmuse.readr", category: "read-along")

    /// One rect (or nil) per spoken word, starting at spoken index `from`. When the same
    /// words appear more than once on screen (a chat and a terminal, a quote), the copy
    /// nearest `near` wins.
    static func align(spoken: [String], screen: [ScreenWord], from: Int = 0, near: CGPoint? = nil) -> [CGRect?] {
        var out = [CGRect?](repeating: nil, count: spoken.count)
        let s = spoken.map(normalize)
        let o = screen.map { normalize($0.text) }
        guard from < s.count, !o.isEmpty else { return out }

        // Anchor: the screen position where the next few spoken words match best.
        guard let (start, j0) = anchor(s, from: from, in: o, screen: screen, near: near) else { return out }
        var i = start, j = j0
        while i < s.count && j < o.count {
            if s[i].isEmpty { i += 1; continue }
            if similar(s[i], o[j]) { out[i] = screen[j].rect; i += 1; j += 1; continue }
            // Look a little ahead on either side for the next agreement.
            if let dj = (1...3).first(where: { j + $0 < o.count && similar(s[i], o[j + $0]) }) {
                j += dj; continue
            }
            if let di = (1...2).first(where: { i + $0 < s.count && similar(s[i + $0], o[j]) }) {
                i += di; continue
            }
            i += 1; j += 1 // a misread word on both sides: step over it
        }
        return out
    }

    /// Finds where reading starts on screen: returns (spoken index, screen index).
    /// Candidates start where the screen shows one of the first two upcoming words, and
    /// are scored by how many of the next six words follow in order, allowing for a
    /// couple of words OCR dropped or misread.
    private static func anchor(_ s: [String], from: Int, in o: [String], screen: [ScreenWord],
                               near: CGPoint?) -> (Int, Int)? {
        let idx = Array((from..<s.count).filter { !s[$0].isEmpty }.prefix(6))
        guard !idx.isEmpty else { return nil }
        let probe = idx.map { s[$0] }
        var cands: [(i: Int, j: Int, score: Int)] = []
        for j in o.indices {
            for start in 0..<min(2, probe.count) where similar(probe[start], o[j]) {
                var k = start, m = j, matched = 0
                while k < probe.count, m < o.count, m < j + probe.count + 2 {
                    if similar(probe[k], o[m]) { matched += 1; k += 1; m += 1 }
                    else if k + 1 < probe.count, similar(probe[k + 1], o[m]) { k += 1 }
                    else { m += 1 }
                }
                cands.append((idx[start], j, matched))
            }
        }
        let top = cands.map(\.score).max() ?? 0
        let needed = probe.count <= 2 ? probe.count : max(2, (probe.count + 1) / 2)
        guard top >= needed else {
            log.info("no anchor: best \(top)/\(probe.count) needed \(needed), \(o.count) screen words")
            return nil
        }
        let best = cands.filter { $0.score == top }
        let pick = near.map { p in
            best.min { dist(screen[$0.j].rect, p) < dist(screen[$1.j].rect, p) }!
        } ?? best[0]
        log.info("anchor \(top)/\(probe.count) at screen word \(pick.j) of \(o.count), \(best.count) candidates")
        return (pick.i, pick.j)
    }

    private static func dist(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        hypot(r.midX - p.x, r.midY - p.y)
    }

    /// Equal, or one edit apart for words long enough that OCR slips are likely.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard a.count >= 4, b.count >= 4, abs(a.count - b.count) <= 1 else { return false }
        return editDistance(a, b) <= 1
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + [Int](repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }
}
