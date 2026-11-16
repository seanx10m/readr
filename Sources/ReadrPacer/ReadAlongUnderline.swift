import AppKit
import ReadrKit

/// While Speak reads aloud, glides the pacer underline under each spoken word in the
/// app the text came from.
///
/// Word positions come from the publisher when it has them (a screen-region read).
/// Otherwise this reads the frontmost window with OCR and aligns the spoken words to
/// what is visible. Positions go stale the moment the page scrolls, so a scroll hides
/// the underline and, once scrolling settles, it looks again from the current word.
/// It also looks again when speech reaches a word it never found.
@MainActor
final class ReadAlongUnderline {
    private var token: AnyObject?
    private let renderer = UnderlineRenderer()
    private var spoken: [(text: String, range: NSRange)] = []
    private var rects: [CGRect?] = []
    private var source: ReadAlong.Source = .other
    private var current: Int?
    private var lastSeen: CGRect?
    private var paused = false
    private var scan: Task<Void, Never>?
    private var scannedFrom = -1
    private var rescanAfterScroll = false
    private var defaultsObserver: NSObjectProtocol?
    private var scrollMonitor: Any?
    private var scrollSettle: Timer?
    private var wasEnabled = ReadAlong.shared.isEnabled

    func start() {
        guard token == nil else { return }
        token = ReadAlong.shared.observe { [weak self] e in self?.handle(e) }
        // The panel can flip the toggle mid-read: hide or reappear right away.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.enabledMayHaveChanged() } }
    }

    func stop() {
        token = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        reset()
    }

    // MARK: - Events

    private func handle(_ e: ReadAlong.Event) {
        switch e {
        case let .began(text, words, src):
            reset()
            guard src != .other else { return }
            source = src
            if words.isEmpty {
                spoken = Self.tokenize(text)
                rects = Array(repeating: nil, count: spoken.count)
            } else {
                spoken = words.map { ($0.text, $0.range) }
                rects = words.map(\.screenRect)
            }
            watchScrolling(true)
            DebugLog.write("read-along", "began \(src): \(spoken.count) words, \(rects.compactMap { $0 }.count) placed, enabled \(ReadAlong.shared.isEnabled)")
            if ReadAlong.shared.isEnabled, rects.allSatisfy({ $0 == nil }) { look(from: 0) }
        case let .spoke(range):
            guard !spoken.isEmpty, let i = Self.index(of: range, in: spoken) else { return }
            current = i
            if i < 3 || i % 10 == 0 || rects[i] == nil {
                DebugLog.write("read-along", "spoke #\(i) rect \(rects[i].map { "\($0.integral)" } ?? "nil") scanning \(scan != nil) rescanAfterScroll \(rescanAfterScroll)")
            }
            guard ReadAlong.shared.isEnabled, !rescanAfterScroll else { return }
            if rects[i] != nil { draw() } else if i > scannedFrom { look(from: i) }
        case .paused:
            paused = true; draw()
        case .resumed:
            paused = false; draw()
        case .ended:
            reset()
        }
    }

    private func enabledMayHaveChanged() {
        let on = ReadAlong.shared.isEnabled
        guard on != wasEnabled else { return }
        wasEnabled = on
        if !on { scan?.cancel(); scan = nil; renderer.hide(); return }
        guard let i = current else { return }
        if rects.indices.contains(i), rects[i] != nil { draw() } else { scannedFrom = -1; look(from: i) }
    }

    private func reset() {
        scan?.cancel(); scan = nil
        watchScrolling(false)
        spoken = []; rects = []; current = nil; lastSeen = nil
        paused = false; scannedFrom = -1; rescanAfterScroll = false
        renderer.hide()
    }

    // MARK: - Scrolling

    private func watchScrolling(_ on: Bool) {
        if on, scrollMonitor == nil {
            scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
                MainActor.assumeIsolated { self?.didScroll() }
            }
        } else if !on, let m = scrollMonitor {
            NSEvent.removeMonitor(m); scrollMonitor = nil
            scrollSettle?.invalidate(); scrollSettle = nil
        }
    }

    /// Every known position is now wrong. Hide, forget them, and look again once the
    /// page stops moving (momentum scrolling keeps sending events until it does).
    private func didScroll() {
        guard !spoken.isEmpty else { return }
        if !rescanAfterScroll { DebugLog.write("read-along", "scroll: hiding, will rescan") }
        rescanAfterScroll = true
        renderer.hide()
        scan?.cancel(); scan = nil
        rects = Array(repeating: nil, count: rects.count)
        if case .screenRegion = source { source = .selection(bounds: nil) } // the region moved with the page
        scrollSettle?.invalidate()
        scrollSettle = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.rescanAfterScroll = false
                guard ReadAlong.shared.isEnabled, let i = self.current else { return }
                self.scannedFrom = -1
                self.look(from: i)
            }
        }
    }

    // MARK: - Finding and drawing

    private func draw() {
        guard ReadAlong.shared.isEnabled, let i = current, rects.indices.contains(i), let r = rects[i] else { return }
        lastSeen = r
        if i < 3 || i % 10 == 0 { DebugLog.write("read-along", "draw #\(i) at \(r.integral)") }
        let s = PacerSettings.snapshot()
        renderer.show(x: r.minX, y: r.maxY + max(1, r.height * 0.08), width: r.width,
                      weight: s.weight, colorHex: s.colorHex, glide: 0.09, opacity: paused ? 0.45 : 0.92)
    }

    /// OCR the likely area and align the spoken words from index `from` onward.
    /// Tries a band around where the word probably is first (accurate OCR there takes
    /// ~0.2s), and only falls back to the whole window or display (~0.8s) if that misses.
    private func look(from: Int) {
        guard scan == nil else { return }
        guard let region = searchRegion() else { DebugLog.write("read-along", "look(\(from)): no search region"); return }
        scannedFrom = from
        let texts = spoken.map(\.text)
        let near = hint()
        var tries = [region]
        if let p = near, region.height > 1000 {
            let band = region.intersection(CGRect(x: region.minX, y: p.y - 450, width: region.width, height: 900))
            if !band.isNull, band.height > 100 { tries.insert(band, at: 0) }
        }
        DebugLog.write("read-along", "look(\(from)) in \(tries.map { "\($0.integral)" }) near \(near.map { "\($0)" } ?? "nil")")
        scan = Task { @MainActor in
            for area in tries {
                let t0 = Date()
                let screen = await TextLocator.words(in: area)
                if Task.isCancelled { return } // a newer scan owns `scan` now
                guard !self.spoken.isEmpty, !self.rescanAfterScroll else { self.scan = nil; return }
                let found = ReadAlongAligner.align(spoken: texts, screen: screen, from: from, near: near)
                DebugLog.write("read-along", String(format: "  area %@: %d screen words in %.2fs, matched %d of %d from #%d", "\(area.integral)", screen.count, Date().timeIntervalSince(t0), found[from...].compactMap { $0 }.count, found.count - from, from))
                guard found[from...].contains(where: { $0 != nil }) else { continue }
                for (k, r) in found.enumerated() where k >= from && r != nil { self.rects[k] = r }
                break
            }
            self.scan = nil
            self.draw()
        }
    }

    /// Where the text is likely to be: the region it was read from, else the frontmost
    /// window (much smaller and cleaner for OCR than the whole display), else the display.
    private func searchRegion() -> CGRect? {
        switch source {
        case let .screenRegion(r):
            return r
        case let .selection(bounds):
            if let w = TextLocator.frontmostWindowFrame() { return w }
            let anchor = bounds.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGEvent(source: nil)?.location ?? .zero
            return OverlayWindow.screen(containingGlobal: anchor).map { OverlayWindow.globalFrame(of: $0) }
        case .other:
            return nil
        }
    }

    /// Where the current word most likely is, to choose between repeated copies.
    private func hint() -> CGPoint? {
        if let r = lastSeen { return CGPoint(x: r.midX, y: r.midY) }
        if case let .selection(b?) = source { return CGPoint(x: b.midX, y: b.midY) }
        return CGEvent(source: nil)?.location
    }

    // MARK: - Words

    nonisolated static func tokenize(_ text: String) -> [(text: String, range: NSRange)] {
        var out: [(String, NSRange)] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { w, r, _, _ in
            if let w { out.append((w, NSRange(r, in: text))) }
        }
        return out
    }

    /// The word the synthesizer's range falls in: first overlap, else the last word that
    /// starts before it.
    nonisolated static func index(of range: NSRange, in words: [(text: String, range: NSRange)]) -> Int? {
        var lo = 0, hi = words.count - 1, best: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if words[mid].range.location <= range.location { best = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if let b = best, b + 1 < words.count, NSMaxRange(words[b].range) <= range.location,
           NSIntersectionRange(words[b + 1].range, range).length > 0 { return b + 1 }
        return best ?? (words.isEmpty ? nil : 0)
    }
}
