import Foundation

/// What a speech engine is doing, as the panel shows it.
enum SpeechPhase: Equatable {
    case idle
    /// Waiting on audio. `buffering` is true once speech has started and the next chunk is late.
    case generating(buffering: Bool)
    case speaking
    case paused
    /// The read stopped; the string is a one-line message for the panel.
    case failed(String)
}

/// One way of turning text into spoken audio with a word-by-word highlight.
/// The panel talks to this and nothing else, so a new voice provider is one new type.
/// Everything is called and reported on the main actor.
@MainActor
protocol SpeechEngine: AnyObject {
    /// The word now being spoken, as a range into the full text given to `speak`.
    var onWord: ((NSRange) -> Void)? { get set }
    /// The last word was spoken. Not called after `stop` or a restart.
    var onFinished: (() -> Void)? { get set }
    var onPhase: ((SpeechPhase) -> Void)? { get set }

    /// Reads `text` from UTF-16 offset `start`, replacing any read in progress.
    func speak(_ text: NSString, from start: Int)
    func pause()
    func resume()
    func stop()
}
