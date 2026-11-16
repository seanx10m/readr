import AVFoundation
import Foundation

/// How natural a voice sounds. Higher is better.
enum VoiceTier: Int, Comparable, CaseIterable {
    case standard = 0, personal = 1, enhanced = 2, premium = 3

    static func < (a: VoiceTier, b: VoiceTier) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        case .personal: return "Personal Voice"
        case .standard: return "Standard"
        }
    }
}

/// A voice offered in the pickers.
struct VoiceOption: Identifiable, Hashable {
    let id: String          // AVSpeechSynthesisVoice.identifier
    let name: String
    let language: String
    let tier: VoiceTier
}

/// Voice discovery and choice.
///
/// Siri voices are not exposed to apps by AVSpeechSynthesizer, so the best voices
/// Readr can use are the downloadable Premium and Enhanced ones (Ava, Zoe, Evan...),
/// then the user's Personal Voices, then the built-in compact voices. Novelty voices
/// (Bells, Zarvox...) and the old Eloquence set (Eddy, Flo...) are never offered.
enum Voices {
    static let autoID = "auto"

    static func tier(of v: AVSpeechSynthesisVoice) -> VoiceTier {
        if v.voiceTraits.contains(.isPersonalVoice) { return .personal }
        switch v.quality {
        case .premium: return .premium
        case .enhanced: return .enhanced
        default: return .standard
        }
    }

    static func isOffered(_ v: AVSpeechSynthesisVoice) -> Bool {
        !v.voiceTraits.contains(.isNoveltyVoice) && !v.identifier.contains(".eloquence.")
    }

    /// The user's preferred language and region, e.g. ("en", "en-US").
    static var preferred: (language: String, locale: String) {
        let tag = Locale.preferredLanguages.first ?? "en-US"
        let language = String(tag.prefix { $0 != "-" })
        return (language, tag)
    }

    /// Voices for the preferred language, best first: tier, then exact region, then name.
    static func options(from voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> [VoiceOption] {
        let pref = preferred
        return voices
            .filter { isOffered($0) && $0.language.hasPrefix(pref.language) }
            .map { VoiceOption(id: $0.identifier, name: $0.name, language: $0.language, tier: tier(of: $0)) }
            .sorted { a, b in
                if a.tier != b.tier { return a.tier > b.tier }
                let ar = a.language == pref.locale, br = b.language == pref.locale
                if ar != br { return ar }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    /// The voice "auto" picks: the best non-personal voice. A Personal Voice is a
    /// specific person's voice, so it is only ever used when chosen by name.
    static func best(in options: [VoiceOption]) -> VoiceOption? {
        options.first { $0.tier != .personal } ?? options.first
    }

    /// The voice for a stored setting: a voice identifier, or "auto" for the best available.
    /// Falls back to the best available when the stored voice is gone.
    static func resolve(_ setting: String) -> AVSpeechSynthesisVoice? {
        if setting != autoID, let v = AVSpeechSynthesisVoice(identifier: setting) { return v }
        guard let best = best(in: options()) else { return nil }
        return AVSpeechSynthesisVoice(identifier: best.id)
    }

    /// Display name for a stored setting, e.g. "Ava (Premium)" or "Auto - Ava (Premium)".
    static func displayName(_ setting: String) -> String {
        guard let v = resolve(setting) else { return "System voice" }
        let name = v.name.contains("(") ? v.name : "\(v.name) (\(tier(of: v).label))"
        return setting == autoID ? "Auto - \(name)" : name
    }
}
