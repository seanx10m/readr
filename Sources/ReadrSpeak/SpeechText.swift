import Foundation

/// A span of the full text sent to a remote voice as one request.
struct TextChunk: Equatable {
    var range: NSRange
}

/// Splits text into request-sized pieces: whole sentences grouped to roughly 200-400
/// characters, with a short first chunk so the first audio arrives fast.
enum TextChunker {
    static let minLength = 200
    static let maxLength = 400
    static let firstMaxLength = 160

    /// Chunks covering `text` from UTF-16 offset `start`, in order, each trimmed of
    /// surrounding whitespace. Chunks with no letter or digit are dropped (a server
    /// has nothing to say for them).
    static func chunks(in text: NSString, from start: Int = 0,
                       minLength: Int = minLength, maxLength: Int = maxLength,
                       firstMaxLength: Int = firstMaxLength) -> [TextChunk] {
        let start = max(0, min(start, text.length))
        guard start < text.length else { return [] }

        // Sentence pieces, each no longer than maxLength.
        var pieces: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: start, length: text.length - start),
                                 options: [.bySentences, .substringNotRequired]) { _, _, enclosing, _ in
            // `enclosing` keeps trailing whitespace, so pieces tile the text.
            pieces.append(contentsOf: split(enclosing, in: text, maxLength: maxLength))
        }
        if pieces.isEmpty { pieces = split(NSRange(location: start, length: text.length - start), in: text, maxLength: maxLength) }

        var out: [TextChunk] = []
        var cur: NSRange?
        func flush() {
            if let c = cur, let t = trimmed(c, in: text) { out.append(TextChunk(range: t)) }
            cur = nil
        }
        for p in pieces {
            guard let c = cur else { cur = p; continue }
            let grown = NSRange(location: c.location, length: NSMaxRange(p) - c.location)
            let grownLength = trimmed(grown, in: text)?.length ?? grown.length
            let fits: Bool
            if out.isEmpty {
                fits = grownLength <= firstMaxLength          // a short opener: first audio sooner
            } else {
                fits = (trimmed(c, in: text)?.length ?? 0) < minLength && grownLength <= maxLength
            }
            if fits { cur = grown } else { flush(); cur = p }
        }
        flush()
        return out.filter { hasContent($0.range, in: text) }
    }

    private static func hasContent(_ r: NSRange, in text: NSString) -> Bool {
        text.substring(with: r).unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    private static func trimmed(_ r: NSRange, in text: NSString) -> NSRange? {
        var lo = r.location, hi = NSMaxRange(r)
        let ws = CharacterSet.whitespacesAndNewlines
        while lo < hi, let u = UnicodeScalar(text.character(at: lo)), ws.contains(u) { lo += 1 }
        while hi > lo, let u = UnicodeScalar(text.character(at: hi - 1)), ws.contains(u) { hi -= 1 }
        return hi > lo ? NSRange(location: lo, length: hi - lo) : nil
    }

    /// Breaks an over-long span at the last clause break (or space) before `maxLength`.
    private static func split(_ r: NSRange, in text: NSString, maxLength: Int) -> [NSRange] {
        var out: [NSRange] = []
        var lo = r.location
        let end = NSMaxRange(r)
        while end - lo > maxLength {
            let window = NSRange(location: lo, length: maxLength)
            var cut = -1
            for set in [CharacterSet(charactersIn: ",;:"), .whitespacesAndNewlines] {
                let f = text.rangeOfCharacter(from: set, options: .backwards, range: window)
                if f.location != NSNotFound, f.location > lo + maxLength / 2 { cut = NSMaxRange(f); break }
            }
            if cut < 0 { cut = lo + maxLength }
            // Never cut inside a surrogate pair.
            if cut < end, UTF16.isTrailSurrogate(text.character(at: cut)) { cut += 1 }
            out.append(NSRange(location: lo, length: cut - lo))
            lo = cut
        }
        if lo < end { out.append(NSRange(location: lo, length: end - lo)) }
        return out
    }
}

/// A word and when it is spoken within one clip.
struct TimedWord: Equatable {
    var start: Double       // seconds
    var end: Double
    var range: NSRange      // UTF-16, into the text the clip was made from
}

enum WordTiming {
    /// Guessed timings: the clip duration spread over the words by character count,
    /// plus a pause weight after punctuation. Highlight ranges drop edge punctuation.
    static func estimate(text: NSString, duration: Double) -> [TimedWord] {
        var tokens: [(range: NSRange, weight: Double)] = []
        var i = 0
        let ws = CharacterSet.whitespacesAndNewlines
        func isSpace(_ k: Int) -> Bool { UnicodeScalar(text.character(at: k)).map(ws.contains) ?? false }
        while i < text.length {
            while i < text.length, isSpace(i) { i += 1 }
            let s = i
            while i < text.length, !isSpace(i) { i += 1 }
            guard i > s else { break }
            let tok = NSRange(location: s, length: i - s)
            // A paragraph break after the token adds a longer pause.
            var j = i, newlines = 0
            while j < text.length, isSpace(j) { if text.character(at: j) == 10 { newlines += 1 }; j += 1 }
            let hasNext = j < text.length
            var w = Double(tok.length) + (hasNext ? pause(after: text.substring(with: tok)) : 0)
            if newlines > 1 { w += 4 }
            tokens.append((highlight(tok, in: text), w))
        }
        let total = tokens.reduce(0) { $0 + $1.weight }
        guard total > 0, duration > 0 else { return [] }
        var t = 0.0
        return tokens.map { tok in
            let d = duration * tok.weight / total
            defer { t += d }
            return TimedWord(start: t, end: t + d, range: tok.range)
        }
    }

    /// Character-count equivalents of the pause after a token.
    private static func pause(after token: String) -> Double {
        guard let last = token.last(where: { !"\"')]}\u{201D}\u{2019}".contains($0) }) else { return 0 }
        switch last {
        case ".", "!", "?", "\u{2026}": return 5
        case ",", ";", ":", "\u{2014}", "\u{2013}": return 2.5
        default: return 0
        }
    }

    /// `r` without leading and trailing characters that are neither letters nor digits.
    static func highlight(_ r: NSRange, in text: NSString) -> NSRange {
        func isWordChar(_ k: Int) -> Bool {
            // A surrogate half belongs to an emoji or other symbol: keep it.
            let c = text.character(at: k)
            if UTF16.isLeadSurrogate(c) || UTF16.isTrailSurrogate(c) { return true }
            return UnicodeScalar(c).map { CharacterSet.alphanumerics.contains($0) } ?? false
        }
        var lo = r.location, hi = NSMaxRange(r)
        while lo < hi, !isWordChar(lo) { lo += 1 }
        while hi > lo, !isWordChar(hi - 1) { hi -= 1 }
        return hi > lo ? NSRange(location: lo, length: hi - lo) : r
    }

    /// Maps server word offsets, counted in Unicode scalars of `text` (Python string
    /// indices), to UTF-16 ranges. Offsets outside the text are clamped or the word dropped.
    static func fromServer(_ words: [(word: String, start: Double, end: Double, charStart: Int, charEnd: Int)],
                           in text: String) -> [TimedWord] {
        let scalars = text.unicodeScalars
        var utf16At: [Int] = [0]
        utf16At.reserveCapacity(scalars.count + 1)
        var acc = 0
        for s in scalars { acc += s.utf16.count; utf16At.append(acc) }
        let n = scalars.count
        return words.compactMap { w in
            guard w.charStart >= 0, w.charStart < n, w.charEnd > w.charStart else { return nil }
            let lo = utf16At[w.charStart], hi = utf16At[min(w.charEnd, n)]
            // Servers count trailing punctuation in the word ("there,"); the highlight does not.
            let r = highlight(NSRange(location: lo, length: hi - lo), in: text as NSString)
            return TimedWord(start: w.start, end: max(w.end, w.start), range: r)
        }.sorted { $0.start < $1.start }
    }

    /// Index of the word being spoken at `time`: the last one that has started.
    static func index(at time: Double, in words: [TimedWord]) -> Int? {
        var lo = 0, hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if words[mid].start <= time { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? lo - 1 : nil
    }
}
