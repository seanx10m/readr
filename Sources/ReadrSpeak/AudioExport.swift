import AVFoundation
import AppKit
import Foundation

/// "Save as audio": speaks text with the Apple voice into a file, using
/// `AVSpeechSynthesizer.write(_:toBufferCallback:)`. Nothing is played.
@MainActor
final class AudioExporter {
    enum Format: String {
        case m4a, caf
        /// What a file name says it wants; anything unknown is .m4a.
        static func forURL(_ url: URL) -> Format { url.pathExtension.lowercased() == "caf" ? .caf : .m4a }
    }

    private let synth = AVSpeechSynthesizer()
    private(set) var isExporting = false

    /// Writes `text` to `url`. `completion` runs on the main actor with nil on success.
    func export(_ text: String, to url: URL, completion: @escaping @MainActor (Error?) -> Void) {
        guard !isExporting else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Voices.resolve(SpeakSettings.voice)
        utterance.rate = SpeakSettings.appleRate(forSpeed: SpeakSettings.rate)
        let sink = Sink(url: url, format: Format.forURL(url))
        isExporting = true
        synth.write(utterance) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            let done = pcm.frameLength == 0
            var failure: Error?
            if !done {
                do { try sink.append(pcm) } catch { failure = error }
            }
            guard done || failure != nil else { return }
            let wrote = sink.close()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isExporting else { return }
                    self.isExporting = false
                    if failure != nil { self.synth.stopSpeaking(at: .immediate) }
                    if failure == nil, !wrote {
                        completion(NSError(domain: "Readr", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "The voice produced no audio."]))
                    } else {
                        completion(failure)
                    }
                }
            }
        }
    }

    /// Owns the output file. Buffers arrive one at a time on the synthesizer's queue.
    private final class Sink: @unchecked Sendable {
        let url: URL
        let format: Format
        private var file: AVAudioFile?
        private var wroteAnything = false
        private var closed = false

        init(url: URL, format: Format) { self.url = url; self.format = format }

        func append(_ buffer: AVAudioPCMBuffer) throws {
            if closed { return }
            if file == nil {
                let f = buffer.format
                var settings: [String: Any] = f.settings
                if format == .m4a {
                    settings = [AVFormatIDKey: kAudioFormatMPEG4AAC,
                                AVSampleRateKey: f.sampleRate,
                                AVNumberOfChannelsKey: f.channelCount,
                                AVEncoderBitRateKey: 64_000]
                }
                file = try AVAudioFile(forWriting: url, settings: settings,
                                       commonFormat: f.commonFormat, interleaved: f.isInterleaved)
            }
            try file?.write(from: buffer)
            wroteAnything = true
        }

        /// Finishes the file. Returns whether any audio was written.
        func close() -> Bool {
            closed = true
            file = nil      // releasing the AVAudioFile finalizes the container
            return wroteAnything
        }
    }
}
