import AppKit
import AVFoundation
import ReadrKit
import UniformTypeIdentifiers

// The karaoke panel: a floating, non-activating window that reads text aloud and
// highlights each word as it is spoken, auto-scrolling to follow.
//   - Click any word to read from there.
//   - Footer: voice, restart, previous/next sentence, pause (Space), stop (Esc), speed,
//     the on-screen underline toggle, and compact mode.
//   - Compact mode shrinks the panel to its control bar, for when you follow along on
//     the real text (the pacer's read-along underline) instead of in the panel.
//   - Drag anywhere to move; drag an edge or the grip to resize. Each mode remembers
//     its own frame.
//   - Every spoken word is published on `ReadAlong.shared`.
// Ported from the talk-to-me skill's talk-reader-live.

// MARK: - ReaderTheme theme

/// Reading panel colors and typography. Light mode, density first.
enum ReaderTheme {
    static func c(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }
    static let paper   = c(252, 252, 253)   // content surface
    static let gray10  = c(248, 248, 249)   // header/footer tint
    static let gray40  = c(218, 220, 229)   // borders and rules
    static let gray50  = c(186, 188, 197)   // resize grip, inactive toggle
    static let gray60  = c(154, 156, 165)   // upcoming text, muted captions
    static let gray80  = c(74, 76, 85)      // secondary controls
    static let gray100 = c(42, 44, 53)      // spoken text, headings
    static let teal10  = c(215, 239, 246)   // current-word fill
    static let alert   = c(184, 58, 48)     // a read that failed
    static let teal70  = c(26, 127, 147)    // primary control, active toggle, current-word rule

    /// Use Inter when installed, otherwise use the system font.
    static func font(_ size: CGFloat, _ style: String, system: NSFont.Weight) -> NSFont {
        NSFont(name: "Inter-\(style)", size: size)
            ?? NSFont(name: "Inter", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: system)
    }
}

// MARK: - Views

/// Text view that reports the character index of a click instead of selecting.
final class ClickableTextView: NSTextView {
    var onClickIndex: ((Int) -> Void)?
    /// Lines never get wider than this; the text centers in the view. `nil` fills it.
    var maxLineWidth: CGFloat? { didSet { needsLayout = true } }

    override func layout() {
        let inset = maxLineWidth.map { max(0, (bounds.width - $0) / 2).rounded() } ?? 0
        if textContainerInset.width != inset { textContainerInset = NSSize(width: inset, height: textContainerInset.height) }
        super.layout()
    }

    override func mouseDown(with event: NSEvent) {
        onClickIndex?(characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)))
    }
}

/// Bottom-right resize handle. Pins the top-left corner so the panel grows down and right.
final class ResizeGrip: NSView {
    var minSize = NSSize(width: 580, height: 184)
    private var startMouse = NSPoint.zero
    private var startFrame = NSRect.zero

    override func draw(_ dirty: NSRect) {
        ReaderTheme.gray50.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 1.5
        p.lineCapStyle = .round
        for d: CGFloat in [3, 7, 11] {
            p.move(to: NSPoint(x: bounds.maxX - d, y: bounds.minY))
            p.line(to: NSPoint(x: bounds.maxX, y: bounds.minY + d))
        }
        p.stroke()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with e: NSEvent) {
        guard let w = window else { return }
        startMouse = NSEvent.mouseLocation
        startFrame = w.frame
    }

    override func mouseDragged(with e: NSEvent) {
        guard let w = window else { return }
        let now = NSEvent.mouseLocation
        let newW = max(minSize.width, startFrame.width + (now.x - startMouse.x))
        let newH = max(minSize.height, startFrame.height - (now.y - startMouse.y))
        w.setFrame(NSRect(x: startFrame.minX, y: startFrame.maxY - newH, width: newW, height: newH),
                   display: true, animate: false)
    }
}

/// Borderless panels refuse key status by default, which would make Space and Esc dead.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - Panel

@MainActor
final class ReaderPanel: NSObject, NSWindowDelegate {
    private static let fullMinSize = NSSize(width: 580, height: 184)
    private static let compactSize = NSSize(width: 372, height: 48)

    private let apple = AppleSpeechEngine()
    private let remote = RemoteSpeechEngine()
    private var activeEngine: SpeechEngine?
    /// The user chose the Apple voice after a remote failure: it holds for this read only.
    private var forceApple = false
    private var phase: SpeechPhase = .idle
    private var panel: KeyablePanel?
    private var fullView: NSView!
    private var compactView: NSView!
    private var textView: ClickableTextView!
    private var caption: NSTextField!
    private var statusRow: NSStackView!
    private var statusWidthZero: NSLayoutConstraint!
    private var generating: GeneratingIndicator!
    private var errorLabel: NSTextField!
    private var fallbackButton: NSButton!
    private var voiceChip: NSButton!
    // Controls that exist in both modes, kept in sync.
    private var pauseButtons: [NSButton] = []
    private var speedChips: [NSButton] = []
    private var underlineButtons: [NSButton] = []
    // Surfaces that follow the theme.
    private var surfaces: [NSView] = []
    private var bars: [NSView] = []
    private var rules: [NSView] = []
    private var ghosts: [NSButton] = []
    private var style = SpeakSettings.readerStyle
    private var palette = ReaderPalette.light
    private var paintedEnd = 0
    private var paintedWord: NSRange?
    // Gist: a card over the text with an on-device summary and optional quiz.
    private var gistCard: NSView!
    private var gistText: NSTextView!
    private var gistButton: NSButton!
    private var gistQuizButton: NSButton!
    private var gistBullets: [String] = []
    private var gistQuestions: [QuizQuestion] = []
    private var gistAnswersShown = false
    private var gistStatus: String?
    private var gistTask: Task<Void, Never>?
    private var gistFor = ""
    private var sleep = SleepTimer.off
    private var sleepDeadline: Date?
    private var sleepClock: Timer?
    private let exporter = AudioExporter()
    private var defaultsObserver: NSObjectProtocol?
    private var appearanceObserver: NSObjectProtocol?

    private var text = ""
    private var ns: NSString = ""
    private var runs: [(range: NSRange, kind: InlineKind)] = []
    private var sentenceStarts: [Int] = [0]
    private var words: [ReadAlong.Word] = []
    private var readAlongSource: ReadAlong.Source = .other
    /// A read is in progress (speaking, paused, or waiting on audio).
    private var reading = false
    private var spokenIndex = 0     // start of the word being spoken, within `text`
    private var isPaused = false
    private var closeWork: DispatchWorkItem?

    /// True while the panel is on screen and has not finished reading.
    var isReading: Bool { panel?.isVisible == true && reading }

    override init() {
        super.init()
        for engine in [apple as SpeechEngine, remote] {
            engine.onWord = { [weak self, weak engine] r in
                guard let self, let engine, self.activeEngine === engine else { return }
                self.handleWord(r)
            }
            engine.onFinished = { [weak self, weak engine] in
                guard let self, let engine, self.activeEngine === engine else { return }
                self.finished()
            }
            engine.onPhase = { [weak self, weak engine] p in
                guard let self, let engine, self.activeEngine === engine else { return }
                self.applyPhase(p)
            }
        }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: SpeakSettings.readerStyleChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStyleIfChanged() }
        }
        appearanceObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if SpeakSettings.readerStyle.theme == .system { self?.applyStyle() } }
        }
    }

    deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        if let appearanceObserver { DistributedNotificationCenter.default().removeObserver(appearanceObserver) }
    }

    // MARK: Public

    /// Shows the panel (reusing it if open) and reads `raw` from the top.
    /// `words` carry screen geometry for the read-along underline; when given, their
    /// ranges index `raw` as-is, so inline Markdown is not stripped.
    func present(_ raw: String, title: String, source: String?,
                 words: [ReadAlong.Word] = [], readAlong: ReadAlong.Source = .other) {
        load(raw, title: title, source: source, words: words, readAlong: readAlong)
        panel?.orderFrontRegardless()

        forceApple = false
        styleVoiceChip()
        DebugLog.write("speak", "present: \(ns.length) chars, \(words.count) placed words, source \(readAlong), voice \(Voices.resolve(SpeakSettings.voice)?.name ?? "nil")")
        ReadAlong.shared.begin(text: text, words: words, source: readAlong)
        startWork?.cancel()
        guard SpeakSettings.swish else { speak(from: 0); return }
        // Silence a read already in progress now, not after the lead-in: its word
        // callbacks would index the new text, and its voice would talk over the swish.
        reading = false
        activeEngine?.stop()
        activeEngine = nil
        if isPaused { isPaused = false; applyPauseStyle() }
        Swish.play()
        let work = DispatchWorkItem { [weak self] in self?.speak(from: 0) }
        startWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Swish.leadIn, execute: work)
    }

    /// The first `speak` of a read, waiting out the swish; cancelled by `stop`.
    private var startWork: DispatchWorkItem?

    /// Fills the panel with `raw`, laid out in the current mode, without showing it or
    /// speaking. `present` shows it next; snapshot tests render it as is.
    func load(_ raw: String, title: String, source: String?,
              words: [ReadAlong.Word] = [], readAlong: ReadAlong.Source = .other) {
        closeWork?.cancel()
        if words.isEmpty {
            let parsed = parseInline(raw)
            text = parsed.text
            runs = parsed.runs
        } else {
            text = raw
            runs = []
        }
        ns = text as NSString
        self.words = words
        readAlongSource = readAlong
        sentenceStarts = Self.sentenceStarts(in: ns)

        if panel == nil { buildWindow() }
        captionTitle = title
        captionSource = source
        paintedEnd = 0
        paintedWord = nil
        if gistFor != text { hideGist(); gistBullets = []; gistQuestions = []; gistStatus = nil; gistFor = "" }
        style = SpeakSettings.readerStyle
        applyStyle()
        textView.scroll(.zero)
        styleControls()
        applyMode()
    }

    /// The view the panel shows in the current mode (full or compact).
    var contentView: NSView? { panel?.contentView }

    func stop() {
        DebugLog.write("speak", "stop (was reading: \(reading))\n  " + Thread.callStackSymbols.prefix(10).joined(separator: "\n  "))
        closeWork?.cancel()
        startWork?.cancel()
        setSleep(.off)
        hideGist()
        reading = false
        apple.stop()
        remote.stop()
        activeEngine = nil
        applyPhase(.idle)
        ReadAlong.shared.end()
        panel?.orderOut(nil)
    }

    // MARK: Speech

    private func speak(from start: Int) {
        closeWork?.cancel()
        startWork?.cancel()
        let baseOffset = max(0, min(start, ns.length))
        spokenIndex = baseOffset
        if isPaused { isPaused = false; applyPauseStyle() }
        reading = false                     // the engine switch below must not count as finishing
        let engine: SpeechEngine = forceApple || !SpeakSettings.provider().isRemote ? apple : remote
        if let old = activeEngine, old !== engine { old.stop() }
        activeEngine = engine
        paint(upTo: baseOffset, word: nil)
        guard baseOffset < ns.length else { finished(); return }

        // A restart after the read ended (a clicked word, the back button) starts a new read-along.
        if !ReadAlong.shared.isActive || ReadAlong.shared.text != text {
            ReadAlong.shared.begin(text: text, words: words, source: readAlongSource)
        }
        ReadAlong.shared.resume()

        reading = true
        wordCount = 0
        applyPhase(.idle)
        engine.speak(ns, from: baseOffset)
    }

    private var wordCount = 0

    /// The last word was spoken (or there was nothing left): close shortly, unless the
    /// user restarts from a word first.
    private func finished() {
        DebugLog.write("speak", "finished after \(wordCount) words, at \(spokenIndex) of \(ns.length)")
        reading = false
        applyPhase(.idle)
        paint(upTo: ns.length, word: nil)
        ReadAlong.shared.end()
        if sleep.closesWhenReadEnds { stop(); return }
        if gistCard?.isHidden == false { return }       // the gist is open: stay until the user closes it
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.stop() }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// Spoken trail in full ink up to `end`, the current word filled and underlined in teal.
    private func paint(upTo end: Int, word: NSRange?) {
        paintedEnd = end
        paintedWord = word
        guard let ts = textView?.textStorage, ts.length > 0 else { return }
        let full = NSRange(location: 0, length: ts.length)
        ts.beginEditing()
        ts.removeAttribute(.backgroundColor, range: full)
        ts.removeAttribute(.underlineStyle, range: full)
        ts.removeAttribute(.underlineColor, range: full)
        ts.addAttribute(.foregroundColor, value: palette.upcoming, range: full)
        let trail = min(end, ts.length)
        if trail > 0 {
            ts.addAttribute(.foregroundColor, value: palette.spoken, range: NSRange(location: 0, length: trail))
        }
        if let word, NSMaxRange(word) <= ts.length {
            ts.addAttribute(.backgroundColor, value: palette.wordFill, range: word)
            ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.thick.rawValue, range: word)
            ts.addAttribute(.underlineColor, value: palette.accent, range: word)
        }
        ts.endEditing()
    }

    private func handleWord(_ word: NSRange) {
        guard reading else { return }
        spokenIndex = word.location
        wordCount += 1
        paint(upTo: NSMaxRange(word), word: word)
        textView.scrollRangeToVisible(word)
        ReadAlong.shared.spoke(range: word)
    }

    // MARK: Sentences

    /// Start offsets of the sentences in `ns`, always beginning with 0.
    nonisolated static func sentenceStarts(in ns: NSString) -> [Int] {
        var starts: [Int] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: [.bySentences, .substringNotRequired]) { _, r, _, _ in
            starts.append(r.location)
        }
        if starts.first != 0 { starts.insert(0, at: 0) }
        return starts
    }

    /// Where "previous sentence" goes from `index`: the start of the current sentence,
    /// or the one before it when already at (the first word of) the current one.
    nonisolated static func previousSentence(from index: Int, starts: [Int]) -> Int {
        let cur = starts.last { $0 <= index } ?? 0
        if index - cur < 8, let prev = starts.last(where: { $0 < cur }) { return prev }
        return cur
    }

    nonisolated static func nextSentence(from index: Int, starts: [Int]) -> Int? {
        starts.first { $0 > index }
    }

    // MARK: Controls

    @objc private func togglePause() {
        if case .failed = phase { useAppleVoice(); return }
        guard reading else { return }
        if isPaused {
            activeEngine?.resume()
            ReadAlong.shared.resume()
        } else {
            activeEngine?.pause()
            ReadAlong.shared.pause()
        }
        isPaused.toggle()
        applyPauseStyle()
    }

    @objc private func restartReading() { speak(from: 0) }
    @objc private func previousSentence() { speak(from: Self.previousSentence(from: spokenIndex, starts: sentenceStarts)) }
    @objc private func nextSentence() {
        if let next = Self.nextSentence(from: spokenIndex, starts: sentenceStarts) { speak(from: next) }
    }
    @objc private func stopReading() { stop() }

    @objc private func toggleUnderline() {
        ReadAlong.shared.isEnabled.toggle()
        styleUnderlineButtons()
        // The icon's teal/gray difference is easy to miss, and "off" looks like "broken".
        Toast.show(ReadAlong.shared.isEnabled ? "Underline on screen: on" : "Underline on screen: off - click again to turn it on",
                   success: ReadAlong.shared.isEnabled)
    }

    @objc private func toggleCompact() {
        SpeakSettings.compact.toggle()
        applyMode()
    }

    private func startFromClick(_ idx: Int) {
        var i = min(idx, ns.length)
        let ws = CharacterSet.whitespacesAndNewlines
        while i > 0, let u = UnicodeScalar(ns.character(at: i - 1)), !ws.contains(u) { i -= 1 }
        speak(from: i)
    }

    /// Re-speak from the current word, so a speed or voice change applies immediately.
    private func respeakIfReading() {
        if reading { speak(from: spokenIndex) }
    }

    @objc private func showSpeedMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.font = ReaderTheme.font(12, "Regular", system: .regular)
        for (i, s) in SpeakSettings.speeds.enumerated() {
            let item = NSMenuItem(title: SpeakSettings.label(forRate: s), action: #selector(pickSpeed(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = s == SpeakSettings.rate ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func pickSpeed(_ sender: NSMenuItem) {
        SpeakSettings.rate = SpeakSettings.speeds[sender.tag]
        styleSpeedChips()
        respeakIfReading()
    }

    // MARK: Sleep timer and audio file

    @objc private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.font = ReaderTheme.font(12, "Regular", system: .regular)
        let sleepItem = NSMenuItem(title: "Sleep timer", action: nil, keyEquivalent: "")
        if let left = SleepTimer.remaining(deadline: sleepDeadline, now: Date()) {
            sleepItem.title = "Sleep timer - \(SleepTimer.remainingLabel(left))"
        } else if sleep == .endOfRead {
            sleepItem.title = "Sleep timer - end of this read"
        }
        let sub = NSMenu()
        for (i, choice) in SleepTimer.allCases.enumerated() {
            let item = NSMenuItem(title: choice.label, action: #selector(pickSleep(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = choice == sleep ? .on : .off
            sub.addItem(item)
        }
        sleepItem.submenu = sub
        menu.addItem(sleepItem)
        menu.addItem(.separator())
        let isRemote = remoteSettings != nil
        let save = NSMenuItem(title: isRemote ? "Save as audio (Apple voice)\u{2026}" : "Save as audio\u{2026}",
                              action: #selector(saveAsAudio), keyEquivalent: "")
        save.target = self
        save.isEnabled = !text.isEmpty && !exporter.isExporting
        save.toolTip = isRemote ? "Files are made with the Apple voice, on this Mac. Your text is not sent to the server." : nil
        menu.addItem(save)
        extendMoreMenu(menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func pickSleep(_ sender: NSMenuItem) {
        setSleep(SleepTimer.allCases[sender.tag])
        if sleep != .off { Toast.show("Sleep timer: \(sleep.label.lowercased())", success: true) }
    }

    private func setSleep(_ choice: SleepTimer) {
        sleep = choice
        sleepClock?.invalidate()
        sleepClock = nil
        sleepDeadline = choice.deadline(from: Date())
        guard sleepDeadline != nil else { return }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, SleepTimer.isExpired(deadline: self.sleepDeadline, now: Date()) else { return }
                self.stop()
                Toast.show("Sleep timer: stopped reading", success: true)
            }
        }
        RunLoop.main.add(clock, forMode: .common)
        sleepClock = clock
    }

    @objc private func saveAsAudio() {
        guard !text.isEmpty, !exporter.isExporting else { return }
        let save = NSSavePanel()
        save.title = "Save as audio"
        save.allowedContentTypes = [.mpeg4Audio] + (UTType("com.apple.coreaudio-format").map { [$0] } ?? [])
        save.nameFieldStringValue = "Readr.m4a"
        save.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard save.runModal() == .OK, let url = save.url else { return }
        Toast.show("Saving audio\u{2026}", success: true)
        exporter.export(text, to: url) { error in
            if let error {
                Toast.show("Could not save audio: \(error.localizedDescription)", success: false, duration: 4)
            } else {
                Toast.show("Saved \(url.lastPathComponent)", success: true)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    /// Hook for more menu items (the Gist section adds its own).
    private func extendMoreMenu(_ menu: NSMenu) {}

    @objc private func showVoiceMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.font = ReaderTheme.font(12, "Regular", system: .regular)
        if let r = remoteSettings {
            let current = NSMenuItem(title: "\(r.voice) - \(r.provider.label)", action: nil, keyEquivalent: "")
            current.state = .on
            menu.addItem(current)
            menu.addItem(.separator())
            let apple = NSMenuItem(title: "Read with the Apple voice", action: #selector(useAppleVoice), keyEquivalent: "")
            apple.target = self
            menu.addItem(apple)
            let settings = NSMenuItem(title: "Voice settings\u{2026}", action: #selector(openSettings), keyEquivalent: "")
            settings.target = self
            menu.addItem(settings)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
            return
        }
        let auto = NSMenuItem(title: "Auto (best available)", action: #selector(pickVoice(_:)), keyEquivalent: "")
        auto.target = self
        auto.representedObject = Voices.autoID
        auto.state = SpeakSettings.voice == Voices.autoID ? .on : .off
        menu.addItem(auto)
        var lastTier: VoiceTier?
        for v in Voices.options() {
            if v.tier != lastTier {
                menu.addItem(.separator())
                menu.addItem(NSMenuItem.sectionHeader(title: v.tier.label))
                lastTier = v.tier
            }
            let item = NSMenuItem(title: v.name, action: #selector(pickVoice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = v.id
            item.state = SpeakSettings.voice == v.id ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func openSettings() {
        if let url = URL(string: "readr://settings") { NSWorkspace.shared.open(url) }
    }

    @objc private func pickVoice(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        SpeakSettings.voice = id
        styleVoiceChip()
        respeakIfReading()
    }

    // MARK: Modes and frames

    /// Puts the current mode's view in the panel and its remembered frame on screen.
    /// Switching modes keeps the top-left corner where it was.
    private func applyMode() {
        guard let panel else { return }
        let compact = SpeakSettings.compact
        let wanted: NSView = compact ? compactView : fullView
        let switching = panel.contentView !== wanted
        let anchor = panel.isVisible ? NSPoint(x: panel.frame.minX, y: panel.frame.maxY) : nil

        panel.contentView = wanted
        if compact {
            panel.minSize = Self.compactSize
            panel.maxSize = Self.compactSize
        } else {
            panel.minSize = Self.fullMinSize
            panel.maxSize = NSSize(width: 10_000, height: 10_000)
        }

        var frame: NSRect
        if switching, let anchor {
            let size = compact ? Self.compactSize : (SpeakSettings.panelFrame?.size ?? defaultFullFrame().size)
            frame = NSRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height)
        } else {
            frame = (compact ? SpeakSettings.compactFrame : SpeakSettings.panelFrame) ?? defaultFrame(compact: compact)
            if compact { frame.size = Self.compactSize }
        }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
            frame = defaultFrame(compact: compact)
        }
        panel.setFrame(frame, display: true)
        rememberFrame()
        styleCompactButtons()
    }

    private func rememberFrame() {
        guard let panel else { return }
        if SpeakSettings.compact { SpeakSettings.compactFrame = panel.frame } else { SpeakSettings.panelFrame = panel.frame }
    }

    func windowDidMove(_ notification: Notification) { rememberFrame() }
    func windowDidResize(_ notification: Notification) { rememberFrame() }

    private func mouseScreen() -> NSRect {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    }

    private func defaultFullFrame() -> NSRect {
        let vis = mouseScreen()
        let w = min(900, vis.width * 0.7), h: CGFloat = 224
        return NSRect(x: vis.midX - w / 2, y: vis.maxY - h - 24, width: w, height: h)
    }

    private func defaultFrame(compact: Bool) -> NSRect {
        guard compact else { return defaultFullFrame() }
        let vis = mouseScreen(), s = Self.compactSize
        return NSRect(x: vis.midX - s.width / 2, y: vis.maxY - s.height - 24, width: s.width, height: s.height)
    }

    // MARK: Styling

    private func symbol(_ name: String, _ pt: CGFloat, _ weight: NSFont.Weight) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: name)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pt, weight: weight))
    }

    private func captionString(title: String, source: String?) -> NSAttributedString {
        let s = NSMutableAttributedString(string: title, attributes: [
            .font: ReaderTheme.font(16, "SemiBold", system: .semibold), .foregroundColor: palette.spoken,
        ])
        if let source, !source.isEmpty {
            s.append(NSAttributedString(string: "   \(source)", attributes: [
                .font: ReaderTheme.font(13, "Regular", system: .regular), .foregroundColor: palette.upcoming,
            ]))
        }
        return s
    }

    private func styleControls() {
        applyPauseStyle()
        styleSpeedChips()
        styleVoiceChip()
        styleUnderlineButtons()
        styleCompactButtons()
    }

    private func applyPauseStyle() {
        for b in pauseButtons {
            let big = b.tag == 1
            let pt: CGFloat = big ? 24 : 18
            b.layer?.removeAnimation(forKey: "wait")
            b.contentTintColor = palette.accent
            switch phase {
            case .failed(let message):
                b.image = symbol(big ? "play.fill" : "exclamationmark.triangle.fill", pt, .medium)
                b.contentTintColor = big ? palette.accent : ReaderTheme.alert
                b.toolTip = "\(message). Read with the Apple voice (Space)"
            case .generating(let buffering) where !big:
                // Compact mode has no header: the pause button itself says the voice is loading.
                b.image = symbol("ellipsis", pt, .semibold)
                b.toolTip = buffering ? "Buffering\u{2026}" : "Generating voice\u{2026}"
                b.wantsLayer = true
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 1.0
                pulse.toValue = 0.3
                pulse.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.8 : 0.6
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                b.layer?.add(pulse, forKey: "wait")
            default:
                b.image = symbol(isPaused ? "play.fill" : "pause.fill", pt, .medium)
                b.toolTip = isPaused ? "Resume (Space)" : "Pause (Space)"
            }
        }
    }

    /// Shows what the engine is doing: the loading state while audio is being made, or
    /// the one-line error and the Apple-voice fallback.
    private func applyPhase(_ p: SpeechPhase) {
        let was = phase
        phase = p
        guard statusRow != nil else { return }
        generating.isHidden = true
        errorLabel.isHidden = true
        fallbackButton.isHidden = true
        generating.stop()
        switch p {
        case let .generating(buffering):
            generating.isHidden = false
            generating.start(buffering ? "Buffering\u{2026}" : "Generating voice\u{2026}")
        case let .failed(message):
            errorLabel.stringValue = message
            errorLabel.toolTip = message
            errorLabel.isHidden = false
            fallbackButton.isHidden = false
            if SpeakSettings.compact, was != p {
                Toast.show("\(message) - click the warning to use the Apple voice", success: false, duration: 4)
            }
        default: break
        }
        let showing = !(generating.isHidden && errorLabel.isHidden)
        statusRow.isHidden = !showing
        statusWidthZero.isActive = !showing
        applyPauseStyle()
    }

    /// After a failed remote read: carry on from the current word with the Apple voice.
    @objc private func useAppleVoice() {
        forceApple = true
        styleVoiceChip()
        DebugLog.write("speak", "falling back to the Apple voice from \(spokenIndex)")
        speak(from: spokenIndex)
    }

    private func styleSpeedChips() {
        for chip in speedChips {
            chip.attributedTitle = NSAttributedString(string: SpeakSettings.label(forRate: SpeakSettings.rate) + " ", attributes: [
                .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: palette.control,
            ])
        }
    }

    /// The remote voice in use, or nil when this read is on the Apple voice.
    private var remoteSettings: ProviderSettings? {
        let p = SpeakSettings.provider()
        guard p.isRemote, !forceApple else { return nil }
        return ProviderSettings(provider: p, baseURL: "", apiKey: "", model: SpeakSettings.model(for: p),
                                voice: SpeakSettings.remoteVoice(for: p), speed: 1)
    }

    private func styleVoiceChip() {
        if let r = remoteSettings {
            voiceChip?.attributedTitle = NSAttributedString(string: " \(r.voice) ", attributes: [
                .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: palette.control,
            ])
            voiceChip?.toolTip = "Voice: \(r.voice) on \(r.provider.label) (\(r.model))"
            return
        }
        let name = Voices.resolve(SpeakSettings.voice)?.name ?? "System voice"
        voiceChip?.attributedTitle = NSAttributedString(string: " " + name + " ", attributes: [
            .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: palette.control,
        ])
        voiceChip?.toolTip = "Voice: \(Voices.displayName(SpeakSettings.voice))"
    }

    private func styleUnderlineButtons() {
        let on = ReadAlong.shared.isEnabled
        for b in underlineButtons {
            b.contentTintColor = on ? palette.accent : ReaderTheme.gray50
            b.toolTip = on ? "Underline on screen: on" : "Underline on screen: off"
        }
    }

    private var compactButton: NSButton?
    private func styleCompactButtons() {
        compactButton?.toolTip = "Compact (controls only)"
    }

    // MARK: Theme and typography

    /// Test hooks: the text size on screen, and the live-update path without waiting on notifications.
    var textFontSize: CGFloat? { (textView?.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize }
    func refreshStyleForTesting() { refreshStyleIfChanged() }

    private func refreshStyleIfChanged() {
        let now = SpeakSettings.readerStyle
        guard now != style else { return }
        style = now
        applyStyle()
    }

    /// Sets the palette, typography and line width on the open panel and repaints the
    /// karaoke state, so a settings change shows at once.
    private func applyStyle() {
        let systemIsDark = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        palette = style.theme.palette(systemIsDark: systemIsDark)
        panel?.appearance = NSAppearance(named: style.theme.isDark(systemIsDark: systemIsDark) ? .darkAqua : .aqua)
        for v in surfaces {
            v.layer?.backgroundColor = palette.paper.cgColor
            v.layer?.borderColor = palette.rule.cgColor
        }
        for v in bars { v.layer?.backgroundColor = palette.bar.cgColor }
        for v in rules { v.layer?.backgroundColor = palette.rule.cgColor }
        for b in ghosts { b.contentTintColor = palette.control }
        guard let textView else { return }
        textView.maxLineWidth = style.width.maxLineWidth
        textView.textStorage?.setAttributedString(
            style.attributed(text: text, runs: runs, foreground: palette.upcoming))
        paint(upTo: paintedEnd, word: paintedWord)
        if let word = paintedWord, reading { textView.scrollRangeToVisible(word) }
        styleControls()
        caption?.attributedStringValue = captionString(title: captionTitle, source: captionSource)
        if gistCard != nil { renderGist() }
    }

    private var captionTitle = ""
    private var captionSource: String?

    // MARK: Building

    private func ghost(_ sym: String, _ pt: CGFloat, _ action: Selector, _ tip: String) -> NSButton {
        let b = NSButton(title: "", target: self, action: action)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.image = symbol(sym, pt, .medium)
        b.imagePosition = .imageOnly
        b.imageScaling = .scaleNone
        b.contentTintColor = palette.control
        b.toolTip = tip
        ghosts.append(b)
        b.widthAnchor.constraint(equalToConstant: pt + 13).isActive = true
        b.heightAnchor.constraint(equalToConstant: pt + 13).isActive = true
        return b
    }

    /// `big` marks the full panel's 24pt button (tag 1) versus the compact 18pt one.
    private func makePauseButton(big: Bool) -> NSButton {
        let b = NSButton(title: "", target: self, action: #selector(togglePause))
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.contentTintColor = palette.accent
        b.imagePosition = .imageOnly
        b.imageScaling = .scaleNone
        b.keyEquivalent = " "
        b.tag = big ? 1 : 0
        let side: CGFloat = big ? 42 : 30
        b.widthAnchor.constraint(equalToConstant: side).isActive = true
        b.heightAnchor.constraint(equalToConstant: side).isActive = true
        pauseButtons.append(b)
        return b
    }

    private func makeSpeedChip() -> NSButton {
        let b = NSButton(title: "", target: self, action: #selector(showSpeedMenu(_:)))
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.image = symbol("chevron.down", 9, .semibold)
        b.imagePosition = .imageRight
        b.imageScaling = .scaleNone
        b.contentTintColor = palette.control
        b.toolTip = "Reading speed"
        ghosts.append(b)
        speedChips.append(b)
        return b
    }

    private func makeUnderlineButton() -> NSButton {
        let b = ghost("underline", 15, #selector(toggleUnderline), "Underline on screen")
        underlineButtons.append(b)
        return b
    }

    private func buildWindow() {
        let panel = KeyablePanel(contentRect: defaultFullFrame(), styleMask: [.borderless, .nonactivatingPanel, .resizable],
                                 backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        self.panel = panel
        fullView = buildFullView()
        compactView = buildCompactView()
        applyStyle()
    }

    private func surface(radius: CGFloat) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = palette.paper.cgColor
        surfaces.append(v)
        v.layer?.cornerRadius = radius
        v.layer?.masksToBounds = true
        v.layer?.borderWidth = 1
        v.layer?.borderColor = palette.rule.cgColor
        return v
    }

    private func buildFullView() -> NSView {
        let root = surface(radius: 4)

        // Header: Readr mark and caption.
        let header = tintedBar()
        root.addSubview(header)

        let icon = readrMark(side: Self.headerMark)
        header.addSubview(icon)

        caption = NSTextField(labelWithString: "")
        caption.translatesAutoresizingMaskIntoConstraints = false
        caption.lineBreakMode = .byTruncatingTail
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.addSubview(caption)

        let headRule = rule()
        header.addSubview(headRule)

        // Status, right of the caption: the loading state, or a failed read and its way out.
        generating = GeneratingIndicator()
        errorLabel = NSTextField(labelWithString: "")
        errorLabel.font = ReaderTheme.font(12, "Medium", system: .medium)
        errorLabel.textColor = ReaderTheme.alert
        errorLabel.lineBreakMode = .byTruncatingTail
        errorLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        fallbackButton = NSButton(title: "", target: self, action: #selector(useAppleVoice))
        fallbackButton.isBordered = false
        fallbackButton.attributedTitle = NSAttributedString(string: "Use Apple voice", attributes: [
            .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: palette.accent,
        ])
        fallbackButton.toolTip = "Read the rest with the Apple voice"
        statusRow = NSStackView(views: [generating, errorLabel, fallbackButton])
        statusRow.translatesAutoresizingMaskIntoConstraints = false
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 10
        statusRow.isHidden = true
        generating.isHidden = true
        errorLabel.isHidden = true
        fallbackButton.isHidden = true
        header.addSubview(statusRow)
        statusWidthZero = statusRow.widthAnchor.constraint(equalToConstant: 0)
        statusWidthZero.isActive = true

        // Footer: voice (left) · transport (center) · underline + compact (right).
        let bar = tintedBar()
        root.addSubview(bar)
        let barRule = rule()
        bar.addSubview(barRule)

        let restart = ghost("arrow.counterclockwise", 17, #selector(restartReading), "Restart")
        let back = ghost("backward.fill", 15, #selector(previousSentence), "Previous sentence")
        let pause = makePauseButton(big: true)
        let forward = ghost("forward.fill", 15, #selector(nextSentence), "Next sentence")
        let stop = ghost("stop.fill", 17, #selector(stopReading), "Stop (Esc)")
        stop.keyEquivalent = "\u{1b}"
        let speed = makeSpeedChip()

        let cluster = NSStackView(views: [restart, back, pause, forward, stop, speed])
        cluster.translatesAutoresizingMaskIntoConstraints = false
        cluster.orientation = .horizontal
        cluster.alignment = .centerY
        cluster.spacing = 12
        bar.addSubview(cluster)

        voiceChip = NSButton(title: "", target: self, action: #selector(showVoiceMenu(_:)))
        voiceChip.translatesAutoresizingMaskIntoConstraints = false
        voiceChip.isBordered = false
        voiceChip.image = symbol("person.wave.2", 12, .medium)
        voiceChip.imagePosition = .imageLeft
        voiceChip.imageScaling = .scaleNone
        voiceChip.contentTintColor = palette.control
        ghosts.append(voiceChip)
        voiceChip.lineBreakMode = .byTruncatingTail
        voiceChip.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.addSubview(voiceChip)

        let underline = makeUnderlineButton()
        let compact = ghost("rectangle.compress.vertical", 15, #selector(toggleCompact), "Compact (controls only)")
        compactButton = compact
        gistButton = ghost("sparkles", 15, #selector(toggleGist), "Gist: a short summary, made on this Mac")
        gistButton.isHidden = !Gist.isAvailable
        let more = ghost("ellipsis.circle", 15, #selector(showMoreMenu(_:)), "Sleep timer, save as audio")
        let right = NSStackView(views: [gistButton, more, underline, compact])
        right.translatesAutoresizingMaskIntoConstraints = false
        right.orientation = .horizontal
        right.spacing = 4
        bar.addSubview(right)

        // Text.
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let tv = ClickableTextView()
        tv.isEditable = false
        tv.isSelectable = false
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 0, height: 6)
        tv.textContainer?.lineFragmentPadding = 0   // text starts on the gutter, under the mark
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.onClickIndex = { [weak self] idx in self?.startFromClick(idx) }
        textView = tv
        scroll.documentView = tv
        root.addSubview(scroll)

        buildGistCard(in: root, below: header, above: bar)

        let grip = ResizeGrip()
        grip.minSize = Self.fullMinSize
        grip.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(grip)   // last, so it sits above the footer and catches the drag

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 46),

            // The icon art has a transparent margin; this puts its tile on the gutter.
            icon.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: Self.gutter - Self.markInset(Self.headerMark)),
            icon.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            caption.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8 - Self.markInset(Self.headerMark)),
            caption.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: statusRow.leadingAnchor, constant: -14),
            statusRow.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -Self.gutter),
            statusRow.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            statusRow.leadingAnchor.constraint(greaterThanOrEqualTo: icon.trailingAnchor, constant: 120),

            headRule.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headRule.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headRule.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headRule.heightAnchor.constraint(equalToConstant: 1),

            bar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 64),

            barRule.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            barRule.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            barRule.topAnchor.constraint(equalTo: bar.topAnchor),
            barRule.heightAnchor.constraint(equalToConstant: 1),

            cluster.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            cluster.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            voiceChip.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Self.gutter - 1.5),   // the chip pads its glyph by 1.5pt
            voiceChip.centerYAnchor.constraint(equalTo: pause.centerYAnchor),
            voiceChip.trailingAnchor.constraint(lessThanOrEqualTo: cluster.leadingAnchor, constant: -12),

            right.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -24),
            right.centerYAnchor.constraint(equalTo: pause.centerYAnchor),
            right.leadingAnchor.constraint(greaterThanOrEqualTo: cluster.trailingAnchor, constant: 12),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.gutter),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.gutter),

            grip.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -5),
            grip.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -5),
            grip.widthAnchor.constraint(equalToConstant: 14),
            grip.heightAnchor.constraint(equalToConstant: 14),
        ])
        return root
    }

    /// The control bar on its own: mark · previous · pause · next · stop | speed · underline · expand.
    private func buildCompactView() -> NSView {
        let root = surface(radius: 10)

        let icon = readrMark(side: Self.compactMark)
        icon.toolTip = "Readr - drag to move"

        let back = ghost("backward.fill", 13, #selector(previousSentence), "Previous sentence")
        let pause = makePauseButton(big: false)
        let forward = ghost("forward.fill", 13, #selector(nextSentence), "Next sentence")
        let stop = ghost("stop.fill", 14, #selector(stopReading), "Stop (Esc)")
        stop.keyEquivalent = "\u{1b}"

        let divider = rule()
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
        divider.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let speed = makeSpeedChip()
        let underline = makeUnderlineButton()
        let expand = ghost("rectangle.expand.vertical", 14, #selector(toggleCompact), "Show text")

        let row = NSStackView(views: [icon, back, pause, forward, stop, divider, speed, underline, expand])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.setCustomSpacing(12, after: icon)
        row.setCustomSpacing(12, after: stop)
        row.setCustomSpacing(12, after: divider)
        root.addSubview(row)

        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        return root
    }

    // MARK: Gist

    private func buildGistCard(in root: NSView, below header: NSView, above bar: NSView) {
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.wantsLayer = true
        card.isHidden = true
        root.addSubview(card)
        gistCard = card

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 0, height: 6)
        tv.textContainer?.lineFragmentPadding = 0
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        gistText = tv
        card.addSubview(scroll)

        let quiz = NSButton(title: "", target: self, action: #selector(gistQuizAction))
        quiz.translatesAutoresizingMaskIntoConstraints = false
        quiz.isBordered = false
        gistQuizButton = quiz
        let close = NSButton(title: "", target: self, action: #selector(toggleGist))
        close.translatesAutoresizingMaskIntoConstraints = false
        close.isBordered = false
        close.identifier = NSUserInterfaceItemIdentifier("gistClose")
        let row = NSStackView(views: [quiz, close])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.orientation = .horizontal
        row.spacing = 18
        card.addSubview(row)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: header.bottomAnchor),
            card.bottomAnchor.constraint(equalTo: bar.topAnchor),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: card.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.gutter),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Self.gutter),
            scroll.bottomAnchor.constraint(equalTo: row.topAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.gutter),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            row.heightAnchor.constraint(equalToConstant: 24),
        ])
        renderGist()
    }

    /// Shows the gist card (making the summary the first time), or hides it.
    @objc private func toggleGist() {
        guard Gist.isAvailable else { return }
        if gistCard.isHidden { showGist() } else { hideGist() }
    }

    private func showGist() {
        closeWork?.cancel()         // a read that just ended must not close the panel under the card
        gistCard.isHidden = false
        if gistFor != text {
            gistFor = text
            gistBullets = []
            gistQuestions = []
            gistAnswersShown = false
            gistStatus = "Summarizing on this Mac\u{2026}"
            let source = text
            gistTask?.cancel()
            gistTask = Task { @MainActor [weak self] in
                do {
                    let bullets = try await Gist.summarize(source)
                    guard let self, self.gistFor == source, !Task.isCancelled else { return }
                    self.gistBullets = bullets
                    self.gistStatus = GistPrompt.clip(source).wasCut ? "Summary of the first part of the text." : nil
                } catch {
                    guard let self, self.gistFor == source, !Task.isCancelled else { return }
                    self.gistFor = ""       // let the next click try again
                    self.gistStatus = error.localizedDescription
                }
                self?.renderGist()
            }
        }
        renderGist()
    }

    private func hideGist() {
        gistTask?.cancel()
        gistTask = nil
        if gistFor != "", gistBullets.isEmpty { gistFor = "" }     // an unfinished summary is dropped
        gistCard?.isHidden = true
    }

    @objc private func gistQuizAction() {
        if !gistQuestions.isEmpty {
            gistAnswersShown.toggle()
            renderGist()
            return
        }
        guard !gistBullets.isEmpty else { return }
        gistStatus = "Writing questions on this Mac\u{2026}"
        renderGist()
        let source = text
        gistTask = Task { @MainActor [weak self] in
            do {
                let questions = try await Gist.quiz(source)
                guard let self, self.gistFor == source, !Task.isCancelled else { return }
                self.gistQuestions = questions
                self.gistAnswersShown = false
                self.gistStatus = nil
            } catch {
                guard let self, self.gistFor == source, !Task.isCancelled else { return }
                self.gistStatus = error.localizedDescription
            }
            self?.renderGist()
        }
    }

    /// Draws the card's text and button labels from the current gist state and palette.
    private func renderGist() {
        guard let gistText else { return }
        let heading = ReaderTheme.font(15, "SemiBold", system: .semibold)
        let body = ReaderTheme.font(16, "Medium", system: .medium)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 3
        para.paragraphSpacing = 6
        let out = NSMutableAttributedString()
        func add(_ string: String, font: NSFont, color: NSColor) {
            out.append(NSAttributedString(string: string + "\n", attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: para]))
        }
        add("Gist", font: heading, color: palette.accent)
        for b in gistBullets { add("\u{2022}  " + b, font: body, color: palette.spoken) }
        if !gistQuestions.isEmpty {
            add("Quiz", font: heading, color: palette.accent)
            for (i, q) in gistQuestions.enumerated() {
                add("\(i + 1). " + q.question, font: body, color: palette.spoken)
                if gistAnswersShown, !q.answer.isEmpty { add("    " + q.answer, font: body, color: palette.upcoming) }
            }
        }
        if let gistStatus { add(gistStatus, font: ReaderTheme.font(13, "Regular", system: .regular), color: palette.upcoming) }
        gistText.textStorage?.setAttributedString(out)

        func label(_ t: String) -> NSAttributedString {
            NSAttributedString(string: t, attributes: [
                .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: palette.accent])
        }
        gistQuizButton.attributedTitle = label(gistQuestions.isEmpty ? "Quiz me" : gistAnswersShown ? "Hide answers" : "Show answers")
        gistQuizButton.isEnabled = !gistBullets.isEmpty
        gistQuizButton.isHidden = gistBullets.isEmpty
        if let close = gistCard.subviews.compactMap({ $0 as? NSStackView }).first?.arrangedSubviews
            .compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == "gistClose" }) {
            close.attributedTitle = label("Close")
        }
        gistCard.layer?.backgroundColor = palette.paper.cgColor
    }

    /// Left edge shared by the header mark, the text and the voice chip.
    private static let gutter: CGFloat = 16
    private static let headerMark: CGFloat = 26
    private static let compactMark: CGFloat = 22

    /// The app icon's tile fills 84% of its canvas (see scripts/create_icon.swift);
    /// this is the transparent margin on each side at `side` points.
    private static func markInset(_ side: CGFloat) -> CGFloat { (side * 0.08).rounded() }

    /// The Readr mark: the app icon itself, so the panel, Dock and Finder agree.
    private func readrMark(side: CGFloat) -> NSImageView {
        let v = NSImageView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.image = NSApp.applicationIconImage
        v.imageScaling = .scaleProportionallyUpOrDown
        v.setAccessibilityLabel("Readr")
        v.widthAnchor.constraint(equalToConstant: side).isActive = true
        v.heightAnchor.constraint(equalToConstant: side).isActive = true
        return v
    }

    private func tintedBar() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = palette.bar.cgColor
        bars.append(v)
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func rule() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = palette.rule.cgColor
        rules.append(v)
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }
}
