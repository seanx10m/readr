import AppKit
import ReadrKit
import ReadrPacer
import SwiftUI

/// The first-run (and menu-bar "Pacer tutorial...") window: a few lines of practice prose and
/// one instruction. When the pacer comes up over the window, it offers the three presets.
/// Nothing in it moves; the live pacer is the only motion.
@MainActor
final class TutorialWindowController: NSObject, NSWindowDelegate {
    private let features: [ReadrFeature]
    private let onDone: () -> Void
    private var window: NSWindow?
    private var observer: NSObjectProtocol?
    private let model = TutorialModel()

    init(features: [ReadrFeature], onDone: @escaping () -> Void) {
        self.features = features
        self.onDone = onDone
    }

    func show() {
        if window == nil {
            model.missing = Set(features.flatMap(\.permissions)).filter { !Permissions.isGranted($0) }
            model.step = .practice
            let view = TutorialView(model: model, finish: { [weak self] in self?.finish() })
            let host = NSHostingController(rootView: view)
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.title = "Welcome to Readr"
            w.setContentSize(NSSize(width: 520, height: 470))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
            // The pacer skips Readr's own windows when it reads the screen; keep this one.
            ScreenGrab.keptWindowNumbers = [w.windowNumber]
            observer = NotificationCenter.default.addObserver(
                forName: ReadrNotification.pacerDidActivate, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated { self?.pacerActivated(note) }
            }
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    private func pacerActivated(_ note: Notification) {
        guard model.step == .practice, let w = window, let p = ReadrNotification.point(of: note),
              let primary = NSScreen.screens.first else { return }
        let frame = ReadrNotification.globalRect(fromAppKit: w.frame, primaryHeight: primary.frame.height)
        if frame.contains(p) { model.step = .choose }
    }

    private func finish() {
        window?.close()
        onDone()
    }

    func windowWillClose(_ notification: Notification) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        ScreenGrab.keptWindowNumbers = []
        window = nil
    }
}

@MainActor
final class TutorialModel: ObservableObject {
    enum Step { case practice, choose }
    @Published var step: Step = .practice
    @Published var missing: Set<Permission> = []
}

private struct TutorialView: View {
    @ObservedObject var model: TutorialModel
    let finish: () -> Void
    @State private var picked: String? = PacerPreset.match()?.id

    private static let practice = """
        A good reading guide works like a finger under the line. \
        It stays where your eyes are, so you never lose your place when a line ends and the next one begins. \
        Move your hand at your own pace, because nothing here moves on its own. \
        Slow down for the hard parts, and glide through the easy ones.
        """

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.step == .practice ? "Try the pacer" : "That is it - pick a look")
                .font(.title2.weight(.semibold))
            Text(Self.practice)
                .font(.system(size: 17))
                .lineSpacing(10)
                .fixedSize(horizontal: false, vertical: true)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
            if model.step == .practice {
                practiceFooter
            } else {
                chooseFooter
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 520, height: 470)
    }

    private var practiceFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hold Option and swipe sideways across these lines.")
                .font(.headline)
            Text("A thin underline follows your hand. Release Option when you are done.")
                .foregroundStyle(.secondary)
            if !model.missing.isEmpty {
                let names = model.missing.map(\.title).sorted().joined(separator: " and ")
                Text("Readr needs \(names) first. Open Settings to allow it, then come back.")
                    .font(.callout).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Skip") { finish() }
            }
        }
    }

    private var chooseFooter: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick the one that feels right. You can change it any time in Settings.")
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(PacerPreset.all) { preset in
                    Button {
                        preset.apply()
                        picked = preset.id
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.name).font(.headline)
                            Text(preset.summary).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(picked == preset.id ? Color.accentColor : Color.secondary.opacity(0.3),
                                          lineWidth: picked == preset.id ? 2 : 1))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked == preset.id ? .isSelected : [])
                }
            }
            Text("Hold Option and swipe again to try it.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done") { finish() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}
