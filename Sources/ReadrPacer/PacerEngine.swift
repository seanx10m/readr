import CoreGraphics
import Foundation

// The pacer's brain, with no AppKit in it, so it is fully unit-testable.
//
// It is driven by RELATIVE mouse motion, not by where the pointer is:
// - Sideways: deltas times Reach times a speed curve, applied immediately. A slow hand
//   gives fine control and a fast hand sweeps a whole line.
// - Vertical: deltas fill a sticky accumulator that sideways motion drains, so a sloppy
//   swipe never changes lines. Only a deliberate push (Line lock x line height) does.
// - Line return: reach the end of a line and swing back left, and the guide drops to the
//   next line. A quick flick left does the same from mid-line.
// - Output: a 1 Euro filter (Casiez et al., CHI 2012) smooths jitter when the hand is
//   slow and gets out of the way when it is fast, plus 12 ms of prediction.
//
// All geometry is in global screen points, y pointing down (CoreGraphics convention).

public struct PacerLine: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var x0: CGFloat
    public var x1: CGFloat
    /// Horizontal extents of each word, left to right.
    public var words: [ClosedRange<CGFloat>]
    /// Each word's length in characters, parallel to `words`. Estimated from its width
    /// when the text is unknown.
    public var chars: [Int]

    public init(top: CGFloat, bottom: CGFloat, x0: CGFloat, x1: CGFloat, words: [ClosedRange<CGFloat>],
                chars: [Int]? = nil) {
        self.top = top; self.bottom = bottom; self.x0 = x0; self.x1 = x1
        self.words = words.isEmpty ? [x0...max(x0, x1)] : words
        if let chars, chars.count == self.words.count {
            self.chars = chars
        } else {
            // About half an em per character, and OCR line boxes are roughly an em tall.
            let em = max(1, bottom - top)
            self.chars = self.words.map { max(1, Int((($0.upperBound - $0.lowerBound) / (em * 0.5)).rounded())) }
        }
    }

    public var mid: CGFloat { (top + bottom) / 2 }
    public var height: CGFloat { bottom - top }
    var width: CGFloat { x1 - x0 }
}

public enum PacerStyle: String, CaseIterable, Sendable {
    /// Glides with the hand, a short bar centered on it.
    case finger
    /// Snaps to the word under the hand.
    case word
    /// Snaps to a few fixed stops per line, planned by character count (`ChunkPlanner`).
    case chunk
}

/// How the chunk-jump mark gets from one stop to the next.
public enum ChunkMotion: String, CaseIterable, Sendable {
    /// The mark visibly moves to the next stop.
    case slide
    /// The mark jumps to the next stop along a small arc, like a hop.
    case hop
    /// The mark is simply there at the next stop, with no motion.
    case appear

    public var label: String {
        switch self {
        case .slide: "Slide"
        case .hop: "Hop"
        case .appear: "Appear"
        }
    }
}

/// The shape drawn at the reading spot.
public enum PacerMark: String, CaseIterable, Sendable {
    /// A rounded bar under the words.
    case underline
    /// A small triangle above the line, pointing down at the words.
    case pointer
    /// A round dot under the words.
    case dot
    /// A soft marker-pen highlight over the words.
    case highlight
    /// An outline around the words.
    case box
    /// A slim screwdriver above and to the right, tip down at the words at 45 degrees.
    case driver

    public var label: String {
        switch self {
        case .underline: "Underline"
        case .pointer: "Pointer"
        case .dot: "Dot"
        case .highlight: "Highlight"
        case .box: "Box"
        case .driver: "Driver"
        }
    }
}

/// What the guide looks like around the reading spot. The underline is always drawn; the
/// band and spotlight add a whole-line treatment (both are "reading ruler" designs).
public enum PacerGuide: String, CaseIterable, Sendable {
    /// Just the underline under the words at your hand.
    case underline
    /// A soft tinted bar across the whole current line.
    case band
    /// Everything except the current line is dimmed.
    case spotlight

    public var label: String {
        switch self {
        case .underline: "Underline"
        case .band: "Band"
        case .spotlight: "Spotlight"
        }
    }
}

public struct PacerTuning: Equatable, Sendable {
    public var style: PacerStyle = .finger
    public var reach: CGFloat = 2.2
    public var lineLock: CGFloat = 1.6
    public var autoLineReturn = true
    public var flickToNextLine = true
    /// Keep pushing right past the end of a line and the guide wraps to the next one.
    public var pushToNextLine = true
    /// Chunk jump: how big each stop is, in Readr words (`ChunkPlanner.charsPerWord`).
    public var chunkWords: CGFloat = 3.5
    public init() {}
}

/// Where to draw: a horizontal segment whose top edge sits at `y`.
public struct Underline: Equatable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var width: CGFloat
    public var lineIndex: Int
    /// Which stop on the line the mark is at (chunk jump), else 0.
    public var stop: Int = 0
}

struct OneEuroFilter {
    var minCutoff: Double = 1.5
    var beta: Double = 0.03
    var dCutoff: Double = 1
    private(set) var x: Double?
    private(set) var dx: Double = 0

    private static func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        1 / (1 + 1 / (2 * .pi * cutoff * dt))
    }

    mutating func reset(_ v: Double) { x = v; dx = 0 }

    mutating func filter(_ v: Double, dt: Double) -> Double {
        guard let prev = x else { x = v; return v }
        let d = (v - prev) / dt
        dx += Self.alpha(dCutoff, dt) * (d - dx)
        let next = prev + Self.alpha(minCutoff + beta * abs(dx), dt) * (v - prev)
        x = next
        return next
    }
}

public struct PacerEngine {
    public private(set) var lines: [PacerLine]
    public private(set) var lock: Int
    public var tuning: PacerTuning

    private var vx: CGFloat
    private var vAcc: CGFloat = 0
    private var reachedEnd = false
    /// False after a step, until the hand moves right, so a step onto a line's end never arms a line return.
    private var returnArmed = true
    /// Travel past the line's right edge since the guide got there, in guide points.
    private var overshoot: CGFloat = 0
    /// False right after a push wraps, until the hand lifts or moves left, so one long
    /// swipe never skips several lines.
    private var pushArmed = true
    private var graceUntil: TimeInterval = 0
    private var flicks: [(t: TimeInterval, dx: CGFloat)] = []
    private var euro = OneEuroFilter()
    private var lastT: TimeInterval
    private var drawX: CGFloat

    private static let lead: Double = 0.012

    /// How far past the end a push must carry before the guide wraps: an eighth of the line
    /// (at least two line heights). Short, so going on to the next line is one easy push to
    /// the right, but long enough that resting at the end never wraps by itself.
    static func pushDistance(line: PacerLine) -> CGFloat { max(line.width * 0.12, line.height * 2) }

    /// After a wrap, the guide re-arms the next push once it has covered this much of the
    /// new line, so a reader can keep going right line after line while a single flick
    /// still cannot skip a line unread.
    static let rearmFraction: CGFloat = 0.6

    /// Starts on the line nearest `point`. Returns nil when there are no lines.
    public init?(lines: [PacerLine], at point: CGPoint, tuning: PacerTuning, time: TimeInterval) {
        guard let i = Self.nearestLine(in: lines, toY: point.y, x: point.x) else { return nil }
        self.lines = lines
        self.lock = i
        self.tuning = tuning
        let c = lines[i]
        vx = min(max(point.x, c.x0), c.x1)
        drawX = vx
        lastT = time
        euro.reset(Double(vx))
    }

    public var currentLine: PacerLine { lines[lock] }

    /// Typical distance between lines, used to scale the vertical lock.
    var lineHeight: CGFloat {
        if let n = neighbor(of: lock, below: true) { return min(lines[n].mid - lines[lock].mid, lines[lock].height * 2.2) }
        return lines[lock].height * 1.5
    }

    /// True when the guide is on the last or first line we know about, so the caller
    /// should look for more text beyond it.
    public var isAtTextEdge: Bool {
        neighbor(of: lock, below: true) == nil || neighbor(of: lock, below: false) == nil
    }

    /// Chunk jump: the stops of line `i`, left to right.
    func stops(on i: Int) -> [ClosedRange<CGFloat>] {
        ChunkPlanner.stops(of: lines[i], charsPerStop: ChunkPlanner.charsPerStop(words: tuning.chunkWords))
    }

    /// Chunk jump: every stop on every line read so far, as global rects (the stop's
    /// x-extent, its line's top and height). They depend only on the text, never on where
    /// the hand is, so the dots drawn from them stay put while the mark moves.
    /// Empty in other styles.
    public var stopRects: [CGRect] {
        guard tuning.style == .chunk else { return [] }
        return lines.indices.flatMap { i in
            stops(on: i).map { CGRect(x: $0.lowerBound, y: lines[i].top, width: $0.upperBound - $0.lowerBound, height: lines[i].height) }
        }
    }

    public var underline: Underline {
        let c = lines[lock]
        let x: CGFloat, w: CGFloat
        var stop = 0
        switch tuning.style {
        case .chunk:
            let stops = stops(on: lock)
            stop = Self.unitIndex(of: drawX, in: stops)
            x = stops[stop].lowerBound
            w = stops[stop].upperBound - stops[stop].lowerBound
        case .word:
            let k = Self.unitIndex(of: drawX, in: c.words)
            x = c.words[k].lowerBound
            w = c.words[k].upperBound - c.words[k].lowerBound
        case .finger:
            w = min(c.height * 2.6, c.width)
            x = min(max(drawX - w / 2, c.x0), c.x1 - w)
        }
        return Underline(x: x, y: c.bottom + max(1, c.height * 0.08), width: w, lineIndex: lock, stop: stop)
    }

    /// Which of the left-to-right `units` (stops or words) the point `x` is at: the one
    /// whose side of the gap midpoint it falls on.
    static func unitIndex(of x: CGFloat, in units: [ClosedRange<CGFloat>]) -> Int {
        for i in 0..<(units.count - 1) where x < (units[i].upperBound + units[i + 1].lowerBound) / 2 { return i }
        return units.count - 1
    }

    // MARK: - Step back / forward

    /// Moves the guide one unit back (`forward: false`) or ahead: one stop in Chunk jump, one
    /// word in Word by word, about one word-width in Smoothly. At the start of a line, back
    /// goes to the end of the line above; at the end, forward goes to the start of the line
    /// below. Returns false when there is nowhere to go (the first or last line we know of).
    /// Nothing else moves: the next hand motion continues from the new spot.
    @discardableResult
    public mutating func step(forward: Bool) -> Bool {
        let before = lock
        let c = lines[lock]
        var target: CGFloat
        switch tuning.style {
        case .chunk, .word:
            let units = tuning.style == .chunk ? stops(on: lock) : c.words
            let k = Self.unitIndex(of: drawX, in: units) + (forward ? 1 : -1)
            if units.indices.contains(k) {
                target = (units[k].lowerBound + units[k].upperBound) / 2
            } else {
                guard let n = neighbor(of: lock, below: forward) else { return false }
                lock = n
                let u = tuning.style == .chunk ? stops(on: n) : lines[n].words
                let edge = forward ? u[0] : u[u.count - 1]
                target = (edge.lowerBound + edge.upperBound) / 2
            }
        case .finger:
            let size = max(c.height, c.width / CGFloat(max(1, c.words.count)))
            if forward {
                if drawX >= c.x1 - 1 {
                    guard let n = neighbor(of: lock, below: true) else { return false }
                    lock = n; target = lines[n].x0
                } else {
                    target = min(c.x1, drawX + size)
                }
            } else if drawX <= c.x0 + 1 {
                guard let n = neighbor(of: lock, below: false) else { return false }
                lock = n; target = lines[n].x1
            } else {
                target = max(c.x0, drawX - size)
            }
        }
        let d = lines[lock]
        target = min(max(target, d.x0), d.x1)
        vx = target; drawX = target
        euro.reset(Double(target))
        vAcc = 0; overshoot = 0; flicks = []; reachedEnd = false
        // The reader is re-reading: reaching the end again must not arm a line return until
        // the hand moves right on its own.
        returnArmed = false
        pushArmed = true
        if lock != before { graceUntil = lastT + 0.3 }
        return true
    }

    // MARK: - Line focus

    /// The global rect Spotlight leaves undimmed: the current line plus `extra` lines on
    /// each side. Real neighbor lines are used where known; past the last known one the
    /// window grows by whole line pitches. The x-extent is the union of the lines in it.
    public func focusRect(extra: Int) -> CGRect {
        let c = lines[lock]
        var top = c.top, bottom = c.bottom, x0 = c.x0, x1 = c.x1
        let pitch = lineHeight
        for below in [false, true] {
            var i = lock, known = true, edge = below ? c.bottom : c.top
            for _ in 0..<max(0, extra) {
                if known, let n = neighbor(of: i, below: below) {
                    i = n
                    let l = lines[n]
                    edge = below ? l.bottom : l.top
                    x0 = min(x0, l.x0); x1 = max(x1, l.x1)
                } else {
                    known = false
                    edge += below ? pitch : -pitch
                }
            }
            if below { bottom = max(bottom, edge) } else { top = min(top, edge) }
        }
        return CGRect(x: x0, y: top, width: x1 - x0, height: bottom - top)
    }

    @discardableResult
    public mutating func move(dx: CGFloat, dy: CGFloat, time t: TimeInterval) -> Underline {
        if t - lastT > 0.15 || dx < 0 { pushArmed = true }
        if !pushArmed, vx >= lines[lock].x0 + lines[lock].width * Self.rearmFraction { pushArmed = true }
        if dx > 0 { returnArmed = true }
        let dtMs = min(max((t - lastT) * 1000, 1), 50)
        lastT = t
        let before = lock

        let speed = abs(dx) / dtMs
        vx += dx * tuning.reach * min(max(0.7 + 0.6 * speed, 0.7), 2)

        if abs(dy) > 1 { vAcc += dy }
        vAcc -= (vAcc < 0 ? -1 : 1) * min(abs(vAcc), abs(dx) * 0.6)
        if t < graceUntil && vAcc > 0 { vAcc = 0 }
        let threshold = lineHeight * tuning.lineLock
        if vAcc > threshold, let n = neighbor(of: lock, below: true) {
            lock = n; vAcc = 0; reachedEnd = false
        } else if vAcc < -threshold, let n = neighbor(of: lock, below: false) {
            lock = n; vAcc = 0; reachedEnd = false
        }

        var c = lines[lock]
        if tuning.pushToNextLine, pushArmed, lock == before {
            // Motion that would carry the guide beyond the end counts toward a wrap; any
            // step back left cancels it, so a pause at the end never wraps by itself.
            if vx > c.x1 + 2, dx > 0 { overshoot += vx - (c.x1 + 2) } else if dx < 0 { overshoot = 0 }
            if overshoot > Self.pushDistance(line: c), let n = neighbor(of: lock, below: true) {
                lock = n; reachedEnd = false; vAcc = 0; overshoot = 0; graceUntil = t + 0.7; flicks = []
                pushArmed = false
                c = lines[lock]; vx = c.x0
            }
        }
        vx = min(max(vx, c.x0 - 2), c.x1 + 2)

        if tuning.autoLineReturn {
            let last = c.words[c.words.count - 1]
            if vx >= (last.lowerBound + last.upperBound) / 2 {
                if returnArmed { reachedEnd = true }
            } else if reachedEnd, dx < 0, vx <= c.x0 + c.width * 0.3, let n = neighbor(of: lock, below: true) {
                lock = n; reachedEnd = false; vAcc = 0; graceUntil = t + 0.7
                c = lines[lock]; vx = min(max(vx, c.x0), c.x1)
            }
        }

        if tuning.flickToNextLine {
            flicks.append((t, dx))
            flicks.removeAll { t - $0.t > 0.12 }
            let sum = flicks.reduce(0) { $0 + $1.dx }
            let spanMs = max(16, (t - flicks[0].t) * 1000 + dtMs)
            if lock == before, sum < -45, sum / spanMs < -0.6, vx > c.x0 + c.width * 0.15,
               flicks.allSatisfy({ $0.dx <= 0 }), let n = neighbor(of: lock, below: true) {
                lock = n; reachedEnd = false; vAcc = 0; graceUntil = t + 0.7; flicks = []
                c = lines[lock]; vx = c.x0
            }
        }

        if lock != before { euro.reset(Double(vx)); overshoot = 0 }
        let f = euro.filter(Double(vx), dt: dtMs / 1000)
        drawX = lock != before ? vx : min(max(CGFloat(f + euro.dx * Self.lead), c.x0 - 2), c.x1 + 2)
        return underline
    }

    /// Swap in freshly read text (after a scroll or a re-scan), keeping the guide on the
    /// line now at screen height `y` and at the same horizontal spot.
    public mutating func replaceLines(_ new: [PacerLine], keepingY y: CGFloat) {
        guard let i = Self.nearestLine(in: new, toY: y, x: vx) else { return }
        lines = new
        lock = i
        let c = lines[i]
        vx = min(max(vx, c.x0), c.x1)
        drawX = vx
        vAcc = 0; reachedEnd = false; flicks = []; overshoot = 0
        euro.reset(Double(vx))
    }

    // MARK: - Geometry

    /// The nearest line above or below `i` that shares horizontal space with it, so
    /// multi-column layouts step down a column instead of jumping across.
    func neighbor(of i: Int, below: Bool) -> Int? {
        let c = lines[i]
        var best: Int?, bestDist = CGFloat.infinity
        for (j, l) in lines.enumerated() where j != i {
            let d = below ? l.mid - c.mid : c.mid - l.mid
            guard d > c.height * 0.5 else { continue }
            let overlap = min(c.x1, l.x1) - max(c.x0, l.x0)
            guard overlap > min(c.width, l.width) * 0.25 else { continue }
            if d < bestDist { bestDist = d; best = j }
        }
        return best
    }

    static func nearestLine(in lines: [PacerLine], toY y: CGFloat, x: CGFloat) -> Int? {
        var best: Int?, bestScore = CGFloat.infinity
        for (j, l) in lines.enumerated() {
            let gy = y < l.top ? l.top - y : (y > l.bottom ? y - l.bottom : 0)
            let gx = x < l.x0 ? l.x0 - x : (x > l.x1 ? x - l.x1 : 0)
            let score = gy * 1000 + gx * 10 + abs(y - l.mid)
            if score < bestScore { bestScore = score; best = j }
        }
        return best
    }
}
