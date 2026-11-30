import AVFoundation
import SwiftUI

/// The Speak tab of the Settings window.
struct SpeakSettingsView: View {
    let preview: () -> Void

    @AppStorage(SpeakSettings.voiceKey) private var voice = Voices.autoID
    @AppStorage(SpeakSettings.rateKey) private var rate = 1.0
    @AppStorage(SpeakSettings.swishKey) private var swish = true
    @AppStorage(SpeakSettings.textSizeKey) private var textSize = ReaderStyle.default.textSize
    @AppStorage(SpeakSettings.lineSpacingKey) private var lineSpacing = ReaderStyle.default.lineSpacing
    @AppStorage(SpeakSettings.letterSpacingKey) private var letterSpacing = ReaderStyle.default.letterSpacing
    @AppStorage(SpeakSettings.wordSpacingKey) private var wordSpacing = ReaderStyle.default.wordSpacing
    @AppStorage(SpeakSettings.readableWidthKey) private var readableWidth = ReaderStyle.default.width.rawValue
    @AppStorage(SpeakSettings.themeKey) private var theme = ReaderStyle.default.theme.rawValue
    @State private var options = Voices.options()
    @StateObject private var provider = ProviderEditor()

    private var hasNaturalVoice: Bool { options.contains { $0.tier >= .enhanced } }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(currentSource).foregroundStyle(.secondary)
                } label: {
                    Label {
                        Text(currentVoice).font(.headline)
                    } icon: {
                        Image(systemName: provider.provider.isRemote ? "waveform.circle.fill" : "apple.logo")
                            .foregroundStyle(.tint)
                    }
                }
            } header: {
                Text("Readr reads with")
            }

            providerSection

            Section {
                Picker("Voice", selection: $voice) {
                    Text("Auto (best available)").tag(Voices.autoID)
                    ForEach(VoiceTier.allCases.reversed(), id: \.self) { tier in
                        let voices = options.filter { $0.tier == tier }
                        if !voices.isEmpty {
                            Section(tier.label) {
                                ForEach(voices) { Text($0.name).tag($0.id) }
                            }
                        }
                    }
                }
                HStack {
                    Button("Preview", action: preview)
                    Spacer()
                    Button("Download Better Voices\u{2026}") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent")!)
                    }
                }
            } header: {
                Text(provider.provider.isRemote ? "Backup Apple voice" : "Apple voice")
            } footer: {
                Text((provider.provider.isRemote
                      ? "Used only if the server fails and you click Use Apple voice in the reader. "
                      : "")
                     + (hasNaturalVoice
                        ? "Apps can't use Siri voices. Premium voices are the closest match."
                        : "No Premium voices are installed. Click Download Better Voices, then System Voice, then Manage Voices, and get Ava or Zoe (Premium)."))
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Play a swish before reading", isOn: $swish)
            } footer: {
                Text("A short whoosh so you notice Readr is about to speak.").foregroundStyle(.secondary)
            }

            Section {
                Picker("Speed", selection: $rate) {
                    ForEach(SpeakSettings.speeds, id: \.self) { Text(SpeakSettings.label(forRate: $0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("Speed")
            } footer: {
                HStack {
                    Text("1\u{00D7} is the default.").foregroundStyle(.secondary)
                    Spacer()
                    if rate != 1.0 { Button("Restore Default") { rate = 1.0 } }
                }
            }

            Section {
                Picker("Theme", selection: $theme) {
                    ForEach(ReaderThemeChoice.allCases) { Text($0.label).tag($0.rawValue) }
                }
                slider("Text size", value: $textSize, range: ReaderStyle.sizeRange, step: 1) { "\(Int($0)) pt" }
                slider("Line spacing", value: $lineSpacing, range: ReaderStyle.lineSpacingRange, step: 1) { "\(Int($0)) pt" }
                slider("Letter spacing", value: $letterSpacing, range: ReaderStyle.letterSpacingRange, step: 0.01) { String(format: "%.2f em", $0) }
                slider("Word spacing", value: $wordSpacing, range: ReaderStyle.wordSpacingRange, step: 0.05) { String(format: "%.2f em", $0) }
                Picker("Line width", selection: $readableWidth) {
                    ForEach(ReaderWidth.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Reading panel text")
            } footer: {
                HStack {
                    Text("Applies to the panel's full-text view, live. A narrower line width means shorter lines.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if ReaderStyle.current(textSize: textSize, lineSpacing: lineSpacing, letterSpacing: letterSpacing,
                                           wordSpacing: wordSpacing, width: readableWidth, theme: theme) != .default {
                        Button("Restore Defaults") {
                            SpeakSettings.resetReaderStyle()
                            textSize = ReaderStyle.default.textSize
                            lineSpacing = ReaderStyle.default.lineSpacing
                            letterSpacing = ReaderStyle.default.letterSpacing
                            wordSpacing = ReaderStyle.default.wordSpacing
                            readableWidth = ReaderStyle.default.width.rawValue
                            theme = ReaderStyle.default.theme.rawValue
                        }
                    }
                }
            }

            Section {
                LabeledContent("Read a screen region", value: "\u{2318}\u{21E7}6")
                LabeledContent("Read selected text", value: "\u{2318}\u{21E7}7")
                LabeledContent("Read the clipboard", value: "\u{2318}\u{21E7}8")
                LabeledContent("Pause / stop", value: "Space / Esc in the panel")
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("\u{2318}\u{21E7}6: drag a box and Readr reads the text inside it. \u{2318}\u{21E7}8 also reads the text in a copied image. While Readr is reading, \u{2318}\u{21E7}7 with nothing selected stops.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: [textSize, lineSpacing, letterSpacing, wordSpacing]) { _, _ in
            NotificationCenter.default.post(name: SpeakSettings.readerStyleChanged, object: nil)
        }
        .onChange(of: readableWidth) { _, _ in NotificationCenter.default.post(name: SpeakSettings.readerStyleChanged, object: nil) }
        .onChange(of: theme) { _, _ in NotificationCenter.default.post(name: SpeakSettings.readerStyleChanged, object: nil) }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            options = Voices.options()
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                        label: (Double) -> String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range, step: step).frame(width: 180)
                Text(label(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }
        }
    }

    /// The voice a read uses right now, in plain words.
    private var currentVoice: String {
        if provider.provider.isRemote {
            return provider.voice.isEmpty ? provider.provider.defaultVoice : provider.voice
        }
        if voice == Voices.autoID { return "Auto (best Apple voice)" }
        return options.first { $0.id == voice }?.name ?? "Auto (best Apple voice)"
    }

    private var currentSource: String {
        switch provider.provider {
        case .apple: "Apple voice, on this Mac"
        case .openai: "OpenAI"
        case .custom: URL(string: provider.baseURL)?.host.map { "Custom server, \($0)" } ?? "Custom server"
        }
    }

    // MARK: Provider

    @ViewBuilder private var providerSection: some View {
        Section {
            Picker("Provider", selection: $provider.provider) {
                ForEach(SpeechProvider.allCases) { Text($0.label).tag($0) }
            }
            if provider.provider.isRemote {
                TextField("Base URL", text: $provider.baseURL, prompt: Text(provider.provider.defaultBaseURL))
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                SecureField("API key", text: $provider.apiKey,
                            prompt: Text(provider.provider == .openai ? "Required" : "Optional"))
                TextField("Model", text: $provider.model, prompt: Text(provider.provider.defaultModel))
                    .autocorrectionDisabled()
                if provider.pickerVoices.isEmpty {
                    TextField("Voice", text: $provider.voice, prompt: Text(provider.provider.defaultVoice))
                        .autocorrectionDisabled()
                } else {
                    Picker("Voice", selection: $provider.voice) {
                        ForEach(provider.pickerVoices, id: \.self) { Text($0).tag($0) }
                    }
                }
                HStack(spacing: 10) {
                    Button("Test") { provider.test() }
                        .disabled(provider.testState == .running)
                    switch provider.testState {
                    case .idle: EmptyView()
                    case .running:
                        ProgressView().controlSize(.small)
                        Text("Generating\u{2026}").foregroundStyle(.secondary)
                    case let .done(text):
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(text).foregroundStyle(.secondary)
                    case let .failed(text):
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(text).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                }
            }
        } header: {
            Text("Voice provider")
        } footer: {
            Text(providerFooter).foregroundStyle(.secondary)
        }
        .task(id: "\(provider.provider.rawValue)|\(provider.baseURL)|\(provider.apiKey)") {
            await provider.refreshVoices()
        }
    }

    private var providerFooter: String {
        switch provider.provider {
        case .apple:
            return "Apple voices run on your Mac. Pick OpenAI or a custom server for a more natural voice."
        case .openai:
            return "Your text is sent to OpenAI to be spoken. The key is kept in your Keychain."
        case .custom:
            return "Any server with an OpenAI-compatible /v1/audio/speech endpoint. Your text is sent to it. The key, if any, is kept in your Keychain."
        }
    }
}
