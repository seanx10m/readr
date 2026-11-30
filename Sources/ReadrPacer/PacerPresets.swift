import Foundation

/// One-click bundles of `pacer.*` settings. A preset only writes the keys it names, so the
/// rest (color, weight, hold key, Feel dials) stay as the user set them.
public struct PacerPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    /// Raw `UserDefaults` string values keyed by `PacerSettings.Key`.
    public let values: [String: String]
    /// `pacer.showStops` is the only Bool a preset sets, so it has its own field.
    public let showStops: Bool?

    typealias K = PacerSettings.Key

    public static let ruler = PacerPreset(
        id: "ruler", name: "Ruler", summary: "An underline that follows your hand, on a soft tinted line.",
        values: [K.style: PacerStyle.finger.rawValue, K.mark: PacerMark.underline.rawValue,
                 K.guide: PacerGuide.band.rawValue], showStops: nil)

    public static let focus = PacerPreset(
        id: "focus", name: "Focus", summary: "An underline that follows your hand, with the rest of the page dimmed.",
        values: [K.style: PacerStyle.finger.rawValue, K.mark: PacerMark.underline.rawValue,
                 K.guide: PacerGuide.spotlight.rawValue], showStops: nil)

    public static let chunk = PacerPreset(
        id: "chunk", name: "Chunk", summary: "The Driver hops along the line a few words at a time, with faint stops.",
        values: [K.style: PacerStyle.chunk.rawValue, K.mark: PacerMark.driver.rawValue,
                 K.guide: PacerGuide.underline.rawValue, K.chunkMotion: ChunkMotion.hop.rawValue],
        showStops: true)

    public static let all: [PacerPreset] = [ruler, focus, chunk]

    /// Writes this preset's keys.
    public func apply(to store: UserDefaults = .standard) {
        for (k, v) in values { store.set(v, forKey: k) }
        if let showStops { store.set(showStops, forKey: K.showStops) }
    }

    /// True when every key this preset names holds the preset's value. `current` maps a
    /// key to its current value (a String, or a Bool for `showStops`); a missing key counts as unset.
    public func matches(_ current: [String: AnyHashable]) -> Bool {
        for (k, v) in values where (current[k] as? String) != v { return false }
        if let showStops, (current[K.showStops] as? Bool) != showStops { return false }
        return true
    }

    /// The keys `matches` reads.
    public static let keys: [String] = [K.style, K.mark, K.guide, K.chunkMotion, K.showStops]

    /// The current value of every key presets use, with registered defaults applied.
    public static func current(in store: UserDefaults = .standard) -> [String: AnyHashable] {
        PacerSettings.register(in: store)
        var out: [String: AnyHashable] = [:]
        for k in keys {
            if k == K.showStops {
                out[k] = store.bool(forKey: k)
            } else if let s = store.string(forKey: k) {
                out[k] = s
            }
        }
        return out
    }

    /// The preset matching `current`, or nil for Custom. Each preset names a different
    /// guide or style, so at most one matches.
    public static func match(_ current: [String: AnyHashable]) -> PacerPreset? {
        all.first { $0.matches(current) }
    }

    public static func match(in store: UserDefaults = .standard) -> PacerPreset? {
        match(current(in: store))
    }
}
