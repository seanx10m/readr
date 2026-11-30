import XCTest
@testable import ReadrKit

final class FirstRunTests: XCTestCase {
    func testDecision() {
        XCTAssertEqual(FirstRun.action(launchedBefore: false), .showTutorial)
        XCTAssertEqual(FirstRun.action(launchedBefore: true), .nothing)
    }

    func testConsumeShowsTutorialOnlyOnce() {
        let name = "readr.test.firstrun.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        XCTAssertEqual(FirstRun.consume(d), .showTutorial)
        XCTAssertEqual(FirstRun.consume(d), .nothing)
    }

    func testNotificationPoint() {
        let n = Notification(name: ReadrNotification.pacerDidActivate, object: nil, userInfo: ["x": 10.0, "y": 20.0])
        XCTAssertEqual(ReadrNotification.point(of: n), CGPoint(x: 10, y: 20))
        XCTAssertNil(ReadrNotification.point(of: Notification(name: ReadrNotification.pacerDidActivate)))
    }

    func testGlobalRectFlipsY() {
        let r = ReadrNotification.globalRect(fromAppKit: CGRect(x: 5, y: 100, width: 50, height: 40), primaryHeight: 900)
        XCTAssertEqual(r, CGRect(x: 5, y: 760, width: 50, height: 40))
    }
}
