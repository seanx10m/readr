import AppKit
import AVFoundation
import ReadrKit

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
final class ReaderPanel: NSObject, AVSpeechSynthesizerDelegate, NSWindowDelegate {
    private static let fullMinSize = NSSize(width: 580, height: 184)
    private static let compactSize = NSSize(width: 372, height: 48)

    private let synth = AVSpeechSynthesizer()
    private var panel: KeyablePanel?
    private var fullView: NSView!
    private var compactView: NSView!
    private var textView: ClickableTextView!
    private var caption: NSTextField!
    private var voiceChip: NSButton!
    // Controls that exist in both modes, kept in sync.
    private var pauseButtons: [NSButton] = []
    private var speedChips: [NSButton] = []
    private var underlineButtons: [NSButton] = []

    private var text = ""
    private var ns: NSString = ""
    private var runs: [(range: NSRange, kind: InlineKind)] = []
    private var sentenceStarts: [Int] = [0]
    private var words: [ReadAlong.Word] = []
    private var readAlongSource: ReadAlong.Source = .other
    /// The utterance being spoken. Callbacks from any other (cancelled) utterance are ignored.
    private var current: AVSpeechUtterance?
    private var baseOffset = 0      // where `current` starts within `text`
    private var spokenIndex = 0     // start of the word being spoken, within `text`
    private var isPaused = false
    private var closeWork: DispatchWorkItem?

    /// True while the panel is on screen and has not finished reading.
    var isReading: Bool { panel?.isVisible == true && current != nil }

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: Public

    /// Shows the panel (reusing it if open) and reads `raw` from the top.
    /// `words` carry screen geometry for the read-along underline; when given, their
    /// ranges index `raw` as-is, so inline Markdown is not stripped.
    func present(_ raw: String, title: String, source: String?,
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
        caption.attributedStringValue = captionString(title: title, source: source)
        textView.textStorage?.setAttributedString(styled())
        textView.scroll(.zero)
        styleControls()
        applyMode()
        panel?.orderFrontRegardless()

        DebugLog.write("speak", "present: \(ns.length) chars, \(words.count) placed words, source \(readAlong), voice \(Voices.resolve(SpeakSettings.voice)?.name ?? "nil")")
        ReadAlong.shared.begin(text: text, words: words, source: readAlong)
        speak(from: 0)
    }

    func stop() {
        DebugLog.write("speak", "stop (was reading: \(current != nil))\n  " + Thread.callStackSymbols.prefix(10).joined(separator: "\n  "))
        closeWork?.cancel()
        current = nil
        synth.stopSpeaking(at: .immediate)
        ReadAlong.shared.end()
        panel?.orderOut(nil)
    }

    // MARK: Speech

    private func speak(from start: Int) {
        closeWork?.cancel()
        baseOffset = max(0, min(start, ns.length))
        spokenIndex = baseOffset
        if isPaused { isPaused = false; applyPauseStyle() }
        current = nil                       // the cancel below must not count as finishing
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        paint(upTo: baseOffset, word: nil)
        guard baseOffset < ns.length else { finished(); return }

        // A restart after the read ended (a clicked word, the back button) starts a new read-along.
        if !ReadAlong.shared.isActive || ReadAlong.shared.text != text {
            ReadAlong.shared.begin(text: text, words: words, source: readAlongSource)
        }
        ReadAlong.shared.resume()

        let u = AVSpeechUtterance(string: ns.substring(from: baseOffset))
        u.voice = Voices.resolve(SpeakSettings.voice)
        u.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(SpeakSettings.rate),
                         AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        current = u
        wordCount = 0
        DebugLog.write("speak", "speak from \(baseOffset) of \(ns.length), rate \(u.rate)")
        synth.speak(u)
    }

    private var wordCount = 0

    /// The last word was spoken (or there was nothing left): close shortly, unless the
    /// user restarts from a word first.
    private func finished() {
        DebugLog.write("speak", "finished after \(wordCount) words, at \(spokenIndex) of \(ns.length)")
        current = nil
        paint(upTo: ns.length, word: nil)
        ReadAlong.shared.end()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.stop() }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// Spoken trail in full ink up to `end`, the current word filled and underlined in teal.
    private func paint(upTo end: Int, word: NSRange?) {
        guard let ts = textView?.textStorage, ts.length > 0 else { return }
        let full = NSRange(location: 0, length: ts.length)
        ts.beginEditing()
        ts.removeAttribute(.backgroundColor, range: full)
        ts.removeAttribute(.underlineStyle, range: full)
        ts.removeAttribute(.underlineColor, range: full)
        ts.addAttribute(.foregroundColor, value: ReaderTheme.gray60, range: full)
        let trail = min(end, ts.length)
        if trail > 0 {
            ts.addAttribute(.foregroundColor, value: ReaderTheme.gray100, range: NSRange(location: 0, length: trail))
        }
        if let word, NSMaxRange(word) <= ts.length {
            ts.addAttribute(.backgroundColor, value: ReaderTheme.teal10, range: word)
            ts.addAttribute(.underlineStyle, value: NSUnderlineStyle.thick.rawValue, range: word)
            ts.addAttribute(.underlineColor, value: ReaderTheme.teal70, range: word)
        }
        ts.endEditing()
    }

    private func willSpeak(_ r: NSRange, of id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        let word = NSRange(location: r.location + baseOffset, length: r.length)
        spokenIndex = word.location
        wordCount += 1
        if wordCount <= 3 || wordCount % 10 == 0 {
            DebugLog.write("speak", "word \(wordCount) at \(word.location)")
        }
        paint(upTo: NSMaxRange(word), word: word)
        textView.scrollRangeToVisible(word)
        ReadAlong.shared.spoke(range: word)
    }

    private func didEnd(_ id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        finished()
    }

    // AVSpeechSynthesizer calls its delegate on the main thread in practice, but does not
    // promise it, so hop when needed. Utterances are matched by identity, never captured.
    nonisolated private func onMain(_ body: @escaping @MainActor (ReaderPanel) -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { body(self) }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body(self) } }
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange,
                                       utterance u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        onMain { $0.willSpeak(r, of: id) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        onMain { panel in
            let isCurrent = panel.current.map { ObjectIdentifier($0) == id } ?? false
            DebugLog.write("speak", "didFinish (current: \(isCurrent))")
            panel.didEnd(id)
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        onMain { panel in
            let isCurrent = panel.current.map { ObjectIdentifier($0) == id } ?? false
            DebugLog.write("speak", "didCancel (current: \(isCurrent))")
        }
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
        guard current != nil else { return }
        if isPaused {
            synth.continueSpeaking()
            ReadAlong.shared.resume()
        } else {
            synth.pauseSpeaking(at: .word)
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
        if current != nil { speak(from: spokenIndex) }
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

    @objc private func showVoiceMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.font = ReaderTheme.font(12, "Regular", system: .regular)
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
            .font: ReaderTheme.font(16, "SemiBold", system: .semibold), .foregroundColor: ReaderTheme.gray100,
        ])
        if let source, !source.isEmpty {
            s.append(NSAttributedString(string: "   \(source)", attributes: [
                .font: ReaderTheme.font(13, "Regular", system: .regular), .foregroundColor: ReaderTheme.gray60,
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
            b.image = symbol(isPaused ? "play.fill" : "pause.fill", big ? 24 : 18, .medium)
            b.toolTip = isPaused ? "Resume (Space)" : "Pause (Space)"
        }
    }

    private func styleSpeedChips() {
        for chip in speedChips {
            chip.attributedTitle = NSAttributedString(string: SpeakSettings.label(forRate: SpeakSettings.rate) + " ", attributes: [
                .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: ReaderTheme.gray80,
            ])
        }
    }

    private func styleVoiceChip() {
        let name = Voices.resolve(SpeakSettings.voice)?.name ?? "System voice"
        voiceChip?.attributedTitle = NSAttributedString(string: " " + name + " ", attributes: [
            .font: ReaderTheme.font(12, "SemiBold", system: .semibold), .foregroundColor: ReaderTheme.gray80,
        ])
        voiceChip?.toolTip = "Voice: \(Voices.displayName(SpeakSettings.voice))"
    }

    private func styleUnderlineButtons() {
        let on = ReadAlong.shared.isEnabled
        for b in underlineButtons {
            b.contentTintColor = on ? ReaderTheme.teal70 : ReaderTheme.gray50
            b.toolTip = on ? "Underline on screen: on" : "Underline on screen: off"
        }
    }

    private var compactButton: NSButton?
    private func styleCompactButtons() {
        compactButton?.toolTip = "Compact (controls only)"
    }

    private func styled() -> NSMutableAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 4
        para.paragraphSpacing = 7
        let attr = NSMutableAttributedString(string: text, attributes: [
            .font: ReaderTheme.font(18, "Medium", system: .medium),
            .foregroundColor: ReaderTheme.gray60,
            .paragraphStyle: para,
        ])
        // Only fonts here: the karaoke repaint owns the colors, and fonts survive it.
        let bold = ReaderTheme.font(18, "SemiBold", system: .semibold)
        let italic = NSFontManager.shared.convert(ReaderTheme.font(18, "Medium", system: .medium), toHaveTrait: .italicFontMask)
        let code = NSFont.monospacedSystemFont(ofSize: 16, weight: .medium)
        for (r, kind) in runs where NSMaxRange(r) <= attr.length {
            attr.addAttribute(.font, value: kind == .bold ? bold : kind == .italic ? italic : code, range: r)
        }
        return attr
    }

    // MARK: Building

    private func ghost(_ sym: String, _ pt: CGFloat, _ action: Selector, _ tip: String) -> NSButton {
        let b = NSButton(title: "", target: self, action: action)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.image = symbol(sym, pt, .medium)
        b.imagePosition = .imageOnly
        b.imageScaling = .scaleNone
        b.contentTintColor = ReaderTheme.gray80
        b.toolTip = tip
        b.widthAnchor.constraint(equalToConstant: pt + 13).isActive = true
        b.heightAnchor.constraint(equalToConstant: pt + 13).isActive = true
        return b
    }

    /// `big` marks the full panel's 24pt button (tag 1) versus the compact 18pt one.
    private func makePauseButton(big: Bool) -> NSButton {
        let b = NSButton(title: "", target: self, action: #selector(togglePause))
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.contentTintColor = ReaderTheme.teal70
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
        b.contentTintColor = ReaderTheme.gray80
        b.toolTip = "Reading speed"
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
        panel.appearance = NSAppearance(named: .aqua)   // hold the light ReaderTheme theme in dark mode
        panel.delegate = self
        self.panel = panel
        fullView = buildFullView()
        compactView = buildCompactView()
        styleControls()
    }

    private func surface(radius: CGFloat) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = ReaderTheme.paper.cgColor
        v.layer?.cornerRadius = radius
        v.layer?.masksToBounds = true
        v.layer?.borderWidth = 1
        v.layer?.borderColor = ReaderTheme.gray40.cgColor
        return v
    }

    private func buildFullView() -> NSView {
        let root = surface(radius: 4)

        // Header: reading symbol and caption.
        let header = tintedBar()
        root.addSubview(header)

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = symbol("waveform", 16, .medium)
        icon.imageScaling = .scaleProportionallyUpOrDown
        header.addSubview(icon)

        caption = NSTextField(labelWithString: "")
        caption.translatesAutoresizingMaskIntoConstraints = false
        caption.lineBreakMode = .byTruncatingTail
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.addSubview(caption)

        let headRule = rule()
        header.addSubview(headRule)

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
        voiceChip.contentTintColor = ReaderTheme.gray80
        voiceChip.lineBreakMode = .byTruncatingTail
        voiceChip.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.addSubview(voiceChip)

        let underline = makeUnderlineButton()
        let compact = ghost("rectangle.compress.vertical", 15, #selector(toggleCompact), "Compact (controls only)")
        compactButton = compact
        let right = NSStackView(views: [underline, compact])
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
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.onClickIndex = { [weak self] idx in self?.startFromClick(idx) }
        textView = tv
        scroll.documentView = tv
        root.addSubview(scroll)

        let grip = ResizeGrip()
        grip.minSize = Self.fullMinSize
        grip.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(grip)   // last, so it sits above the footer and catches the drag

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 46),

            icon.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),

            caption.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            caption.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -14),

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

            voiceChip.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            voiceChip.centerYAnchor.constraint(equalTo: pause.centerYAnchor),
            voiceChip.trailingAnchor.constraint(lessThanOrEqualTo: cluster.leadingAnchor, constant: -12),

            right.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -24),
            right.centerYAnchor.constraint(equalTo: pause.centerYAnchor),
            right.leadingAnchor.constraint(greaterThanOrEqualTo: cluster.trailingAnchor, constant: 12),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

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

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = symbol("waveform", 14, .medium)
        icon.imageScaling = .scaleProportionallyUpOrDown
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
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
            row.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        return root
    }

    private func tintedBar() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = ReaderTheme.gray10.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func rule() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = ReaderTheme.gray40.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }
}
