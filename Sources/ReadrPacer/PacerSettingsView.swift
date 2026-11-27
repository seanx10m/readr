import SwiftUI

/// The Pacer tab in Readr's Settings window. Every control writes a `pacer.*` key, and the
/// controller re-reads them each time the guide appears, so changes apply on the next hold.
struct PacerSettingsView: View {
    typealias K = PacerSettings.Key

    @AppStorage(K.enabled) private var enabled = true
    @AppStorage(K.holdKey) private var holdKey = HoldKey.option.rawValue
    @AppStorage(K.style) private var style = PacerStyle.finger.rawValue
    @AppStorage(K.guide) private var guide = PacerGuide.underline.rawValue
    @AppStorage(K.mark) private var mark = PacerMark.underline.rawValue
    @AppStorage(K.pushToNextLine) private var push = true
    @AppStorage(K.reach) private var reach = 2.2
    @AppStorage(K.lineLock) private var lineLock = 1.6
    @AppStorage(K.color) private var color = "#F5A524"
    @AppStorage(K.weight) private var weight = 3.0
    @AppStorage(K.autoLineReturn) private var autoLineReturn = true
    @AppStorage(K.flickToNextLine) private var flick = true
    @AppStorage(K.readAlong) private var readAlong = true

    var body: some View {
        Form {
            Section {
                Toggle("Enable pacer", isOn: $enabled)
                Picker("Hold to read", selection: $holdKey) {
                    ForEach(HoldKey.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                Text("Hold the key over any text and swipe. Double-tap it to keep the guide on; Esc releases.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Feel") {
                dial("Reach", value: $reach, range: 1...4, format: "%.1f×",
                     help: "How far the guide travels for each bit of hand motion. Higher covers a line with a shorter swipe.")
                dial("Line lock", value: $lineLock, range: 0.8...3, format: "%.1f",
                     help: "How firmly the guide sticks to its line. Higher means a bigger push to change lines.")
                Toggle("Push past the end for next line", isOn: $push)
                Text("At the end of a line, keep swiping right and the guide wraps to the start of the next line.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Auto line return", isOn: $autoLineReturn)
                Text("At the end of a line, swing back left and the guide drops to the next line.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Flick left for next line", isOn: $flick)
                Text("A quick flick left from mid-line jumps to the start of the next line. Turn off if it catches re-reading.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Read aloud") {
                Toggle("Underline the spoken word on screen", isOn: $readAlong)
                Text("While Readr reads text aloud, the underline moves under each word in the app you are reading.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Look") {
                Picker("Mark", selection: $mark) {
                    ForEach(PacerMark.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Guide", selection: $guide) {
                    ForEach(PacerGuide.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text(guideHelp).font(.caption).foregroundStyle(.secondary)
                Picker("Moves", selection: $style) {
                    Text("Smoothly").tag(PacerStyle.finger.rawValue)
                    Text("Word by word").tag(PacerStyle.word.rawValue)
                }
                .pickerStyle(.segmented)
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
                Button("Reset to defaults") {
                    let d = UserDefaults.standard
                    PacerSettings.defaults.keys.forEach { d.removeObject(forKey: $0) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func dial(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                      format: String, help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                HStack {
                    Slider(value: value, in: range, step: 0.1).frame(minWidth: 160)
                    Text(String(format: format, value.wrappedValue))
                        .monospacedDigit().frame(width: 40, alignment: .trailing)
                }
            }
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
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
                .padding(.vertical, 14)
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
            let w: CGFloat = g.size.width * (isWord ? 0.24 : 0.36)
            let x = g.size.width * 0.24
            let h = g.size.height
            let wt = CGFloat(weight)
            let c = Color(nsColor: NSColor(hex: color))
            switch PacerMark(rawValue: mark) ?? .underline {
            case .underline:
                RoundedRectangle(cornerRadius: wt / 2).fill(c.opacity(0.92))
                    .frame(width: w, height: wt).offset(x: x, y: h + 1)
            case .dot:
                let d = max(6, wt * 2.2)
                Circle().fill(c).frame(width: d, height: d).offset(x: x + w / 2 - d / 2, y: h + 1)
            case .pointer:
                let th = max(5, h * 0.36)
                PointerShape().fill(c).frame(width: th * 1.5, height: th)
                    .offset(x: x + w / 2 - th * 0.75, y: -th - 1)
            case .highlight:
                RoundedRectangle(cornerRadius: 3).fill(c.opacity(0.32))
                    .frame(width: w + 4, height: h).offset(x: x - 2, y: 0)
            case .box:
                RoundedRectangle(cornerRadius: 5).strokeBorder(c, lineWidth: max(1.5, wt * 0.6))
                    .frame(width: w + 6, height: h + 6).offset(x: x - 3, y: -3)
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
