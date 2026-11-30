import AppKit
import QuartzCore
import ReadrKit

/// Turns the global input stream into the on-screen guide.
///
/// Hold the key (after a short arming delay, so Option+letter typing never flashes it):
/// read the text around the pointer, freeze and hide the pointer, then feed raw mouse
/// deltas to `PacerEngine` and draw its underline on a click-through overlay. Let go:
/// the underline fades, and the pointer reappears where the underline was.
/// Double-tap the key to latch the guide on. Pressing the key again, or Esc, always
/// takes the guide down (see `PacerGesture`).
@MainActor
final class PacerController {
    private enum Phase { case idle, arming, active }

    private var settings = PacerSettings.snapshot()
    private var phase = Phase.idle
    private var gesture = PacerGesture()
    private var engine: PacerEngine?
    private var pendingLines: Task<[PacerLine], Never>?
    private var armTimer: Timer?
    private var rescanTask: Task<Void, Never>?
    private var scrollDebounce: Timer?
    private var startPoint: CGPoint = .zero
    private var cursorFrozen = false
    /// Times this activation had to hide the pointer again; logged once, then at the end.
    private var reasserts = 0
    /// Times the pointer had drifted off its anchor and was put back; the largest drift seen.
    private var repins = 0
    private var maxDrift: CGFloat = 0
    /// The jump of the last recenter, not yet seen in an event's deltas.
    private var pendingWarp: CGVector?

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var retryTimer: Timer?
    /// Step keys (Left and Right arrow) are swallowed by a second, active tap that exists only
    /// while the guide is up, so no key is ever taken from the user otherwise.
    private var stepTap: CFMachPort?
    private var stepSource: CFRunLoopSource?
    private var swallowedKeys: Set<Int64> = []

    private let renderer = UnderlineRenderer()
    private var drawnLine = -1
    private var drawnStop = -1

    static let armDelay: TimeInterval = 0.12
    /// Chunk jump, Slide: how long the mark takes to move to the next stop. Short enough to
    /// land well inside a ~200 ms saccade-to-fixation cycle, long enough to read as motion.
    static let chunkSlide: TimeInterval = 0.12
    /// Chunk jump, Hop: a touch longer than Slide so the arc reads.
    static let chunkHop: TimeInterval = 0.16

    // MARK: - Lifecycle

    func start() {
        guard tap == nil else { return }
        if !installTap() {
            // No Accessibility permission yet: keep trying quietly until it is granted.
            retryTimer?.invalidate()
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.installTap() else { return }
                    self.retryTimer?.invalidate(); self.retryTimer = nil
                }
            }
        }
    }

    func stop() {
        deactivate()
        gesture = PacerGesture()
        retryTimer?.invalidate(); retryTimer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil; tapSource = nil
    }

    private func installTap() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let types: [CGEventType] = [.flagsChanged, .mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                    .otherMouseDragged, .scrollWheel, .keyDown, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
                                               guard let info else { return Unmanaged.passUnretained(event) }
                                               let c = Unmanaged<PacerController>.fromOpaque(info).takeUnretainedValue()
                                               MainActor.assumeIsolated { c.handle(type, event) }
                                               return Unmanaged.passUnretained(event)
                                           }, userInfo: me) else { return false }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    // MARK: - Step keys

    static let leftArrow: Int64 = 123, rightArrow: Int64 = 124

    /// True for a bare arrow key, or an arrow with only the hold key's own modifiers (the
    /// hold key is down while the guide is up, so Option+Left must still count).
    static func isStepKey(code: Int64, flags: CGEventFlags, holdKey: HoldKey) -> Bool {
        guard code == leftArrow || code == rightArrow else { return false }
        let mods = flags.intersection([.maskAlternate, .maskControl, .maskCommand, .maskShift])
        return mods.isEmpty || mods == holdKey.flags
    }

    private func installStepTap() {
        guard stepTap == nil else { return }
        let mask = CGEventMask(1 << CGEventMask(CGEventType.keyDown.rawValue)) | CGEventMask(1 << CGEventMask(CGEventType.keyUp.rawValue))
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
                                               guard let info else { return Unmanaged.passUnretained(event) }
                                               let c = Unmanaged<PacerController>.fromOpaque(info).takeUnretainedValue()
                                               let swallow = MainActor.assumeIsolated { c.handleStepKey(type, event) }
                                               return swallow ? nil : Unmanaged.passUnretained(event)
                                           }, userInfo: me) else { return }
        stepTap = port
        stepSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), stepSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func removeStepTap() {
        if let stepTap { CGEvent.tapEnable(tap: stepTap, enable: false); CFMachPortInvalidate(stepTap) }
        if let stepSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), stepSource, .commonModes) }
        stepTap = nil; stepSource = nil
        swallowedKeys = []
    }

    /// True to swallow the event. Only while the guide is up.
    private func handleStepKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let stepTap { CGEvent.tapEnable(tap: stepTap, enable: true) }
            return false
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            guard phase == .active, engine != nil,
                  Self.isStepKey(code: code, flags: event.flags, holdKey: settings.holdKey) else { return false }
            swallowedKeys.insert(code)
            stepGuide(forward: code == Self.rightArrow)
            return true
        case .keyUp:
            // Finish a press we swallowed, even if the guide went down in between.
            return swallowedKeys.remove(event.getIntegerValueField(.keyboardEventKeycode)) != nil
        default:
            return false
        }
    }

    private func stepGuide(forward: Bool) {
        guard phase == .active, engine != nil else { return }
        let before = engine!.lock
        guard engine!.step(forward: forward) else { return }
        draw(stepped: true)
        if engine!.lock != before, engine!.isAtTextEdge { rescan() }
    }

    // MARK: - Input

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            flagsChanged(event.flags)
        case .keyDown:
            let esc = event.getIntegerValueField(.keyboardEventKeycode) == 53
            // Esc always takes the guide down; typing while it arms means Option+letter.
            if (esc && phase != .idle) || phase == .arming { perform(gesture.cancel(), "key") }
        case .leftMouseDown, .rightMouseDown:
            if phase == .arming { perform(gesture.cancel(), "click") } // Option-click belongs to the app
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard phase == .active, engine != nil else { return }
            // Something else (the front app, a display change) can show the pointer again.
            if cursorFrozen, BackgroundCursor.reassert() {
                reasserts += 1
                if reasserts == 1 { DebugLog.write("pacer", "pointer reappeared, hid it again") }
            }
            var dx = event.getDoubleValueField(.mouseEventDeltaX)
            var dy = event.getDoubleValueField(.mouseEventDeltaY)
            // The first move after a recenter reports the warp's jump on top of the hand's
            // motion (measured: within a few points of it), so take the jump back out.
            if let w = pendingWarp {
                dx -= w.dx; dy -= w.dy
                pendingWarp = nil
            }
            let before = engine!.lock
            engine!.move(dx: dx, dy: dy, time: CACurrentMediaTime())
            draw()
            if engine!.lock != before, engine!.isAtTextEdge { rescan() }
            if cursorFrozen { recenterIfFar(event.location) }
        case .scrollWheel:
            guard phase == .active else { return }
            // The text slides under a guide that stays put; re-read once scrolling settles.
            scrollDebounce?.invalidate()
            scrollDebounce = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.rescan() }
            }
        default:
            break
        }
    }

    private func flagsChanged(_ flags: CGEventFlags) {
        let action = gesture.key(held: settings.holdKey.matches(flags), engaged: phase != .idle,
                                 now: CACurrentMediaTime())
        perform(action, "hold key")
    }

    private func perform(_ action: PacerGesture.Action, _ cause: String) {
        switch action {
        case .none:
            break
        case .arm:
            settings = PacerSettings.snapshot()
            if settings.enabled { beginArming() }
        case .latch:
            DebugLog.write("pacer", "latched")
            if phase != .active { beginArming(immediate: true) }
        case .dismiss:
            if phase != .idle {
                DebugLog.write("pacer", "dismissed by \(cause)"
                               + (reasserts > 0 ? ", pointer re-hidden \(reasserts)x" : "")
                               + (repins > 0 ? ", pointer recentered \(repins)x, max drift \(Int(maxDrift)) pt" : ""))
            }
            deactivate()
        }
    }

    // MARK: - Activation

    private func beginArming(immediate: Bool = false) {
        guard ensurePermissions() else { return }
        phase = .arming
        startPoint = CGEvent(source: nil)?.location ?? .zero
        let p = startPoint
        // Start reading the screen right away, so the text is ready when the delay ends.
        pendingLines = Task { await TextLocator.lines(around: p) }
        armTimer?.invalidate()
        armTimer = Timer.scheduledTimer(withTimeInterval: immediate ? 0 : Self.armDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.activate() }
        }
    }

    private func cancelArming() {
        armTimer?.invalidate(); armTimer = nil
        pendingLines?.cancel(); pendingLines = nil
        if phase == .arming { phase = .idle }
    }

    private func activate() {
        guard phase == .arming, let task = pendingLines else { return }
        // Take the pointer now, not after the screen read: OCR can take a beat, and a
        // pointer still visible and moving under a held key is what reads as a bug.
        freezeCursor(true)
        reasserts = 0
        repins = 0
        maxDrift = 0
        pendingWarp = nil
        let armedAt = CACurrentMediaTime()
        Task { @MainActor in
            let lines = await task.value
            guard self.phase == .arming else { return }
            guard let e = PacerEngine(lines: lines, at: self.startPoint, tuning: self.settings.tuning,
                                      time: CACurrentMediaTime()) else {
                self.phase = .idle
                self.freezeCursor(false)
                _ = self.gesture.cancel()
                Toast.show("No text found under the pointer", success: false)
                return
            }
            self.engine = e
            self.phase = .active
            self.installStepTap()
            Self.announceActive(at: self.startPoint)
            let wait = Int((CACurrentMediaTime() - armedAt) * 1000)
            DebugLog.write("pacer", "active, \(lines.count) lines, read took \(wait) ms, pointer \(BackgroundCursor.isVisible ? "VISIBLE" : "hidden")")
            self.drawnLine = -1
            self.draw(appearing: true)
        }
    }

    /// Tells anyone listening (the first-run tutorial) that the guide came up here.
    private static func announceActive(at p: CGPoint) {
        NotificationCenter.default.post(name: ReadrNotification.pacerDidActivate, object: nil,
                                        userInfo: ["x": Double(p.x), "y": Double(p.y)])
    }

    private func deactivate() {
        cancelArming()
        rescanTask?.cancel(); rescanTask = nil
        scrollDebounce?.invalidate(); scrollDebounce = nil
        if phase == .active, let u = engine?.underline, let line = engine?.currentLine {
            // Leave the pointer where the reader's eye is.
            freezeCursor(false, warpTo: CGPoint(x: u.x + u.width / 2, y: line.mid))
        } else {
            freezeCursor(false)
        }
        phase = .idle
        engine = nil
        removeStepTap()
        renderer.hide()
    }

    private func rescan() {
        guard phase == .active, let line = engine?.currentLine, rescanTask == nil else { return }
        let anchor = CGPoint(x: (line.x0 + line.x1) / 2, y: line.mid)
        rescanTask = Task { @MainActor in
            let lines = await TextLocator.lines(around: anchor)
            self.rescanTask = nil
            guard self.phase == .active, !lines.isEmpty else { return }
            self.engine?.replaceLines(lines, keepingY: anchor.y)
            self.drawnLine = -1
            self.draw()
        }
    }

    private func ensurePermissions() -> Bool {
        if Permissions.isGranted(.screenRecording) { return true }
        Permissions.ensure(.screenRecording, reason: "see the text under the pacer")
        return false
    }

    // MARK: - Demo

    /// Runs the real pipeline (screen read, engine, overlay) with a scripted hand: a swipe
    /// across a line, a carriage return, half the next line. The pointer is never frozen or
    /// moved, so it is safe to trigger while someone is using the Mac.
    /// `readr://pacer/demo?x=&y=` (global points, y down).
    func demo(at p: CGPoint, pace: Double = 1, recordTo folder: URL? = nil) {
        guard phase == .idle else { return }
        settings = PacerSettings.snapshot()
        Task { @MainActor in
            let lines = await TextLocator.lines(around: p)
            DebugLog.write("pacer", "demo at \(Int(p.x)),\(Int(p.y)): \(lines.count) lines")
            guard self.phase == .idle,
                  let e = PacerEngine(lines: lines, at: p, tuning: self.settings.tuning, time: CACurrentMediaTime()) else {
                Toast.show("Pacer demo: no text found there", success: false)
                return
            }
            self.engine = e
            self.phase = .active
            Self.announceActive(at: p)
            self.drawnLine = -1
            self.draw(appearing: true)
            let recorder = folder.map { f in Task { await Self.record(around: p, to: f) } }
            defer { recorder?.cancel() }
            let script: [(dx: CGFloat, steps: Int)] = [(4, 80), (-14, 24), (4, 40)]
            for (dx, steps) in script {
                for k in 0..<steps {
                    try? await Task.sleep(for: .milliseconds(Int(8 * pace)))
                    guard self.phase == .active, self.engine != nil else { return }
                    self.engine!.move(dx: dx, dy: 0, time: CACurrentMediaTime())
                    self.draw()
                    if k == steps - 1, let u = self.engine?.underline {
                        DebugLog.write("pacer", "demo underline line \(u.lineIndex) x \(Int(u.x)) y \(Int(u.y)) w \(Int(u.width))")
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(1200))
            if self.phase == .active { self.deactivate() }
        }
    }

    /// Saves frames of the screen around `p` (overlay included) until cancelled.
    private static func record(around p: CGPoint, to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rect = CGRect(x: p.x - 120, y: p.y - 90, width: 1000, height: 240)
        var n = 0
        while !Task.isCancelled {
            let started = CACurrentMediaTime()
            if let shot = try? await ScreenGrab.capture(globalRect: rect, includingReadr: true),
               let dest = CGImageDestinationCreateWithURL(
                   folder.appendingPathComponent(String(format: "frame-%04d.png", n)) as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, shot.image, nil)
                CGImageDestinationFinalize(dest)
                n += 1
            }
            let left = 1.0 / 30 - (CACurrentMediaTime() - started)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        }
        DebugLog.write("pacer", "demo recorded \(n) frames to \(folder.path)")
    }

    // MARK: - Pointer

    private func freezeCursor(_ freeze: Bool, warpTo point: CGPoint? = nil) {
        guard freeze != cursorFrozen else { return }
        cursorFrozen = freeze
        if freeze {
            // A warp would otherwise mute the hand for a quarter second each time.
            CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
            CGAssociateMouseAndMouseCursorPosition(0)
            BackgroundCursor.hide()
        } else {
            if let point { CGWarpMouseCursorPosition(point) }
            CGAssociateMouseAndMouseCursorPosition(1)
            BackgroundCursor.show()
        }
    }

    /// Dissociating the mouse from the pointer only holds for the frontmost app, and Readr
    /// never is, so the real pointer keeps following the hand. Left alone it would pin to a
    /// screen edge and stop reporting motion, so once it strays far it goes back to the anchor.
    private func recenterIfFar(_ p: CGPoint) {
        let drift = hypot(p.x - startPoint.x, p.y - startPoint.y)
        maxDrift = max(maxDrift, drift)
        guard drift > Self.recenterRadius || Self.atScreenEdge(p) else { return }
        repins += 1
        CGWarpMouseCursorPosition(startPoint)
        pendingWarp = CGVector(dx: startPoint.x - p.x, dy: startPoint.y - p.y)
    }

    static let recenterRadius: CGFloat = 120

    /// A pointer on a screen edge stops moving, so the hand's motion would be lost.
    private static func atScreenEdge(_ p: CGPoint) -> Bool {
        var id = CGDirectDisplayID(0), n: UInt32 = 0
        guard CGGetDisplaysWithPoint(p, 1, &id, &n) == .success, n > 0 else { return true }
        let b = CGDisplayBounds(id)
        return p.x <= b.minX + 1 || p.x >= b.maxX - 2 || p.y <= b.minY + 1 || p.y >= b.maxY - 2
    }

    // MARK: - Drawing

    private func draw(appearing: Bool = false, stepped: Bool = false) {
        guard let engine else { return }
        let u = engine.underline
        let lineChanged = u.lineIndex != drawnLine
        let jumped = lineChanged || u.stop != drawnStop
        let c = engine.currentLine
        var glide: TimeInterval? = (appearing || !(lineChanged || stepped)) ? nil : 0.07
        var pop = false, hop = false
        if settings.tuning.style == .chunk, jumped, !appearing {
            switch settings.chunkMotion {
            case .slide: glide = Self.chunkSlide
            case .hop: glide = Self.chunkHop; hop = true
            case .appear: glide = nil; pop = true
            }
        }
        renderer.show(x: u.x, y: u.y, width: u.width, weight: settings.weight, colorHex: settings.colorHex,
                      glide: glide, pop: pop, hop: hop,
                      stops: settings.showStops ? engine.stopRects : [],
                      line: CGRect(x: c.x0, y: c.top, width: c.x1 - c.x0, height: c.height),
                      focus: settings.guide == .spotlight && settings.focusLines > 1
                          ? engine.focusRect(extra: settings.focusLines / 2) : nil,
                      guide: settings.guide, mark: settings.mark,
                      markSize: settings.markSize)
        drawnLine = u.lineIndex
        drawnStop = u.stop
    }
}

/// Hiding the pointer from a background app. `CGDisplayHideCursor` only works for the
/// frontmost app unless the connection opts in through the private "SetsCursorInBackground"
/// property, which is how background utilities do it. Looked up at runtime so a missing
/// symbol degrades to a visible (but frozen) pointer instead of a crash.
@MainActor
enum BackgroundCursor {
    private static var hidden = false
    /// Hide calls not yet balanced by a show: the system keeps a count.
    private static var hideCount = 0

    static func hide() {
        guard !hidden else { return }
        allowBackgroundCursorControl()
        CGDisplayHideCursor(CGMainDisplayID())
        hideCount += 1
        hidden = true
    }

    static func show() {
        guard hidden else { return }
        for _ in 0..<hideCount { CGDisplayShowCursor(CGMainDisplayID()) }
        hideCount = 0
        hidden = false
    }

    /// While hidden, hides again if the pointer is on screen anyway. True if it was.
    static func reassert() -> Bool {
        guard hidden, isVisible else { return false }
        CGDisplayHideCursor(CGMainDisplayID())
        hideCount += 1
        return true
    }

    /// `CGCursorIsVisible` is marked unavailable to Swift but still exported; looked up
    /// at runtime, and reported as hidden if it ever goes away.
    static var isVisible: Bool {
        guard let fn = isVisibleFn else { return false }
        return fn() != 0
    }

    private static let isVisibleFn: (@convention(c) () -> UInt32)? = {
        guard let h = dlopen(nil, RTLD_NOW), let s = dlsym(h, "CGCursorIsVisible") else { return nil }
        return unsafeBitCast(s, to: (@convention(c) () -> UInt32).self)
    }()

    private static var allowed = false
    private static func allowBackgroundCursorControl() {
        guard !allowed else { return }
        allowed = true
        typealias DefaultConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_NOW),
              let c = dlsym(h, "_CGSDefaultConnection"),
              let s = dlsym(h, "CGSSetConnectionProperty") else { return }
        let conn = unsafeBitCast(c, to: DefaultConnection.self)()
        _ = unsafeBitCast(s, to: SetProperty.self)(conn, conn, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

extension NSColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0xF5A524
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
