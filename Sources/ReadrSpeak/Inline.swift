import Foundation

/// The small Markdown subset worth honoring when text is read aloud: **bold**, *italic*
/// and `code`. Markers are stripped and the inner text kept. The returned plain string
/// is what the panel both shows and speaks, so the karaoke highlight (which indexes the
/// spoken string) stays aligned with what is on screen.
///
/// Unmatched markers stay literal. Underscores are deliberately not emphasis: they
/// collide with identifiers like users_table and __init__.
enum InlineKind: Equatable { case bold, italic, code }

func parseInline(_ src: String) -> (text: String, runs: [(range: NSRange, kind: InlineKind)]) {
    let chars = Array(src)
    let n = chars.count
    var out = String()
    var runs: [(range: NSRange, kind: InlineKind)] = []
    var i = 0

    func isSpace(_ c: Character) -> Bool { c == " " || c == "\t" || c == "\n" }
    func appendSpan(_ inner: [Character], _ kind: InlineKind) {
        let start = (out as NSString).length
        let s = String(inner)
        out += s
        runs.append((NSRange(location: start, length: (s as NSString).length), kind))
    }

    while i < n {
        let c = chars[i]
        // **bold**
        if c == "*", i + 1 < n, chars[i + 1] == "*" {
            var j = i + 2, inner: [Character] = [], closed = false
            while j < n {
                if chars[j] == "*", j + 1 < n, chars[j + 1] == "*" { closed = true; break }
                inner.append(chars[j]); j += 1
            }
            if closed && !inner.isEmpty { appendSpan(inner, .bold); i = j + 2; continue }
        }
        // *italic*: no whitespace just inside the markers, never across a line break.
        if c == "*", i + 1 < n, !isSpace(chars[i + 1]) {
            var j = i + 1, inner: [Character] = [], closed = false
            while j < n {
                if chars[j] == "*" { closed = true; break }
                if chars[j] == "\n" { break }
                inner.append(chars[j]); j += 1
            }
            if closed, let last = inner.last, !isSpace(last) { appendSpan(inner, .italic); i = j + 1; continue }
        }
        // `code`
        if c == "`" {
            var j = i + 1, inner: [Character] = [], closed = false
            while j < n {
                if chars[j] == "`" { closed = true; break }
                if chars[j] == "\n" { break }
                inner.append(chars[j]); j += 1
            }
            if closed && !inner.isEmpty { appendSpan(inner, .code); i = j + 1; continue }
        }
        out.append(c); i += 1
    }
    return (out, runs)
}
