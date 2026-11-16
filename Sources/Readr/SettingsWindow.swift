import AppKit
import ReadrKit
import ServiceManagement
import SwiftUI

/// One Settings window: a General tab, then one tab per feature.
@MainActor
final class SettingsWindowController {
    private let features: [ReadrFeature]
    private var window: NSWindow?

    init(features: [ReadrFeature]) {
        self.features = features
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsRoot(features: features))
            let w = NSWindow(contentViewController: host)
            w.title = "Readr Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 600, height: 620))
            w.contentMinSize = NSSize(width: 520, height: 420)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // macOS may refuse activation (cooperative activation: e.g. launched from a
        // background process), which would leave the window behind the active app.
        window?.orderFrontRegardless()
    }
}

private struct SettingsRoot: View {
    let features: [ReadrFeature]

    var body: some View {
        TabView {
            GeneralSettingsView(features: features)
                .tabItem { Label("General", systemImage: "gearshape") }
            ForEach(features.indices, id: \.self) { i in
                features[i].settingsView()
                    .tabItem { Label(features[i].title, systemImage: features[i].symbol) }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
    }
}

/// Permissions (one list for every feature), launch at login, version.
private struct GeneralSettingsView: View {
    let features: [ReadrFeature]

    @State private var granted: [Permission: Bool] = [:]
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var needed: [Permission] {
        Permission.allCases.filter { p in features.contains { $0.permissions.contains(p) } }
    }

    var body: some View {
        Form {
            Section {
                ForEach(needed, id: \.self) { p in
                    PermissionRow(permission: p, users: users(of: p), granted: granted[p] ?? false)
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("macOS applies Screen Recording only after Readr restarts.")
                    .foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Launch Readr at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                HStack {
                    Text("Restart Readr")
                    Spacer()
                    Button("Restart", action: relaunch)
                }
            }

            Section {
                LabeledContent("Version", value: version)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(tick) { _ in refresh() }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private func users(of p: Permission) -> [String] {
        features.filter { $0.permissions.contains(p) }.map(\.title)
    }

    private func refresh() {
        for p in needed { granted[p] = Permissions.isGranted(p) }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Toast.show("Couldn't change the login item", success: false)
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

private struct PermissionRow: View {
    let permission: Permission
    let users: [String]
    let granted: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: permission == .accessibility ? "accessibility" : "rectangle.dashed.badge.record")
                .font(.title3)
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(permission.title)
                Text("Used by \(users.joined(separator: " and "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Allow\u{2026}") {
                    Permissions.ensure(permission, reason: "run \(users.joined(separator: " and "))")
                }
            }
        }
        .padding(.vertical, 2)
    }
}
