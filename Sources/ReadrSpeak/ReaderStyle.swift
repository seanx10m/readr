import AppKit

/// The reading panel's palette. `ReaderTheme` holds the original light colors; the other
/// themes swap the same roles.
struct ReaderPalette: Equatable {
    var paper: NSColor      // content surface
    var bar: NSColor        // header/footer tint
    var rule: NSColor       // borders and rules
    var control: NSColor    // secondary controls
    var upcoming: NSColor   // text not yet spoken
    var spoken: NSColor     // text already spoken
    var wordFill: NSColor   // current-word fill
    var accent: NSColor     // current-word rule, primary control

    static let light = ReaderPalette(
        paper: ReaderTheme.paper, bar: ReaderTheme.gray10, rule: ReaderTheme.gray40,
        control: ReaderTheme.gray80, upcoming: ReaderTheme.gray60, spoken: ReaderTheme.gray100,
        wordFill: ReaderTheme.teal10, accent: ReaderTheme.teal70)

    static let dark = ReaderPalette(
        paper: ReaderTheme.c(30, 32, 38), bar: ReaderTheme.c(37, 39, 46), rule: ReaderTheme.c(62, 65, 75),
        control: ReaderTheme.c(190, 193, 203), upcoming: ReaderTheme.c(118, 121, 132),
        spoken: ReaderTheme.c(232, 234, 240), wordFill: ReaderTheme.c(30, 78, 92),
        accent: ReaderTheme.c(84, 187, 208))

    static let sepia = ReaderPalette(
        paper: ReaderTheme.c(244, 236, 216), bar: ReaderTheme.c(236, 226, 202), rule: ReaderTheme.c(214, 202, 172),
        control: ReaderTheme.c(92, 75, 55), upcoming: ReaderTheme.c(160, 143, 116),
        spoken: ReaderTheme.c(67, 52, 34), wordFill: ReaderTheme.c(226, 205, 160),
        accent: ReaderTheme.c(150, 88, 30))
}

enum ReaderThemeChoice: String, CaseIterable, Identifiable {
    case light, dark, sepia, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .sepia: "Sepia"
        case .system: "Follow system"
        }
    }

    /// The palette to draw with. `systemIsDark` only matters for `.system`.
    func palette(systemIsDark: Bool) -> ReaderPalette {
        switch self {
        case .light: .light
        case .dark: .dark
        case .sepia: .sepia
        case .system: systemIsDark ? .dark : .light
        }
    }

    /// Whether the palette is a dark one, so standard controls pick the right appearance.
    func isDark(systemIsDark: Bool) -> Bool {
        self == .dark || (self == .system && systemIsDark)
    }
}

/// How wide a line of text may get. Narrower means shorter lines.
enum ReaderWidth: String, CaseIterable, Identifiable {
    case narrow, medium, wide
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// The widest a line may be, in points. `nil` fills the panel, as the panel always has.
    var maxLineWidth: CGFloat? {
        switch self {
        case .narrow: 420
        case .medium: 600
        case .wide: nil
        }
    }
}

/// Typography and theme for the panel's full-text view. Defaults equal the original look.
struct ReaderStyle: Equatable {
    static let sizeRange: ClosedRange<Double> = 14...36
    static let lineSpacingRange: ClosedRange<Double> = 0...20
    static let letterSpacingRange: ClosedRange<Double> = 0...0.2    // em
    static let wordSpacingRange: ClosedRange<Double> = 0...0.6      // em

    var textSize = 18.0
    var lineSpacing = 4.0           // points between lines
    var letterSpacing = 0.0         // em
    var wordSpacing = 0.0           // em, added on top of letter spacing at each space
    var width = ReaderWidth.wide
    var theme = ReaderThemeChoice.light

    static let `default` = ReaderStyle()

    /// A style from raw stored values (what the settings view holds), clamped.
    static func current(textSize: Double, lineSpacing: Double, letterSpacing: Double, wordSpacing: Double,
                        width: String, theme: String) -> ReaderStyle {
        ReaderStyle(textSize: textSize, lineSpacing: lineSpacing, letterSpacing: letterSpacing,
                    wordSpacing: wordSpacing, width: ReaderWidth(rawValue: width) ?? .wide,
                    theme: ReaderThemeChoice(rawValue: theme) ?? .light).clamped()
    }

    /// Pulls every value into its range, so a hand-edited default cannot break the layout.
    func clamped() -> ReaderStyle {
        var s = self
        s.textSize = min(max(textSize, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        s.lineSpacing = min(max(lineSpacing, Self.lineSpacingRange.lowerBound), Self.lineSpacingRange.upperBound)
        s.letterSpacing = min(max(letterSpacing, Self.letterSpacingRange.lowerBound), Self.letterSpacingRange.upperBound)
        s.wordSpacing = min(max(wordSpacing, Self.wordSpacingRange.lowerBound), Self.wordSpacingRange.upperBound)
        return s
    }

    /// Extra space after each letter, and after each space, in points.
    var letterKern: CGFloat { CGFloat(letterSpacing * textSize) }
    var spaceKern: CGFloat { CGFloat((letterSpacing + wordSpacing) * textSize) }

    /// The text, set in this style. Only fonts, spacing and the paragraph style go here:
    /// the karaoke repaint owns the colors (`foreground` is the starting "not yet spoken" color).
    func attributed(text: String, runs: [(range: NSRange, kind: InlineKind)],
                    foreground: NSColor) -> NSMutableAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = CGFloat(lineSpacing)
        para.paragraphSpacing = 7
        let regular = ReaderTheme.font(CGFloat(textSize), "Medium", system: .medium)
        let attr = NSMutableAttributedString(string: text, attributes: [
            .font: regular,
            .foregroundColor: foreground,
            .paragraphStyle: para,
        ])
        let bold = ReaderTheme.font(CGFloat(textSize), "SemiBold", system: .semibold)
        let italic = NSFontManager.shared.convert(regular, toHaveTrait: .italicFontMask)
        let code = NSFont.monospacedSystemFont(ofSize: CGFloat(textSize) * 16 / 18, weight: .medium)
        for (r, kind) in runs where NSMaxRange(r) <= attr.length {
            attr.addAttribute(.font, value: kind == .bold ? bold : kind == .italic ? italic : code, range: r)
        }
        if letterSpacing > 0 { attr.addAttribute(.kern, value: letterKern, range: NSRange(location: 0, length: attr.length)) }
        if wordSpacing > 0 {
            let ns = text as NSString
            var i = 0
            while i < ns.length {
                if ns.character(at: i) == 0x20 { attr.addAttribute(.kern, value: spaceKern, range: NSRange(location: i, length: 1)) }
                i += 1
            }
        }
        return attr
    }
}

extension SpeakSettings {
    static let textSizeKey = "speak.textSize"
    static let lineSpacingKey = "speak.lineSpacing"
    static let letterSpacingKey = "speak.letterSpacing"
    static let wordSpacingKey = "speak.wordSpacing"
    static let readableWidthKey = "speak.readableWidth"
    static let themeKey = "speak.theme"
    /// Posted by the settings view after a comfort setting changes, so an open panel restyles.
    static let readerStyleChanged = Notification.Name("readr.speak.readerStyleChanged")

    /// The saved comfort settings, clamped; anything unset is the original look.
    static var readerStyle: ReaderStyle {
        let d = UserDefaults.standard
        var s = ReaderStyle()
        if let v = d.object(forKey: textSizeKey) as? Double { s.textSize = v }
        if let v = d.object(forKey: lineSpacingKey) as? Double { s.lineSpacing = v }
        if let v = d.object(forKey: letterSpacingKey) as? Double { s.letterSpacing = v }
        if let v = d.object(forKey: wordSpacingKey) as? Double { s.wordSpacing = v }
        s.width = d.string(forKey: readableWidthKey).flatMap(ReaderWidth.init) ?? s.width
        s.theme = d.string(forKey: themeKey).flatMap(ReaderThemeChoice.init) ?? s.theme
        return s.clamped()
    }

    static func resetReaderStyle() {
        for key in [textSizeKey, lineSpacingKey, letterSpacingKey, wordSpacingKey, readableWidthKey, themeKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        NotificationCenter.default.post(name: readerStyleChanged, object: nil)
    }
}
