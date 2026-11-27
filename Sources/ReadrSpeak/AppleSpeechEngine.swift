import AVFoundation
import Foundation
import ReadrKit

/// Speech through the system's AVSpeechSynthesizer: the original Readr voice.
@MainActor
final class AppleSpeechEngine: NSObject, SpeechEngine, AVSpeechSynthesizerDelegate {
    var onWord: ((NSRange) -> Void)?
    var onFinished: (() -> Void)?
    var onPhase: ((SpeechPhase) -> Void)?

    private let synth = AVSpeechSynthesizer()
    /// The utterance being spoken. Callbacks from any other (cancelled) utterance are ignored.
    private var current: AVSpeechUtterance?
    private var baseOffset = 0      // where `current` starts within the full text
    private var wordCount = 0

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: NSString, from start: Int) {
        baseOffset = max(0, min(start, text.length))
        current = nil                       // the cancel below must not count as finishing
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        guard baseOffset < text.length else { onFinished?(); return }

        let u = AVSpeechUtterance(string: text.substring(from: baseOffset))
        u.voice = Voices.resolve(SpeakSettings.voice)
        u.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(SpeakSettings.rate),
                         AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        current = u
        wordCount = 0
        DebugLog.write("speak", "speak from \(baseOffset) of \(text.length), rate \(u.rate)")
        onPhase?(.speaking)
        synth.speak(u)
    }

    func pause() {
        guard current != nil else { return }
        synth.pauseSpeaking(at: .word)
        onPhase?(.paused)
    }

    func resume() {
        guard current != nil else { return }
        synth.continueSpeaking()
        onPhase?(.speaking)
    }

    func stop() {
        current = nil
        synth.stopSpeaking(at: .immediate)
    }

    /// Words spoken since the last `speak`, for the panel's log line.
    var spokenWordCount: Int { wordCount }

    private func willSpeak(_ r: NSRange, of id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        wordCount += 1
        if wordCount <= 3 || wordCount % 10 == 0 {
            DebugLog.write("speak", "word \(wordCount) at \(r.location + baseOffset)")
        }
        onWord?(NSRange(location: r.location + baseOffset, length: r.length))
    }

    private func didFinish(_ id: ObjectIdentifier) {
        let isCurrent = current.map { ObjectIdentifier($0) == id } ?? false
        DebugLog.write("speak", "didFinish (current: \(isCurrent))")
        guard isCurrent else { return }
        current = nil
        onFinished?()
    }

    // AVSpeechSynthesizer calls its delegate on the main thread in practice, but does not
    // promise it, so hop when needed. Utterances are matched by identity, never captured.
    nonisolated private func onMain(_ body: @escaping @MainActor (AppleSpeechEngine) -> Void) {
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
        onMain { $0.didFinish(id) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        onMain { engine in
            let isCurrent = engine.current.map { ObjectIdentifier($0) == id } ?? false
            DebugLog.write("speak", "didCancel (current: \(isCurrent))")
        }
    }
}
