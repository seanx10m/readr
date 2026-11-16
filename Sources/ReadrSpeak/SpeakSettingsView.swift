import AVFoundation
import SwiftUI

/// The Speak tab of the Settings window.
struct SpeakSettingsView: View {
    let preview: () -> Void

    @AppStorage(SpeakSettings.voiceKey) private var voice = Voices.autoID
    @AppStorage(SpeakSettings.rateKey) private var rate = 1.0
    @State private var options = Voices.options()

    private var hasNaturalVoice: Bool { options.contains { $0.tier >= .enhanced } }

    var body: some View {
        Form {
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
                Text("Voice")
            } footer: {
                Text(hasNaturalVoice
                     ? "Apps can't use Siri voices. Premium voices are the closest match."
                     : "No Premium voices are installed. Click Download Better Voices, then System Voice, then Manage Voices, and get Ava or Zoe (Premium).")
                    .foregroundStyle(.secondary)
            }

            Section("Speed") {
                Picker("Speed", selection: $rate) {
                    ForEach(SpeakSettings.speeds, id: \.self) { Text(SpeakSettings.label(forRate: $0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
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
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            options = Voices.options()
        }
    }
}
