import AppKit
import ReadrKit
import SwiftUI

/// Readr's visual pacer: hold a key over any text and a thin underline follows your hand
/// under the words, like a finger on paper. You set the pace; nothing auto-advances.
@MainActor
public final class PacerFeature: ReadrFeature {
    public let id = "pacer"
    public let title = "Pacer"
    public let symbol = "line.horizontal.3.decrease"
    public let permissions: Set<Permission> = [.accessibility, .screenRecording]

    private let controller = PacerController()
    private let readAlong = ReadAlongUnderline()
    private var running = false
    private var observer: NSObjectProtocol?

    public init() {}

    public func start() {
        PacerSettings.register()
        readAlong.start()
        apply()
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
    }

    private func apply() {
        let on = UserDefaults.standard.bool(forKey: PacerSettings.Key.enabled)
        guard on != running else { return }
        running = on
        on ? controller.start() : controller.stop()
    }

    public func menuItems() -> [NSMenuItem] {
        let s = PacerSettings.snapshot()
        let toggle = NSMenuItem(title: "Pacer", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        toggle.state = s.enabled ? .on : .off
        let hint = NSMenuItem(title: "Hold \(s.holdKey.label) over text and swipe", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        return [toggle, hint]
    }

    @objc private func toggleEnabled() {
        let d = UserDefaults.standard
        d.set(!d.bool(forKey: PacerSettings.Key.enabled), forKey: PacerSettings.Key.enabled)
    }

    public func settingsView() -> AnyView { AnyView(PacerSettingsView()) }

    /// `readr://pacer/demo?x=&y=`: a scripted swipe at that point, for live checks.
    /// `pace=` slows the hand down (2 = half speed); `record=<folder>` saves the screen
    /// around the guide as PNG frames, overlay included, for review videos.
    public func handle(_ url: URL) -> Bool {
        guard url.path == "/demo" else { return false }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func v(_ n: String) -> Double? { q.first { $0.name == n }?.value.flatMap(Double.init) }
        let p = (v("x")).flatMap { x in v("y").map { CGPoint(x: x, y: $0) } } ?? CGEvent(source: nil)?.location ?? .zero
        let record = q.first { $0.name == "record" }?.value.map { URL(fileURLWithPath: $0, isDirectory: true) }
        controller.demo(at: p, pace: max(0.25, v("pace") ?? 1), recordTo: record)
        return true
    }
}
