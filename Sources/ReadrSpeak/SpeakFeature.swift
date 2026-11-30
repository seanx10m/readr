import AppKit
import AVFoundation
import Carbon
import ReadrKit
import SwiftUI

/// Speak: read text aloud in the karaoke panel. One key per source:
///
/// - Cmd+Shift+6 reads a region you drag over the screen (OCR). Each word keeps its
///   place on screen, so the pacer's read-along underline can follow it.
/// - Cmd+Shift+7 reads the text selected in the frontmost app. With nothing selected
///   while Readr is reading, it stops.
/// - Cmd+Shift+8 reads the clipboard: text, or the text in a copied image.
/// - readr://speak/read?text=..., /screen, /selection, /clipboard, /stop for scripts.
@MainActor
public final class SpeakFeature: ReadrFeature {
    public let id = "speak"
    public let title = "Speak"
    public let symbol = "waveform"
    public let permissions: Set<Permission> = [.accessibility, .screenRecording]

    static let shortcuts: [(key: String, title: String)] = [
        ("6", "Read Screen Region"),
        ("7", "Read Selection"),
        ("8", "Read Clipboard"),
    ]

    private let panel = ReaderPanel()
    private var capturing = false   // a capture is in flight; extra presses are ignored

    public init() {}

    public func start() {
        register(kVK_ANSI_6, "6") { [weak self] in Task { await self?.readScreen() } }
        register(kVK_ANSI_7, "7") { [weak self] in Task { await self?.readSelection() } }
        register(kVK_ANSI_8, "8") { [weak self] in Task { await self?.readClipboard() } }
        // Personal Voices only appear in the voice list once the user allows it (asked once).
        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { _ in }
    }

    // MARK: Actions

    /// Cmd+Shift+6.
    public func readScreen() async {
        guard !capturing else { return }
        capturing = true
        defer { capturing = false }
        switch await ScreenRegion.capture() {
        case let .text(text, words, region):
            panel.present(text, title: "Screen text", source: nil, words: words, readAlong: .screenRegion(region))
        case .noText:
            Toast.show("No text found", success: false)
        case .notAllowed:
            Permissions.ensure(.screenRecording, reason: "read text on screen")
        case .cancelled:
            break
        }
    }

    private func readRegion(_ rect: CGRect) async {
        switch await ScreenRegion.read(rect) {
        case let .text(text, words, region):
            panel.present(text, title: "Screen text", source: nil, words: words, readAlong: .screenRegion(region))
        case .noText: Toast.show("No text found", success: false)
        case .notAllowed: Permissions.ensure(.screenRecording, reason: "read text on screen")
        case .cancelled: break
        }
    }

    /// Cmd+Shift+7.
    public func readSelection() async {
        guard !capturing else { return }
        capturing = true
        defer { capturing = false }
        guard Permissions.ensure(.accessibility, reason: "read selected text") else { return }

        let source = NSWorkspace.shared.frontmostApplication?.localizedName
        DebugLog.write("speak", "Cmd-Shift-7 in \(source ?? "?"), reading: \(panel.isReading)")
        if let selection = await SelectionCapture.read() {
            let text = TextFlow.reflow(selection.text)
            guard !text.isEmpty else { return }
            let words = axWords(for: text, selection: selection)
            panel.present(text, title: "Selected text", source: source, words: words ?? [],
                          readAlong: .selection(bounds: selection.bounds))
        } else if panel.isReading {
            panel.stop()
        } else {
            Toast.show("Nothing selected - select some text first", success: false)
        }
    }

    /// Exact word rects from Accessibility for the read-along underline, or nil to use OCR.
    /// Skipped when the app is known to report bad bounds, when Accessibility gave no
    /// element, when the panel would restyle the text (inline Markdown), or when too few
    /// words got a plausible rect.
    private func axWords(for text: String, selection: SelectionCapture.Selection) -> [ReadAlong.Word]? {
        let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard ReadAlong.shared.isEnabled, !AXWordGeometry.isKnownNonAX(bundleID: bundle),
              let start = selection.axStart, let provider = selection.provider,
              parseInline(text).text == text else {
            DebugLog.write("read-along", "geometry source: OCR (no AX word geometry for \(bundle ?? "?"))")
            return nil
        }
        let t0 = Date()
        let words = AXWordGeometry.words(spoken: text, selectedText: selection.text, selectionStart: start,
                                         selectionBounds: selection.bounds, provider: provider)
        DebugLog.write("read-along", words.map {
            String(format: "geometry source: AX, %d of %d words placed in %.3fs",
                   $0.filter { $0.screenRect != nil }.count, $0.count, Date().timeIntervalSince(t0))
        } ?? "geometry source: OCR (AX rects missing or implausible in \(bundle ?? "?"))")
        return words
    }

    /// Cmd+Shift+8: clipboard text, or OCR of a copied image (a screenshot, a photo).
    public func readClipboard() async {
        guard !capturing else { return }
        capturing = true
        defer { capturing = false }

        let pb = NSPasteboard.general
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            panel.present(TextFlow.reflow(s), title: "Clipboard", source: nil)
            return
        }
        if let image = NSImage(pasteboard: pb)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let text = await Task.detached(priority: .userInitiated) {
                TextFlow.prose(from: OCR.recognize(image))
            }.value
            if text.isEmpty { Toast.show("No text in the copied image", success: false) }
            else { panel.present(text, title: "Clipboard image", source: nil) }
            return
        }
        Toast.show("Nothing to read on the clipboard", success: false)
    }

    public func speak(_ text: String, title: String, source: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        panel.present(t, title: title, source: source)
    }

    public func stop() { panel.stop() }

    private func register(_ keyCode: Int, _ key: String, _ action: @escaping () -> Void) {
        if HotKeyCenter.shared.register(keyCode: keyCode, modifiers: cmdKey | shiftKey, action: action) == nil {
            Toast.show("\u{2318}\u{21E7}\(key) is already taken by another app", success: false, duration: 3)
        }
    }

    // MARK: ReadrFeature

    public func menuItems() -> [NSMenuItem] {
        let actions: [String: () -> Void] = [
            "6": { [weak self] in Task { await self?.readScreen() } },
            "7": { [weak self] in Task { await self?.readSelection() } },
            "8": { [weak self] in Task { await self?.readClipboard() } },
        ]
        var items: [NSMenuItem] = Self.shortcuts.map { s in
            ClosureMenuItem(s.title, key: s.key, modifiers: [.command, .shift], handler: actions[s.key]!)
        }
        if panel.isReading {
            items.append(ClosureMenuItem("Stop Speaking") { [weak self] in self?.stop() })
        }

        let voice = NSMenuItem(title: "Voice", action: nil, keyEquivalent: "")
        let voiceMenu = NSMenu()
        voiceMenu.autoenablesItems = false
        voiceMenu.addItem(ClosureMenuItem("Auto (best available)", state: SpeakSettings.voice == Voices.autoID ? .on : .off) {
            SpeakSettings.voice = Voices.autoID
        })
        var lastTier: VoiceTier?
        for v in Voices.options() {
            if v.tier != lastTier {
                voiceMenu.addItem(.separator())
                voiceMenu.addItem(.sectionHeader(title: v.tier.label))
                lastTier = v.tier
            }
            voiceMenu.addItem(ClosureMenuItem(v.name, state: SpeakSettings.voice == v.id ? .on : .off) {
                SpeakSettings.voice = v.id
            })
        }
        voice.submenu = voiceMenu
        items.append(voice)

        let speed = NSMenuItem(title: "Speed", action: nil, keyEquivalent: "")
        let speedMenu = NSMenu()
        speedMenu.autoenablesItems = false
        for s in SpeakSettings.speeds {
            speedMenu.addItem(ClosureMenuItem(SpeakSettings.label(forRate: s), state: s == SpeakSettings.rate ? .on : .off) {
                SpeakSettings.rate = s
            })
        }
        speed.submenu = speedMenu
        items.append(speed)
        return items
    }

    public func settingsView() -> AnyView {
        AnyView(SpeakSettingsView { [weak self] in self?.previewVoice() })
    }

    public func handle(_ url: URL) -> Bool {
        switch url.path {
        case "/read":
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "text" }?.value ?? ""
            speak(text, title: "Read aloud")
        case "/screen": Task { await readScreen() }
        case "/region":
            // readr://speak/region?x=&y=&w=&h= (global points, y down): a screen-region
            // read without the picker, for scripts and repeatable tests.
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func v(_ k: String) -> CGFloat? { q.first { $0.name == k }?.value.flatMap(Double.init).map { CGFloat($0) } }
            guard let x = v("x"), let y = v("y"), let w = v("w"), let h = v("h") else { return false }
            Task { await readRegion(CGRect(x: x, y: y, width: w, height: h)) }
        case "/selection": Task { await readSelection() }
        case "/clipboard": Task { await readClipboard() }
        case "/stop": stop()
        default: return false
        }
        return true
    }

    private func previewVoice() {
        let provider = SpeakSettings.provider()
        let name = provider.isRemote ? SpeakSettings.remoteVoice(for: provider)
                                     : Voices.resolve(SpeakSettings.voice)?.name ?? "the system voice"
        speak("Hi, I'm \(name). This is how I'll sound when I read to you. Click any word to jump to it.",
              title: "Voice preview", source: provider.isRemote ? provider.label : Voices.displayName(SpeakSettings.voice))
    }
}
