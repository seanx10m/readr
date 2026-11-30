import XCTest
@testable import ReadrPacer

final class PacerPresetTests: XCTestCase {
    private func store() -> UserDefaults {
        let name = "readr.test.presets.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testApplyWritesExpectedSnapshot() {
        let d = store()
        PacerPreset.ruler.apply(to: d)
        var s = PacerSettings.snapshot(d)
        XCTAssertEqual(s.tuning.style, .finger)
        XCTAssertEqual(s.mark, .underline)
        XCTAssertEqual(s.guide, .band)

        PacerPreset.focus.apply(to: d)
        s = PacerSettings.snapshot(d)
        XCTAssertEqual(s.guide, .spotlight)

        PacerPreset.chunk.apply(to: d)
        s = PacerSettings.snapshot(d)
        XCTAssertEqual(s.tuning.style, .chunk)
        XCTAssertEqual(s.chunkMotion, .hop)
        XCTAssertTrue(s.showStops)
    }

    func testApplyLeavesOtherKeysAlone() {
        let d = store()
        d.set("#4EA8FF", forKey: PacerSettings.Key.color)
        d.set(3.0, forKey: PacerSettings.Key.reach)
        PacerPreset.chunk.apply(to: d)
        let s = PacerSettings.snapshot(d)
        XCTAssertEqual(s.colorHex, "#4EA8FF")
        XCTAssertEqual(s.tuning.reach, 3.0)
    }

    func testMatchDetectsEachPreset() {
        for preset in PacerPreset.all {
            let d = store()
            preset.apply(to: d)
            XCTAssertEqual(PacerPreset.match(in: d), preset, preset.name)
        }
    }

    func testDefaultsAndEditsAreCustom() {
        let d = store()
        XCTAssertNil(PacerPreset.match(in: d))
        PacerPreset.ruler.apply(to: d)
        d.set(PacerMark.box.rawValue, forKey: PacerSettings.Key.mark)
        XCTAssertNil(PacerPreset.match(in: d))
        PacerPreset.chunk.apply(to: d)
        d.set(false, forKey: PacerSettings.Key.showStops)
        XCTAssertNil(PacerPreset.match(in: d))
    }

    func testPresetsNeverBothMatch() {
        for a in PacerPreset.all {
            let d = store()
            a.apply(to: d)
            let cur = PacerPreset.current(in: d)
            XCTAssertEqual(PacerPreset.all.filter { $0.matches(cur) }.count, 1)
        }
    }
}
