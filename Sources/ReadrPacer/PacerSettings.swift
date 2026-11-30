import CoreGraphics
import Foundation

/// Every `pacer.*` UserDefaults key, with its default. The Settings tab binds these with
/// `@AppStorage`; the controller reads a snapshot each time the guide appears.
public enum PacerSettings {
    public enum Key {
        public static let enabled = "pacer.enabled"
        public static let holdKey = "pacer.holdKey"
        public static let style = "pacer.style"
        public static let guide = "pacer.guide"
        public static let reach = "pacer.reach"
        public static let lineLock = "pacer.lineLock"
        public static let color = "pacer.color"
        public static let weight = "pacer.weight"
        public static let autoLineReturn = "pacer.autoLineReturn"
        public static let flickToNextLine = "pacer.flickToNextLine"
        public static let pushToNextLine = "pacer.pushToNextLine"
        public static let mark = "pacer.mark"
        public static let readAlong = "pacer.readAlong"
        public static let markSize = "pacer.markSize"
        public static let chunkWords = "pacer.chunkWords"
        public static let chunkMotion = "pacer.chunkMotion"
        public static let showStops = "pacer.showStops"
        public static let focusLines = "pacer.focusLines"
    }

    public static let defaults: [String: Any] = [
        Key.enabled: true,
        Key.holdKey: HoldKey.option.rawValue,
        Key.style: PacerStyle.finger.rawValue,
        Key.guide: PacerGuide.underline.rawValue,
        Key.reach: 2.2,
        Key.lineLock: 1.6,
        Key.color: "#F5A524",
        Key.weight: 3.0,
        Key.autoLineReturn: true,
        Key.flickToNextLine: true,
        Key.pushToNextLine: true,
        Key.mark: PacerMark.underline.rawValue,
        Key.readAlong: true,
        Key.markSize: 1.0,
        Key.chunkWords: 3.5,
        Key.chunkMotion: ChunkMotion.slide.rawValue,
        Key.showStops: true,
        Key.focusLines: 1,
    ]

    public static let palette = ["#F5A524", "#4EA8FF", "#3DD68C", "#FF6B81", "#A78BFA"]

    public static func register(in store: UserDefaults = .standard) {
        store.register(defaults: defaults)
    }

    public struct Snapshot: Equatable {
        public var enabled: Bool
        public var holdKey: HoldKey
        public var tuning: PacerTuning
        public var colorHex: String
        public var weight: CGFloat
        public var guide: PacerGuide
        public var mark: PacerMark
        public var markSize: CGFloat
        public var chunkMotion: ChunkMotion
        public var showStops: Bool
        /// Spotlight: lines left undimmed, 1, 3 or 5 (the current line plus 1 or 2 each side).
        public var focusLines: Int = 1
    }

    /// Snaps any stored value to 1, 3 or 5.
    public static func clampFocusLines(_ n: Int) -> Int { n >= 5 ? 5 : n >= 3 ? 3 : 1 }

    public static func snapshot(_ store: UserDefaults = .standard) -> Snapshot {
        register(in: store)
        var t = PacerTuning()
        t.style = PacerStyle(rawValue: store.string(forKey: Key.style) ?? "") ?? .finger
        t.reach = CGFloat(store.double(forKey: Key.reach))
        t.lineLock = CGFloat(store.double(forKey: Key.lineLock))
        t.autoLineReturn = store.bool(forKey: Key.autoLineReturn)
        t.flickToNextLine = store.bool(forKey: Key.flickToNextLine)
        t.pushToNextLine = store.bool(forKey: Key.pushToNextLine)
        t.chunkWords = CGFloat(min(max(store.double(forKey: Key.chunkWords), 1), 8))
        return Snapshot(
            enabled: store.bool(forKey: Key.enabled),
            holdKey: HoldKey(rawValue: store.string(forKey: Key.holdKey) ?? "") ?? .option,
            tuning: t,
            colorHex: store.string(forKey: Key.color) ?? "#F5A524",
            weight: CGFloat(store.double(forKey: Key.weight)),
            guide: PacerGuide(rawValue: store.string(forKey: Key.guide) ?? "") ?? .underline,
            mark: PacerMark(rawValue: store.string(forKey: Key.mark) ?? "") ?? .underline,
            markSize: CGFloat(store.double(forKey: Key.markSize)),
            chunkMotion: ChunkMotion(rawValue: store.string(forKey: Key.chunkMotion) ?? "") ?? .slide,
            showStops: store.bool(forKey: Key.showStops),
            focusLines: clampFocusLines(store.integer(forKey: Key.focusLines))
        )
    }
}

/// The modifier the user holds to bring up the guide. Matching is exact, so holding
/// Option does not trigger on Option+Command.
public enum HoldKey: String, CaseIterable, Sendable {
    case option, control, command, controlOption

    public var label: String {
        switch self {
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .command: "⌘ Command"
        case .controlOption: "⌃⌥ Control+Option"
        }
    }

    public var flags: CGEventFlags {
        switch self {
        case .option: .maskAlternate
        case .control: .maskControl
        case .command: .maskCommand
        case .controlOption: [.maskControl, .maskAlternate]
        }
    }

    /// True when exactly this key's modifiers are down (Shift, Caps Lock and Fn ignored).
    public func matches(_ f: CGEventFlags) -> Bool {
        let relevant: CGEventFlags = [.maskAlternate, .maskControl, .maskCommand]
        return f.intersection(relevant) == flags
    }
}
