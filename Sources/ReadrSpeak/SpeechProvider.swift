import Foundation
import Security

/// Where speech comes from.
enum SpeechProvider: String, CaseIterable, Identifiable {
    case apple, openai, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .apple: return "Apple"
        case .openai: return "OpenAI"
        case .custom: return "Custom server"
        }
    }

    var isRemote: Bool { self != .apple }

    var defaultBaseURL: String {
        switch self {
        case .apple: return ""
        case .openai: return "https://api.openai.com/v1"
        case .custom: return "http://100.86.228.89:8765"
        }
    }

    var defaultModel: String {
        switch self {
        case .apple: return ""
        case .openai: return "gpt-4o-mini-tts"
        case .custom: return "tts-1"
        }
    }

    var defaultVoice: String { self == .apple ? "" : "alloy" }
}

/// A frozen copy of the provider settings, taken when a read starts so a settings
/// change mid-read cannot split one read across two voices.
struct ProviderSettings: Equatable {
    var provider: SpeechProvider
    var baseURL: String
    var apiKey: String
    var model: String
    var voice: String
    /// Multiplier of normal speed (see `SpeakSettings.speeds`).
    var speed: Double

    static func current(defaults: UserDefaults = .standard, keychain: SecretStore = Keychain.shared) -> ProviderSettings {
        let provider = SpeakSettings.provider(defaults)
        return ProviderSettings(
            provider: provider,
            baseURL: SpeakSettings.baseURL(for: provider, defaults),
            apiKey: provider.isRemote ? (keychain.read(account: provider.rawValue) ?? "") : "",
            model: SpeakSettings.model(for: provider, defaults),
            voice: SpeakSettings.remoteVoice(for: provider, defaults),
            speed: SpeakSettings.rate)
    }
}

extension SpeakSettings {
    static let providerKey = "speak.provider"
    static func baseURLKey(_ p: SpeechProvider) -> String { "speak.\(p.rawValue).baseURL" }
    static func modelKey(_ p: SpeechProvider) -> String { "speak.\(p.rawValue).model" }
    static func remoteVoiceKey(_ p: SpeechProvider) -> String { "speak.\(p.rawValue).voice" }
    /// Per-base-URL memory of whether the server answers `speech_with_timestamps`.
    static let timestampSupportKey = "speak.timestampSupport"

    static func provider(_ d: UserDefaults = .standard) -> SpeechProvider {
        d.string(forKey: providerKey).flatMap(SpeechProvider.init) ?? .apple
    }

    private static func text(_ key: String, _ fallback: String, _ d: UserDefaults) -> String {
        let s = d.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return s.isEmpty ? fallback : s
    }

    static func baseURL(for p: SpeechProvider, _ d: UserDefaults = .standard) -> String {
        text(baseURLKey(p), p.defaultBaseURL, d)
    }
    static func model(for p: SpeechProvider, _ d: UserDefaults = .standard) -> String {
        text(modelKey(p), p.defaultModel, d)
    }
    static func remoteVoice(for p: SpeechProvider, _ d: UserDefaults = .standard) -> String {
        text(remoteVoiceKey(p), p.defaultVoice, d)
    }
}

// MARK: - Keychain

/// Where API keys live. Never UserDefaults, never logged.
protocol SecretStore {
    func read(account: String) -> String?
    func write(_ secret: String, account: String)
}

final class Keychain: SecretStore, @unchecked Sendable {
    static let shared = Keychain()
    private let service = "com.seanmuse.readr.speak"

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read(account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty secret deletes the item.
    func write(_ secret: String, account: String) {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(query(account) as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var q = query(account)
        q[kSecValueData as String] = Data(trimmed.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(q as CFDictionary, nil)
    }
}
