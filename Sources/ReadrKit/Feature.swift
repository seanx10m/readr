import AppKit
import SwiftUI

/// One user-facing capability of Readr (Speak, Pacer, ...).
///
/// The app owns the menu bar, the Settings window and the permission flow; a feature
/// plugs into all three through this protocol and never touches another feature.
/// Settings live in `UserDefaults.standard` under keys prefixed with the feature `id`
/// (`"pacer.reach"`, `"speak.voice"`), so SwiftUI views can bind them with `@AppStorage`.
@MainActor
public protocol ReadrFeature: AnyObject {
    /// Stable identifier. Also the UserDefaults key prefix for this feature's settings.
    var id: String { get }
    /// Shown as the Settings tab label and the menu section header.
    var title: String { get }
    /// SF Symbol name for the Settings tab.
    var symbol: String { get }
    /// Permissions this feature needs. Listed in the General tab and requested through `Permissions`.
    var permissions: Set<Permission> { get }
    /// Called once at launch: register hotkeys, event monitors, observers.
    func start()
    /// This feature's section of the status menu. Called every time the menu opens.
    func menuItems() -> [NSMenuItem]
    /// This feature's Settings tab.
    func settingsView() -> AnyView
    /// Handles `readr://<id>/...` URLs (Shortcuts, Raycast, scripts). Optional: defaults to false.
    func handle(_ url: URL) -> Bool
}

public extension ReadrFeature {
    func handle(_ url: URL) -> Bool { false }
}
