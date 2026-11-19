import Foundation

/// The hold key's gesture grammar, kept free of AppKit so tests can play key presses
/// against a clock.
///
/// - Hold: the guide arms on press and goes away on release.
/// - Double-tap: the guide latches on without holding.
/// - Any press while the guide is up, held or latched, dismisses it. So does Esc.
///   One rule covers every state, including ones reached through a lost key-up
///   (the event tap can be disabled mid-press), so the guide can never get stuck.
///
/// `engaged` is the controller's truth: the guide is arming or showing.
struct PacerGesture {
    enum Action: Equatable {
        case none
        /// Start reading the text under the pointer, after the arming delay.
        case arm
        /// Double-tap: keep the guide up without the key held.
        case latch
        /// Take the guide down, whatever state it is in, and give the pointer back.
        case dismiss
    }

    static let tapMax: TimeInterval = 0.23
    static let doubleTapGap: TimeInterval = 0.42

    private(set) var latched = false
    private var isDown = false
    private var pressAt: TimeInterval = 0
    private var lastTap: TimeInterval = 0
    /// This press dismissed the guide, so its release is not a tap.
    private var swallowRelease = false

    /// Feed every modifier change; only edges of the hold key count, so Shift and
    /// friends changing under a held key do nothing.
    mutating func key(held: Bool, engaged: Bool, now: TimeInterval) -> Action {
        guard held != isDown else { return .none }
        isDown = held
        return held ? press(engaged: engaged, now: now) : release(now: now)
    }

    private mutating func press(engaged: Bool, now: TimeInterval) -> Action {
        pressAt = now
        if engaged || latched {
            swallowRelease = true
            latched = false
            lastTap = 0
            return .dismiss
        }
        return .arm
    }

    private mutating func release(now: TimeInterval) -> Action {
        if swallowRelease {
            swallowRelease = false
            return .none
        }
        if now - pressAt < Self.tapMax {
            if now - lastTap < Self.doubleTapGap {
                lastTap = 0
                latched = true
                return .latch
            }
            lastTap = now
        }
        return .dismiss
    }

    /// Esc, a typed key or a click while arming, or no text under the pointer.
    mutating func cancel() -> Action {
        latched = false
        lastTap = 0
        if isDown { swallowRelease = true }
        return .dismiss
    }
}
