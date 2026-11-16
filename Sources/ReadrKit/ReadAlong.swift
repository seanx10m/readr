import CoreGraphics
import Foundation

/// The shared "what is being spoken right now" feed.
///
/// Speak publishes: `begin` when a read starts, `spoke(range:)` on every word boundary the
/// synthesizer reports, then `pause`/`resume`/`end`. Pacer listens and draws its
/// underline under the spoken word on the real screen text. Neither feature imports the
/// other. All geometry is global CoreGraphics points, origin top-left, y down (like AX
/// and CGWindow).
@MainActor
public final class ReadAlong {
    public static let shared = ReadAlong()

    public struct Word: Sendable, Equatable {
        public let text: String
        /// Range of the word in the spoken `text` passed to `begin`.
        public let range: NSRange
        /// Where the word is on screen, when the publisher knows it (e.g. from OCR of a
        /// region). Nil means "find it".
        public let screenRect: CGRect?

        public init(text: String, range: NSRange, screenRect: CGRect? = nil) {
            self.text = text; self.range = range; self.screenRect = screenRect
        }
    }

    public enum Source: Sendable, Equatable {
        /// The words were read from this region of the screen.
        case screenRegion(CGRect)
        /// The words came from the selection in the frontmost app. `bounds` is the AX
        /// bounds of the selected range when the app reports it: a hint for where to look.
        case selection(bounds: CGRect?)
        /// Anything else (clipboard, URL scheme, narration): nothing on screen to follow.
        case other
    }

    public enum Event: Sendable, Equatable {
        case began(text: String, words: [Word], source: Source)
        case spoke(NSRange)
        case paused
        case resumed
        case ended
    }

    /// Whether the on-screen read-along underline is on. Bind UI to this, not to the key.
    public var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }
    /// Owned by Pacer (`pacer.*`); exposed here so publishers never hardcode it.
    public static let enabledKey = "pacer.readAlong"

    public private(set) var text = ""
    public private(set) var words: [Word] = []
    public private(set) var source: Source = .other
    public private(set) var currentRange: NSRange?
    public private(set) var isActive = false
    public private(set) var isPaused = false

    private var observers: [UUID: (Event) -> Void] = [:]

    public init() {}

    /// Starts a read. `words` may be empty when there is no geometry; listeners then
    /// tokenize `text` themselves. Calling `begin` again implicitly ends the previous read.
    public func begin(text: String, words: [Word], source: Source) {
        if isActive { end() }
        self.text = text; self.words = words; self.source = source
        currentRange = nil; isActive = true; isPaused = false
        send(.began(text: text, words: words, source: source))
    }

    /// The synthesizer is about to speak `range` of `text`.
    public func spoke(range: NSRange) {
        guard isActive else { return }
        currentRange = range
        send(.spoke(range))
    }

    public func pause() { guard isActive, !isPaused else { return }; isPaused = true; send(.paused) }
    public func resume() { guard isActive, isPaused else { return }; isPaused = false; send(.resumed) }

    public func end() {
        guard isActive else { return }
        isActive = false; isPaused = false; currentRange = nil
        send(.ended)
    }

    /// Keep the returned token alive for as long as you want events; drop it to stop.
    public func observe(_ handler: @escaping (Event) -> Void) -> AnyObject {
        let id = UUID()
        observers[id] = handler
        return Token { [weak self] in self?.observers[id] = nil }
    }

    private func send(_ e: Event) { observers.values.forEach { $0(e) } }

    private final class Token {
        let cancel: @MainActor () -> Void
        init(_ cancel: @escaping @MainActor () -> Void) { self.cancel = cancel }
        deinit { let c = cancel; Task { @MainActor in c() } }
    }
}
