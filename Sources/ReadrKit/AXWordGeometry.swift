import ApplicationServices
import CoreGraphics
import Foundation

/// Exact on-screen word rects for a text selection, straight from Accessibility
/// (`kAXBoundsForRangeParameterizedAttribute`), so Speak's read-along underline needs no
/// OCR and no Screen Recording when the app exposes its text.
///
/// Coordinates: AX returns global points with a TOP-LEFT origin, y down. That is also the
/// convention of `ReadAlong` (see its header) and of the OCR path (`TextFlow.screenRect`),
/// so rects pass through untouched, with no flipping.
///
/// Everything here is best effort. Any doubt (no bounds, garbage rects, a text mismatch,
/// a slow app) returns nil or nil rects, and the caller falls back to OCR.
public protocol WordBoundsProvider {
    /// Screen bounds of `length` UTF-16 units starting at `location` of the element's text.
    func bounds(location: Int, length: Int) -> CGRect?
}

public enum AXWordGeometry {
    public struct Token: Equatable {
        public let text: String
        public let range: NSRange
    }

    /// At most this many words are queried per read.
    public static let maxWords = 3000
    /// Wall-clock budget for all AX queries of one read. Words past it stay unplaced (OCR fills in).
    public static let timeBudget: TimeInterval = 0.3
    /// Fewer placed words than this fraction of the spoken words means AX is not trustworthy here.
    static let minPlacedFraction = 0.5

    /// Apps whose AX bounds are known to be missing or wrong for web content: skip straight to OCR.
    static let knownNonAXPrefixes = [
        "com.google.Chrome", "org.chromium", "com.microsoft.edgemac", "com.brave.Browser",
        "com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.microsoft.VSCode",
        "org.mozilla.firefox", "com.spotify.client", "notion.id",
    ]

    public static func isKnownNonAX(bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return knownNonAXPrefixes.contains { id.hasPrefix($0) }
    }

    // MARK: - Pure parts

    /// Words of `text` with UTF-16 ranges (the same tokenization the read-along underline uses).
    public static func tokens(of text: String) -> [Token] {
        var out: [Token] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { w, r, _, _ in
            if let w { out.append(Token(text: w, range: NSRange(r, in: text))) }
        }
        return out
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    /// A word rect is plausible when it is finite, non-empty, word-sized, and (when the
    /// selection bounds are known) inside them.
    public static func isValid(_ r: CGRect, within bounds: CGRect? = nil) -> Bool {
        guard r.origin.x.isFinite, r.origin.y.isFinite, r.width.isFinite, r.height.isFinite,
              r.width >= 1, r.height >= 1, r.width <= 2000, r.height <= 300 else { return false }
        if let b = bounds, !b.insetBy(dx: -6, dy: -6).contains(r) { return false }
        return true
    }

    /// Drops invalid rects, and everything when the app clearly returns one rect for every
    /// word (some views answer with the whole element's frame).
    public static func sanitize(_ rects: [CGRect?], within bounds: CGRect?) -> [CGRect?] {
        let checked = rects.map { r in r.flatMap { isValid($0, within: bounds) ? $0 : nil } }
        let placed = checked.compactMap { $0 }
        if placed.count >= 4, Set(placed.map { "\($0)" }).count <= 1 { return Array(repeating: nil, count: rects.count) }
        return checked
    }

    /// Carries per-token rects from the raw selection's words over to the spoken (reflowed)
    /// words. Reflow only joins lines and mends hyphenation, so words normally match one to
    /// one; a word mended across a line ("exam-" + "ple") takes the first half's rect.
    public static func carry(spoken: [Token], source: [Token], rects: [CGRect?]) -> [CGRect?] {
        var out = [CGRect?](repeating: nil, count: spoken.count)
        let s = spoken.map { normalize($0.text) }, o = source.map { normalize($0.text) }
        var j = 0
        for i in s.indices where j < o.count {
            if s[i] == o[j] { out[i] = rects[j]; j += 1; continue }
            if j + 1 < o.count, s[i] == o[j] + o[j + 1] { out[i] = rects[j]; j += 2; continue }
            if s[i].isEmpty { continue }
            // Resync: the next source word that matches this spoken word, a few ahead.
            if let d = (1...3).first(where: { j + $0 < o.count && o[j + $0] == s[i] }) {
                out[i] = rects[j + d]; j += d + 1
            }
        }
        return out
    }

    /// Queries `provider` for each word of the selection (capped and time-boxed) and returns
    /// one validated rect, or nil, per token.
    public static func rects(for tokens: [Token], selectionStart: Int, selectionBounds: CGRect?,
                             provider: WordBoundsProvider, maxWords: Int = maxWords,
                             budget: TimeInterval = timeBudget, now: () -> Date = Date.init) -> [CGRect?] {
        let deadline = now().addingTimeInterval(budget)
        var out = [CGRect?](repeating: nil, count: tokens.count)
        for (i, t) in tokens.enumerated() {
            if i >= maxWords || now() >= deadline { break }
            out[i] = provider.bounds(location: selectionStart + t.range.location, length: t.range.length)
        }
        return sanitize(out, within: selectionBounds)
    }

    /// The spoken words with their AX rects, or nil when AX should not be used (too few
    /// words got a plausible rect). `selectedText` is exactly what AX reported selected,
    /// starting at UTF-16 offset `selectionStart` of the element's text; `spoken` is what
    /// will be read (reflowed from it).
    public static func words(spoken: String, selectedText: String, selectionStart: Int,
                             selectionBounds: CGRect?, provider: WordBoundsProvider,
                             maxWords: Int = maxWords, budget: TimeInterval = timeBudget,
                             now: () -> Date = Date.init) -> [ReadAlong.Word]? {
        let source = tokens(of: selectedText)
        let spokenTokens = tokens(of: spoken)
        guard !source.isEmpty, !spokenTokens.isEmpty else { return nil }
        let raw = rects(for: source, selectionStart: selectionStart, selectionBounds: selectionBounds,
                        provider: provider, maxWords: maxWords, budget: budget, now: now)
        let carried = carry(spoken: spokenTokens, source: source, rects: raw)
        let placed = carried.compactMap { $0 }.count
        guard Double(placed) >= Double(spokenTokens.count) * minPlacedFraction else { return nil }
        return zip(spokenTokens, carried).map { ReadAlong.Word(text: $0.text, range: $0.range, screenRect: $1) }
    }
}

/// The real AX seam: asks one text element for the bounds of a character range.
public struct AXElementBounds: WordBoundsProvider {
    let element: AXUIElement

    public init(_ element: AXUIElement) {
        self.element = element
        // A hung app must not stall a read: short per-call timeout on this element.
        AXUIElementSetMessagingTimeout(element, 0.1)
    }

    public func bounds(location: Int, length: Int) -> CGRect? {
        guard let range = AXText.value(CFRange(location: location, length: length)),
              let value: AXValue = AXText.parameterized(element, kAXBoundsForRangeParameterizedAttribute, range)
        else { return nil }
        return AXText.rect(value)
    }
}
