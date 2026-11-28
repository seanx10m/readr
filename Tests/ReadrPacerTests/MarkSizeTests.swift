import CoreGraphics
import Testing
@testable import ReadrPacer

/// Size makes every mark bigger, not just Pointer, Dot and Driver.
@MainActor
struct MarkSizeTests {
    @Test(arguments: PacerMark.allCases)
    func everyMarkGrowsWithSize(_ mark: PacerMark) {
        func frame(_ size: CGFloat) -> CGRect {
            UnderlineRenderer.markFrame(mark, x: 100, y: 120, width: 80, weight: 3,
                                        lineTop: 100, lineHeight: 20, size: size)
        }
        let medium = frame(1), xl = frame(1.7)
        #expect(xl.height > medium.height, "\(mark) should get taller")
        #expect(xl.width >= medium.width, "\(mark) should not get narrower")
    }
}
