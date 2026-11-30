import AppKit
import AVFoundation

/// The Speak feature's settings. All keys start with "speak." (see `ReadrFeature`).
enum SpeakSettings {
    static let voiceKey = "speak.voice"
    static let rateKey = "speak.rate"
    static let panelFrameKey = "speak.panelFrame"
    static let compactFrameKey = "speak.compactFrame"
    static let compactKey = "speak.compact"
    static let swishKey = "speak.swish"

    /// A short whoosh before each read starts. On by default.
    static var swish: Bool {
        get { UserDefaults.standard.object(forKey: swishKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: swishKey) }
    }

    /// The panel shows only its control bar (the text is followed on screen instead).
    /// On by default: the full karaoke text is one click away (the expand button).
    static var compact: Bool {
        get { UserDefaults.standard.object(forKey: compactKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: compactKey) }
    }

    static var compactFrame: NSRect? {
        get { UserDefaults.standard.string(forKey: compactFrameKey).map(NSRectFromString) }
        set { UserDefaults.standard.set(newValue.map(NSStringFromRect), forKey: compactFrameKey) }
    }

    /// Reading speeds offered, as multipliers of the system's normal rate.
    static let speeds: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    /// The Apple synthesizer's rate for a speed multiplier. Its scale tops out at
    /// `AVSpeechUtteranceMaximumSpeechRate`, so up to 1.5x it is a plain multiple of the
    /// default rate, and 1.5x to 3x are spread over the rest, ending at the maximum.
    static func appleRate(forSpeed speed: Double) -> Float {
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        let top = Double(AVSpeechUtteranceMaximumSpeechRate)
        let knee = 1.5, maxSpeed = speeds.last!
        let r = speed <= knee
            ? base * speed
            : base * knee + (top - base * knee) * (min(speed, maxSpeed) - knee) / (maxSpeed - knee)
        return Float(min(max(r, Double(AVSpeechUtteranceMinimumSpeechRate)), top))
    }

    /// A voice identifier, or `Voices.autoID` for the best available voice.
    static var voice: String {
        get { UserDefaults.standard.string(forKey: voiceKey) ?? Voices.autoID }
        set { UserDefaults.standard.set(newValue, forKey: voiceKey) }
    }

    static var rate: Double {
        get {
            let r = UserDefaults.standard.double(forKey: rateKey)
            return r == 0 ? 1.0 : min(max(r, speeds.first!), speeds.last!)
        }
        set { UserDefaults.standard.set(newValue, forKey: rateKey) }
    }

    static var panelFrame: NSRect? {
        get { UserDefaults.standard.string(forKey: panelFrameKey).map(NSRectFromString) }
        set { UserDefaults.standard.set(newValue.map(NSStringFromRect), forKey: panelFrameKey) }
    }

    /// "1×", "1.25×".
    static func label(forRate r: Double) -> String {
        (r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(r)) + "\u{00D7}"
    }
}
