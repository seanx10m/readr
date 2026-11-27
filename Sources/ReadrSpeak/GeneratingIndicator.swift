import AppKit
import QuartzCore

/// "Generating voice..." with three pulsing dots, shown while a remote voice is making
/// audio. With Reduce Motion on, the dots stay put and fade together (still clearly
/// alive, nothing travels or scales).
final class GeneratingIndicator: NSStackView {
    private let dotsHost = NSView()
    private var dots: [CALayer] = []
    private let label = NSTextField(labelWithString: "")
    private(set) var isAnimating = false

    static let dotSize: CGFloat = 6
    static let dotGap: CGFloat = 4

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 8
        translatesAutoresizingMaskIntoConstraints = false

        let n = 3, d = Self.dotSize, g = Self.dotGap
        let width = CGFloat(n) * d + CGFloat(n - 1) * g
        dotsHost.translatesAutoresizingMaskIntoConstraints = false
        dotsHost.wantsLayer = true
        dotsHost.widthAnchor.constraint(equalToConstant: width).isActive = true
        dotsHost.heightAnchor.constraint(equalToConstant: 10).isActive = true
        for i in 0..<n {
            let l = CALayer()
            l.frame = CGRect(x: CGFloat(i) * (d + g), y: 2, width: d, height: d)
            l.cornerRadius = d / 2
            l.backgroundColor = ReaderTheme.teal70.cgColor
            l.opacity = 0.35
            dotsHost.layer?.addSublayer(l)
            dots.append(l)
        }
        label.font = ReaderTheme.font(12, "Medium", system: .medium)
        label.textColor = ReaderTheme.gray80
        label.lineBreakMode = .byTruncatingTail
        addArrangedSubview(dotsHost)
        addArrangedSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var text: String { label.stringValue }

    func start(_ text: String) {
        label.stringValue = text
        setAccessibilityLabel(text)
        guard !isAnimating else { return }
        isAnimating = true
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (i, dot) in dots.enumerated() {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.3, 1.0, 0.3]
            fade.keyTimes = [0, 0.5, 1]
            fade.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            fade.repeatCount = .infinity
            if reduce {
                fade.duration = 1.6
                dot.add(fade, forKey: "pulse")
            } else {
                let scale = CAKeyframeAnimation(keyPath: "transform.scale")
                scale.values = [0.8, 1.2, 0.8]
                scale.keyTimes = [0, 0.5, 1]
                scale.timingFunctions = fade.timingFunctions
                let group = CAAnimationGroup()
                group.animations = [fade, scale]
                group.duration = 1.2
                group.repeatCount = .infinity
                group.beginTime = dot.convertTime(CACurrentMediaTime(), from: nil) + Double(i) * 0.18
                group.fillMode = .backwards
                dot.add(group, forKey: "pulse")
            }
        }
    }

    func stop() {
        isAnimating = false
        for dot in dots { dot.removeAllAnimations() }
    }
}
