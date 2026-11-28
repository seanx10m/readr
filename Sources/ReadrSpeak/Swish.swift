import AVFoundation
import ReadrKit

/// A short whoosh played as a read starts, so the ear catches that Readr is about to talk.
/// Synthesized (filtered noise swept upward and panned left to right), so there is no
/// audio file to bundle. Off with `SpeakSettings.swish`.
@MainActor
enum Swish {
    nonisolated static let duration = 0.34
    /// How long speech waits after the swish starts, so the voice lands as it tails off.
    nonisolated static let leadIn = 0.24

    private static let engine = AVAudioEngine()
    private static let player = AVAudioPlayerNode()
    private static var buffer: AVAudioPCMBuffer?
    /// Bumped on every play, so a finished older swish never stops a newer one.
    private static var generation = 0

    static func play() {
        guard let buf = buffer ?? makeBuffer() else { return }
        buffer = buf
        if player.engine == nil {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: buf.format)
        }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            DebugLog.write("speak", "swish: engine failed to start: \(error)")
            return
        }
        player.stop()
        generation += 1
        let mine = generation
        // Stop the engine once the swish has played out: a running engine keeps the
        // audio hardware awake for as long as Readr runs.
        player.scheduleBuffer(buf, at: nil, completionCallbackType: .dataPlayedBack) { _ in
            Task { @MainActor in
                guard mine == generation else { return }
                player.stop()
                engine.stop()
            }
        }
        player.play()
    }

    private static func makeBuffer() -> AVAudioPCMBuffer? {
        let rate = 44_100.0
        let (left, right) = samples(sampleRate: rate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count)),
              let ch = buf.floatChannelData else { return nil }
        buf.frameLength = AVAudioFrameCount(left.count)
        for i in 0..<left.count { ch[0][i] = left[i]; ch[1][i] = right[i] }
        return buf
    }

    /// The swish as left and right sample arrays. Pure and seeded, so tests can check it.
    nonisolated static func samples(sampleRate rate: Double) -> ([Float], [Float]) {
        let n = Int(duration * rate)
        var left = [Float](repeating: 0, count: n)
        var right = [Float](repeating: 0, count: n)
        var seed: UInt32 = 0x9E37_79B9
        // State-variable band-pass, its center swept from 500 Hz up to 5 kHz.
        var low = 0.0, band = 0.0
        let q = 0.9
        for i in 0..<n {
            let t = Double(i) / Double(n)                       // 0...1
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed) / Double(UInt32.max) * 2 - 1
            let center = 500 * pow(10.0, t)                       // 500 Hz -> 5 kHz
            let f = 2 * sin(Double.pi * center / rate)
            let high = noise - low - q * band
            band += f * high
            low += f * band
            // Swell in, then a longer fall: peak at 40% of the way through.
            let env = t < 0.4 ? pow(t / 0.4, 2) : pow(1 - (t - 0.4) / 0.6, 2.5)
            let s = band * env * 0.5
            let pan = t * Double.pi / 2                         // left -> right
            left[i] = Float(s * cos(pan))
            right[i] = Float(s * sin(pan))
        }
        return (left, right)
    }
}
