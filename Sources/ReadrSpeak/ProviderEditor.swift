import AVFoundation
import Foundation
import SwiftUI

/// The state behind the provider section of the Speak settings tab: loads and saves one
/// provider's fields (UserDefaults for URL, model and voice; the Keychain for the key),
/// lists the server's voices, and runs the Test button.
@MainActor
final class ProviderEditor: ObservableObject {
    enum TestState: Equatable {
        case idle, running
        case done(String)
        case failed(String)
    }

    private let defaults: UserDefaults
    private let secrets: SecretStore
    private var loading = false

    @Published var provider: SpeechProvider {
        didSet { guard !loading else { return }; defaults.set(provider.rawValue, forKey: SpeakSettings.providerKey); load(); testState = .idle }
    }
    @Published var baseURL = "" { didSet { guard !loading else { return }; defaults.set(baseURL, forKey: SpeakSettings.baseURLKey(provider)) } }
    @Published var apiKey = "" { didSet { guard !loading else { return }; secrets.write(apiKey, account: provider.rawValue) } }
    @Published var model = "" { didSet { guard !loading else { return }; defaults.set(model, forKey: SpeakSettings.modelKey(provider)) } }
    @Published var voice = "" { didSet { guard !loading else { return }; defaults.set(voice, forKey: SpeakSettings.remoteVoiceKey(provider)) } }
    @Published var voices: [ServerVoice] = []
    @Published var testState = TestState.idle

    private var player: ClipPlayer?
    private var testTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, secrets: SecretStore = Keychain.shared) {
        self.defaults = defaults
        self.secrets = secrets
        provider = SpeakSettings.provider(defaults)
        load()
    }

    private func load() {
        loading = true
        defer { loading = false }
        baseURL = SpeakSettings.baseURL(for: provider, defaults)
        model = SpeakSettings.model(for: provider, defaults)
        voice = SpeakSettings.remoteVoice(for: provider, defaults)
        apiKey = provider.isRemote ? (secrets.read(account: provider.rawValue) ?? "") : ""
        voices = []
    }

    /// The fields as a request would use them.
    var settings: ProviderSettings {
        ProviderSettings(provider: provider, baseURL: baseURL.trimmingCharacters(in: .whitespaces),
                         apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                         model: model.isEmpty ? provider.defaultModel : model,
                         voice: voice.isEmpty ? provider.defaultVoice : voice,
                         speed: SpeakSettings.rate)
    }

    /// Voices the server lists as ready, plus the chosen one so the picker never loses it.
    var pickerVoices: [String] {
        var ids = voices.filter(\.ready).map(\.id)
        if !voice.isEmpty, !ids.contains(voice) { ids.insert(voice, at: 0) }
        return ids
    }

    func refreshVoices() async {
        guard provider.isRemote else { return }
        try? await Task.sleep(nanoseconds: 400_000_000)     // let typing settle
        guard !Task.isCancelled else { return }
        let found = await TTSClient().voices(settings: settings)
        if !Task.isCancelled { voices = found }
    }

    /// Speaks one sentence with the fields as they are now and reports the wait for audio.
    func test() {
        testTask?.cancel()
        player?.stop()
        testState = .running
        let s = settings
        testTask = Task { [weak self] in
            let started = Date()
            do {
                let clip = try await TTSClient().synthesize("This is how the voice sounds.", settings: s)
                if Task.isCancelled { return }
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                let p = try SystemClipPlayer(wav: clip.audio)
                self?.player = p
                p.play()
                self?.testState = .done("Audio arrived in \(ms) ms")
            } catch is CancellationError {
                return
            } catch {
                self?.testState = .failed((error as? TTSError)?.message ?? "Couldn't play the test sentence")
            }
        }
    }
}
