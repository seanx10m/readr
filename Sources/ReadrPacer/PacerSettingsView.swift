import SwiftUI

/// The Pacer tab in Readr's Settings window. Every control writes a `pacer.*` key, and the
/// controller re-reads them each time the guide appears, so changes apply on the next hold.
struct PacerSettingsView: View {
    typealias K = PacerSettings.Key

    private static func d<T>(_ k: String) -> T { PacerSettings.defaults[k] as! T }

    @AppStorage(K.enabled) private var enabled: Bool = d(K.enabled)
    @AppStorage(K.holdKey) private var holdKey: String = d(K.holdKey)
    @AppStorage(K.style) private var style: String = d(K.style)
    @AppStorage(K.guide) private var guide: String = d(K.guide)
    @AppStorage(K.mark) private var mark: String = d(K.mark)
    @AppStorage(K.pushToNextLine) private var push: Bool = d(K.pushToNextLine)
    @AppStorage(K.reach) private var reach: Double = d(K.reach)
    @AppStorage(K.lineLock) private var lineLock: Double = d(K.lineLock)
    @AppStorage(K.color) private var color: String = d(K.color)
    @AppStorage(K.weight) private var weight: Double = d(K.weight)
    @AppStorage(K.autoLineReturn) private var autoLineReturn: Bool = d(K.autoLineReturn)
    @AppStorage(K.flickToNextLine) private var flick: Bool = d(K.flickToNextLine)
    @AppStorage(K.readAlong) private var readAlong: Bool = d(K.readAlong)
    @AppStorage(K.markSize) private var markSize: Double = d(K.markSize)
    @AppStorage(K.chunkWords) private var chunkWords: Double = d(K.chunkWords)
    @AppStorage(K.chunkMotion) private var chunkMotion: String = d(K.chunkMotion)
    @AppStorage(K.showStops) private var showStops: Bool = d(K.showStops)
    @AppStorage(K.focusLines) private var focusLines: Int = d(K.focusLines)

    @State private var showAdvanced = false

    /// The preset the Mode, Mark, Guide and stop settings add up to, or nil for Custom.
    private var activePreset: PacerPreset? {
        PacerPreset.match([K.style: style, K.mark: mark, K.guide: guide,
                           K.chunkMotion: chunkMotion, K.showStops: showStops])
    }

    /// True when every setting matches its default, so Restore Defaults has nothing to do.
    private var allDefault: Bool {
        let d = PacerSettings.defaults
        let now: [String: AnyHashable] = [
            K.enabled: enabled, K.holdKey: holdKey, K.style: style, K.guide: guide, K.mark: mark,
            K.pushToNextLine: push, K.reach: reach, K.lineLock: lineLock, K.color: color,
            K.weight: weight, K.autoLineReturn: autoLineReturn, K.flickToNextLine: flick,
            K.readAlong: readAlong, K.markSize: markSize, K.chunkWords: chunkWords,
            K.chunkMotion: chunkMotion, K.showStops: showStops, K.focusLines: focusLines,
        ]
        return now.allSatisfy { k, v in (d[k] as? AnyHashable) == v }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Enable pacer", isOn: $enabled)
                Picker("Hold to read", selection: $holdKey) {
                    ForEach(HoldKey.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
            } footer: {
                Text("Hold the key over any text and swipe. Double-tap it to keep the guide on; Esc releases.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 8) {
                    ForEach(PacerPreset.all) { preset in
                        let on = activePreset == preset
                        Button { preset.apply() } label: {
                            Text(preset.name).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : nil)
                        .controlSize(.large)
                        .help(preset.summary)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                Text(activePreset.map { "\($0.name): \($0.summary)" }
                     ?? "Custom: your own mix of the dials below.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Presets")
            }

            Section {
              DisclosureGroup("Advanced: Feel", isExpanded: $showAdvanced) {
                dial("Reach", value: $reach, default: Self.d(K.reach), range: 1...4, format: "%.1f×",
                     help: "How far the guide travels for each bit of hand motion. Higher covers a line with a shorter swipe.")
                dial("Line lock", value: $lineLock, default: Self.d(K.lineLock), range: 0.8...3, format: "%.1f",
                     help: "How firmly the guide sticks to its line. Higher means a bigger push to change lines.")
                toggle("Push past the end for next line", isOn: $push,
                       help: "At the end of a line, keep swiping right and the guide wraps to the start of the next line.")
                toggle("Auto line return", isOn: $autoLineReturn,
                       help: "At the end of a line, swing back left and the guide drops to the next line.")
                toggle("Flick left for next line", isOn: $flick,
                       help: "A quick flick left from mid-line jumps to the start of the next line. Turn off if it catches re-reading.")
              }
            }

            Section("Read aloud") {
                toggle("Underline the spoken word on screen", isOn: $readAlong,
                       help: "While Readr reads text aloud, the underline moves under each word in the app you are reading.")
            }

            Section("Look") {
                Picker("Mark", selection: $mark) {
                    ForEach(PacerMark.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Size", selection: $markSize) {
                    Text("Small").tag(0.75); Text("Medium").tag(1.0); Text("Large").tag(1.3); Text("Extra large").tag(1.7)
                }
                .pickerStyle(.segmented)
                Picker("Guide", selection: $guide) {
                    ForEach(PacerGuide.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text(guideHelp).font(.caption).foregroundStyle(.secondary)
                if guide == PacerGuide.spotlight.rawValue {
                    Picker("Lines shown", selection: $focusLines) {
                        Text("1").tag(1); Text("3").tag(3); Text("5").tag(5)
                    }
                    .pickerStyle(.segmented)
                    Text("How many lines stay clear: the current one, plus one or two on each side.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Moves", selection: $style) {
                    Text("Smoothly").tag(PacerStyle.finger.rawValue)
                    Text("Word by word").tag(PacerStyle.word.rawValue)
                    Text("Chunk jump").tag(PacerStyle.chunk.rawValue)
                }
                .pickerStyle(.segmented)
                if style == PacerStyle.chunk.rawValue {
                    dial("Chunk size", value: $chunkWords, default: Self.d(K.chunkWords), range: 2...6, format: "%.1f",
                         help: "About how many words each stop covers. Long words count for more, so it adapts to the text.")
                    Picker("Jump", selection: $chunkMotion) {
                        ForEach(ChunkMotion.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Text(chunkHelp).font(.caption).foregroundStyle(.secondary)
                    toggle("Show the stops", isOn: $showStops,
                           help: "Small faint dots above the line mark every stop, so you always see where the mark will land.")
                }
                LabeledContent("Color") {
                    HStack(spacing: 8) {
                        ForEach(PacerSettings.palette, id: \.self) { hex in
                            Button { color = hex } label: {
                                Circle().fill(Color(nsColor: NSColor(hex: hex)))
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(.primary, lineWidth: color == hex ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(hex)
                        }
                    }
                }
                Picker("Weight", selection: $weight) {
                    Text("Thin").tag(2.0); Text("Medium").tag(3.0); Text("Bold").tag(4.0)
                }
                .pickerStyle(.segmented)
                preview
            }

            Section {
                HStack {
                    Text(allDefault ? "Using the default settings." : "Some settings differ from the defaults.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Defaults") {
                        let d = UserDefaults.standard
                        PacerSettings.defaults.keys.forEach { d.removeObject(forKey: $0) }
                    }
                    .disabled(allDefault)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>, help: String) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(help)
        }
    }

    /// A slider with a tick at its default and, once moved off it, a button to go back.
    private func dial(_ title: String, value: Binding<Double>, default def: Double,
                      range: ClosedRange<Double>, format: String, help: String) -> some View {
        let isDefault = abs(value.wrappedValue - def) < 0.05
        return LabeledContent {
            HStack(spacing: 8) {
                Slider(value: value, in: range, step: 0.1)
                    .frame(minWidth: 160)
                    .background(alignment: .bottomLeading) {
                        GeometryReader { g in
                            let knob: CGFloat = 20
                            let f = (def - range.lowerBound) / (range.upperBound - range.lowerBound)
                            Capsule().fill(.secondary)
                                .frame(width: 2, height: 6)
                                .offset(x: knob / 2 + (g.size.width - knob) * f - 1, y: g.size.height + 1)
                        }
                    }
                Text(String(format: format, value.wrappedValue))
                    .monospacedDigit().frame(width: 40, alignment: .trailing)
                Button { value.wrappedValue = def } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Back to the default, \(String(format: format, def))")
                .opacity(isDefault ? 0 : 1)
                .disabled(isDefault)
            }
        } label: {
            Text(title)
            Text("\(help) Default: \(String(format: format, def)).")
        }
    }

    private var chunkHelp: String {
        let motion = switch ChunkMotion(rawValue: chunkMotion) ?? .slide {
        case .slide: "The mark slides to the next stop."
        case .hop: "The mark hops to the next stop along a small arc."
        case .appear: "The mark appears at the next stop, with no motion."
        }
        let perLine = max(1, Int((60 / (6 * chunkWords)).rounded()))
        return "Stops are about \(String(format: "%.1f", chunkWords)) words long (a Readr word is 6 characters), "
            + "so a typical book line gets \(perLine). A short word never gets a stop alone. \(motion)"
    }

    private var guideHelp: String {
        switch PacerGuide(rawValue: guide) ?? .underline {
        case .underline: "Just the underline, like a finger under the words."
        case .band: "A soft tint across the whole line, like a reading ruler."
        case .spotlight: "Dims everything but the line you are on."
        }
    }

    private var preview: some View {
        LabeledContent("Preview") {
            Text("the quick brown fox")
                .font(.system(size: 15))
                .padding(.horizontal, 4).padding(.vertical, 2)
                .background(previewLine)
                .overlay(alignment: .bottomLeading) { previewBar }
                .padding(.top, mark == PacerMark.driver.rawValue ? 44 * markSize + 4 : 14)
                .padding(.bottom, 14)
        }
    }

    @ViewBuilder private var previewLine: some View {
        switch PacerGuide(rawValue: guide) ?? .underline {
        case .band: RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: NSColor(hex: color)).opacity(0.22))
        case .spotlight: RoundedRectangle(cornerRadius: 4).fill(.background)
                .shadow(color: .black.opacity(0.55), radius: 6)
        case .underline: Color.clear
        }
    }

    private var previewBar: some View {
        GeometryReader { g in
            let isWord = style == PacerStyle.word.rawValue
            let isChunk = style == PacerStyle.chunk.rawValue
            let w: CGFloat = g.size.width * (isChunk ? 0.5 : isWord ? 0.24 : 0.36)
            let x = g.size.width * 0.24
            let h = g.size.height
            let wt = CGFloat(weight)
            let c = Color(nsColor: NSColor(hex: color))
            switch PacerMark(rawValue: mark) ?? .underline {
            case .underline:
                RoundedRectangle(cornerRadius: wt * markSize / 2).fill(c.opacity(0.92))
                    .frame(width: w, height: wt * markSize).offset(x: x, y: h + 1)
            case .dot:
                let d = max(6, wt * 2.2) * markSize
                Circle().fill(c).frame(width: d, height: d).offset(x: x + w / 2 - d / 2, y: h + 1)
            case .pointer:
                let th = max(5, h * 0.36) * markSize
                PointerShape().fill(c).frame(width: th * 1.5, height: th)
                    .offset(x: x + w / 2 - th * 0.75, y: -th - 1)
            case .highlight:
                let p = 2 * markSize
                RoundedRectangle(cornerRadius: 3).fill(c.opacity(0.32))
                    .frame(width: w + p * 2, height: h + p).offset(x: x - p, y: -p / 2)
            case .box:
                let p = 3 * markSize
                RoundedRectangle(cornerRadius: 5).strokeBorder(c, lineWidth: max(1.5, wt * markSize * 0.6))
                    .frame(width: w + p * 2, height: h + p * 2).offset(x: x - p, y: -p)
            case .driver:
                let hs = h * markSize
                let side = DriverArt.side(lineHeight: hs), pad = DriverArt.pad(lineHeight: hs)
                Image(nsImage: DriverArt.image(side: side, accent: NSColor(hex: color)))
                    .offset(x: x + w / 2 - pad, y: -side + pad - 1)
            }
        }
    }
}

/// A triangle pointing down, for the Pointer mark's preview.
private struct PointerShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.closeSubpath()
        }
    }

}
