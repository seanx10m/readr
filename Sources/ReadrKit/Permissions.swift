import AppKit
import ApplicationServices
import CoreGraphics

/// A macOS privacy permission a feature can need.
public enum Permission: String, CaseIterable, Hashable, Sendable {
    /// Read text and selections from other apps, post synthetic keystrokes, watch global keys.
    case accessibility
    /// Capture pixels from the screen (OCR).
    case screenRecording

    public var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "Screen Recording"
        }
    }

    /// Deep link to this permission's pane in System Settings.
    public var settingsURL: URL {
        switch self {
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .screenRecording:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        }
    }
}

/// The one permission flow for every feature.
@MainActor
public enum Permissions {
    public static func isGranted(_ p: Permission) -> Bool {
        switch p {
        case .accessibility: return AXIsProcessTrusted()
        case .screenRecording: return CGPreflightScreenCaptureAccess()
        }
    }

    /// Returns true when `p` is granted. Otherwise asks for it and returns false: the
    /// first time through the system prompt, after that (macOS shows each prompt only
    /// once) by opening the right System Settings pane. `reason` finishes the sentence
    /// "Readr needs <permission> to ...", for example "read selected text".
    @discardableResult
    public static func ensure(_ p: Permission, reason: String) -> Bool {
        if isGranted(p) { return true }
        let askedKey = "general.asked.\(p.rawValue)"
        let askedBefore = UserDefaults.standard.bool(forKey: askedKey)
        UserDefaults.standard.set(true, forKey: askedKey)

        switch p {
        case .accessibility:
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
        }
        if askedBefore { openSettings(for: p) }

        var msg = "Readr needs \(p.title) to \(reason)"
        if p == .screenRecording { msg += " - allow it, then quit and reopen Readr" }
        Toast.show(msg, success: false, duration: 4)
        return false
    }

    public static func openSettings(for p: Permission) {
        NSWorkspace.shared.open(p.settingsURL)
    }
}
