import AppKit
import Foundation
import Testing
@testable import ReadrSpeak

@MainActor @Suite(.serialized) struct ReaderStyleTests {
    private func clean() {
        SpeakSettings.resetReaderStyle()
    }

    @Test func defaultsEqualTheOriginalLook() {
        clean()
        let s = SpeakSettings.readerStyle
        #expect(s == .default)
        #expect(s.textSize == 18)
        #expect(s.lineSpacing == 4)
        #expect(s.letterSpacing == 0)
        #expect(s.wordSpacing == 0)
        #expect(s.width == .wide)
        #expect(s.theme == .light)
        #expect(s.width.maxLineWidth == nil)
        #expect(ReaderPalette.light.paper == ReaderTheme.paper)
    }

    @Test func savedValuesAreReadAndClamped() {
        clean()
        defer { clean() }
        UserDefaults.standard.set(500.0, forKey: SpeakSettings.textSizeKey)
        UserDefaults.standard.set(-3.0, forKey: SpeakSettings.lineSpacingKey)
        UserDefaults.standard.set("narrow", forKey: SpeakSettings.readableWidthKey)
        UserDefaults.standard.set("sepia", forKey: SpeakSettings.themeKey)
        let s = SpeakSettings.readerStyle
        #expect(s.textSize == ReaderStyle.sizeRange.upperBound)
        #expect(s.lineSpacing == 0)
        #expect(s.width == .narrow)
        #expect(s.theme == .sepia)
        UserDefaults.standard.set("nonsense", forKey: SpeakSettings.themeKey)
        #expect(SpeakSettings.readerStyle.theme == .light)
    }

    @Test func narrowerMeansShorterLines() {
        let n = ReaderWidth.narrow.maxLineWidth!, m = ReaderWidth.medium.maxLineWidth!
        #expect(n < m)
        #expect(ReaderWidth.wide.maxLineWidth == nil)
    }

    @Test func themesDifferAndSystemFollowsTheAppearance() {
        #expect(ReaderThemeChoice.system.palette(systemIsDark: true) == .dark)
        #expect(ReaderThemeChoice.system.palette(systemIsDark: false) == .light)
        #expect(ReaderThemeChoice.sepia.palette(systemIsDark: true) == .sepia)
        #expect(ReaderPalette.dark != .light)
        #expect(ReaderPalette.sepia != .light)
        #expect(ReaderThemeChoice.dark.isDark(systemIsDark: false))
        #expect(!ReaderThemeChoice.sepia.isDark(systemIsDark: true))
    }

    @Test func attributedTextCarriesTheSpacing() {
        var style = ReaderStyle.default
        style.textSize = 20
        style.lineSpacing = 9
        style.letterSpacing = 0.05
        style.wordSpacing = 0.25
        let a = style.attributed(text: "ab cd", runs: [], foreground: .gray)
        let font = a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == 20)
        let para = a.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(para?.lineSpacing == 9)
        #expect(a.attribute(.kern, at: 0, effectiveRange: nil) as? CGFloat == 1.0)     // 0.05 em of 20 pt
        #expect(a.attribute(.kern, at: 2, effectiveRange: nil) as? CGFloat == 6.0)     // (0.05 + 0.25) em at the space
    }

    @Test func defaultStyleAddsNoKern() {
        let a = ReaderStyle.default.attributed(text: "a b", runs: [], foreground: .gray)
        #expect(a.attribute(.kern, at: 1, effectiveRange: nil) == nil)
    }

    @Test func openPanelFollowsASettingsChange() throws {
        clean()
        defer {
            clean()
            for key in [SpeakSettings.panelFrameKey, SpeakSettings.compactFrameKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let panel = ReaderPanel()
        panel.load(PanelLayout.sample, title: "Selection", source: nil)
        #expect(panel.textFontSize == 18)
        UserDefaults.standard.set(26.0, forKey: SpeakSettings.textSizeKey)   // posts didChangeNotification
        panel.refreshStyleForTesting()
        #expect(panel.textFontSize == 26)
    }
}
