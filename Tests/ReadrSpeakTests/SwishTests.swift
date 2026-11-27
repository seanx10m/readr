import XCTest
@testable import ReadrSpeak

final class SwishTests: XCTestCase {
    func testSwishIsShortQuietAtEdgesAndNeverClips() {
        let rate = 44_100.0
        let (l, r) = Swish.samples(sampleRate: rate)
        XCTAssertEqual(l.count, Int(Swish.duration * rate))
        XCTAssertEqual(l.count, r.count)
        let peak = zip(l, r).map { max(abs($0), abs($1)) }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.02, "audible")
        XCTAssertLessThan(peak, 1.0, "no clipping")
        XCTAssertLessThan(abs(l.first!) + abs(r.first!), 0.001, "fades in from silence")
        XCTAssertLessThan(abs(l.last!) + abs(r.last!), 0.001, "fades out to silence")
        XCTAssertLessThan(Swish.leadIn, Swish.duration, "voice lands before the swish ends")
    }
}
