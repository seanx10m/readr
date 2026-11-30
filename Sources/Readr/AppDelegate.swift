import AppKit
import ReadrKit
import ReadrPacer
import ReadrSpeak

/// Wires every feature into the status menu, the Settings window and readr:// URLs.
/// Features never see each other; adding one is a line in `features`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let features: [ReadrFeature] = [SpeakFeature(), PacerFeature()]
    private var statusItem: NSStatusItem!
    private lazy var settings = SettingsWindowController(features: features)
    private lazy var tutorial = TutorialWindowController(features: features) { [weak self] in self?.settings.show() }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURLEvent(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "Readr")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Readr"

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        features.forEach { $0.start() }
        let perms = Permission.allCases.map { "\($0.rawValue)=\(Permissions.isGranted($0))" }.joined(separator: " ")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        DebugLog.write("app", "launched \(version), \(perms)")

        // First launch: a short practice window teaches the gesture, then opens Settings.
        if FirstRun.consume() == .showTutorial { tutorial.show() }
    }

    // Opening the app again (Finder, Spotlight, `open`) while it runs shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let missing = Set(features.flatMap(\.permissions)).filter { !Permissions.isGranted($0) }
        if !missing.isEmpty {
            let names = missing.map(\.title).sorted().joined(separator: " and ")
            menu.addItem(ClosureMenuItem("\u{26A0}\u{FE0E} Allow \(names)\u{2026}") { [weak self] in self?.settings.show() })
            menu.addItem(.separator())
        }
        for feature in features {
            menu.addItem(.sectionHeader(title: feature.title))
            feature.menuItems().forEach(menu.addItem)
            menu.addItem(.separator())
        }
        menu.addItem(ClosureMenuItem("Pacer tutorial\u{2026}") { [weak self] in self?.tutorial.show() })
        menu.addItem(ClosureMenuItem("Settings\u{2026}", key: ",") { [weak self] in self?.settings.show() })
        menu.addItem(ClosureMenuItem("Quit Readr", key: "q") { NSApp.terminate(nil) })
    }

    /// readr://settings opens Settings; readr://<feature-id>/... goes to that feature.
    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: s), let host = url.host else { return }
        if host == "settings" {
            settings.show()
        } else if let feature = features.first(where: { $0.id == host }), feature.handle(url) {
            return
        } else {
            Toast.show("Readr doesn't understand \(s)", success: false, duration: 3)
        }
    }
}
