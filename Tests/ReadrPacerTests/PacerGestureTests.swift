import Foundation
import Testing
@testable import ReadrPacer

/// Plays the hold key against a clock, with `engaged` tracked the way the controller
/// tracks it: up from `.arm`/`.latch` until `.dismiss`.
struct PacerGestureTests {
    struct Hand {
        var g = PacerGesture()
        var t: TimeInterval = 10
        var engaged = false
        var log: [PacerGesture.Action] = []

        mutating func apply(_ a: PacerGesture.Action) {
            switch a {
            case .arm, .latch: engaged = true
            case .dismiss: engaged = false
            case .none: break
            }
            log.append(a)
        }
        mutating func down() { apply(g.key(held: true, engaged: engaged, now: t)) }
        mutating func up() { apply(g.key(held: false, engaged: engaged, now: t)) }
        mutating func wait(_ s: TimeInterval) { t += s }
        mutating func hold(_ s: TimeInterval) { down(); wait(s); up() }
        mutating func tap() { hold(0.05) }
        mutating func doubleTap() { tap(); wait(0.1); tap() }
        mutating func cancel() { apply(g.cancel()) }
    }

    @Test func holdShowsAndReleaseHides() {
        var h = Hand()
        h.down()
        #expect(h.engaged)
        h.wait(1); h.up()
        #expect(!h.engaged)
    }

    @Test func doubleTapLatches() {
        var h = Hand()
        h.doubleTap()
        #expect(h.engaged && h.g.latched)
    }

    /// The reported bug: once latched, pressing the key again did nothing.
    @Test func tapWhileLatchedDismisses() {
        var h = Hand()
        h.doubleTap()
        h.wait(3)
        h.tap()
        #expect(!h.engaged && !h.g.latched)
    }

    @Test func longPressWhileLatchedDismissesAndReleaseStaysDown() {
        var h = Hand()
        h.doubleTap()
        h.wait(3)
        h.down()
        #expect(!h.engaged)
        h.wait(1); h.up()
        #expect(!h.engaged && h.log.last == PacerGesture.Action.none)
    }

    /// Dismissing with a tap must not count toward a new double-tap.
    @Test func dismissTapDoesNotRelatch() {
        var h = Hand()
        h.doubleTap()
        h.wait(3)
        h.tap()
        h.wait(0.1); h.tap()
        #expect(!h.g.latched)
    }

    /// The reported bug: Esc (or a click) while a latched guide was still reading the
    /// screen left `latched` set, so the next hold never went away on release.
    @Test func cancelWhileLatchedArmingClearsLatch() {
        var h = Hand()
        h.doubleTap()
        h.cancel()
        h.wait(2)
        h.hold(1)
        #expect(!h.engaged && !h.g.latched)
    }

    @Test func escDuringHoldThenReleaseIsQuiet() {
        var h = Hand()
        h.down(); h.wait(0.05)
        h.cancel()
        h.up()
        #expect(h.log.last == PacerGesture.Action.none)
        h.wait(0.1); h.tap()
        #expect(!h.g.latched)  // the Esc'd press is not the first half of a double-tap
    }

    /// The event tap can drop a key-up. The next real press-and-release must still
    /// take the guide down.
    @Test func lostKeyUpRecoversOnNextPress() {
        var h = Hand()
        h.down()          // key-up for this press never arrives
        h.wait(5)
        h.down()          // repeat of the held state: ignored
        #expect(h.engaged)
        h.up()
        #expect(!h.engaged)
    }

    /// Shift or another modifier changing under a held key is not a new press.
    @Test func repeatedHeldFlagsAreIgnored() {
        var h = Hand()
        h.down()
        h.down()
        #expect(h.engaged && h.log == [.arm, PacerGesture.Action.none])
    }
}
