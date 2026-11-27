import AVFoundation
import Foundation
import ReadrKit

/// Plays one clip. AVAudioPlayer in the app, a fake in tests.
@MainActor
protocol ClipPlayer: AnyObject {
    var duration: TimeInterval { get }
    var currentTime: TimeInterval { get }
    var isPlaying: Bool { get }
    func play()
    func pause()
    func stop()
}

@MainActor
final class SystemClipPlayer: ClipPlayer {
    private let player: AVAudioPlayer
    init(wav: Data) throws {
        player = try AVAudioPlayer(data: wav)
        player.prepareToPlay()
    }
    var duration: TimeInterval { player.duration }
    var currentTime: TimeInterval { player.currentTime }
    var isPlaying: Bool { player.isPlaying }
    func play() { player.play() }
    func pause() { player.pause() }
    func stop() { player.stop() }
}

/// Speech from an OpenAI-compatible server. Text is cut into sentence chunks; chunk N+1
/// is fetched while chunk N plays. The highlight follows the player's current time against
/// the server's word timings, or estimated ones when the server gives none.
@MainActor
final class RemoteSpeechEngine: SpeechEngine {
    var onWord: ((NSRange) -> Void)?
    var onFinished: (() -> Void)?
    var onPhase: ((SpeechPhase) -> Void)?

    private let settings: () -> ProviderSettings
    private let client: () -> TTSClient
    private let makePlayer: @MainActor (Data) throws -> ClipPlayer
    private let tickInterval: TimeInterval

    private var text: NSString = ""
    private var chunks: [TextChunk] = []
    private var results: [Int: Result<TTSClip, Error>] = [:]
    private var fetches: [Int: Task<Void, Never>] = [:]
    private var snapshot: ProviderSettings?
    private var generation = 0
    private var playIndex = 0           // the chunk being played, or waited for
    private var waiting = false         // `playIndex` is not ready yet
    private var paused = false
    private var player: ClipPlayer?
    private var words: [TimedWord] = []     // of the playing chunk, in full-text UTF-16
    private var lastWord = -1
    private var timer: Timer?
    private var active = false

    init(settings: @escaping () -> ProviderSettings = { .current() },
         client: @escaping () -> TTSClient = { TTSClient() },
         makePlayer: @escaping @MainActor (Data) throws -> ClipPlayer = { try SystemClipPlayer(wav: $0) },
         tickInterval: TimeInterval = 1.0 / 30) {
        self.settings = settings
        self.client = client
        self.makePlayer = makePlayer
        self.tickInterval = tickInterval
    }

    // MARK: SpeechEngine

    func speak(_ text: NSString, from start: Int) {
        teardown()
        generation += 1
        self.text = text
        chunks = TextChunker.chunks(in: text, from: start)
        snapshot = settings()
        guard !chunks.isEmpty else { onFinished?(); return }
        active = true
        paused = false
        playIndex = 0
        waiting = true
        onPhase?(.generating(buffering: false))
        DebugLog.write("speak", "remote speak from \(start): \(chunks.count) chunks, \(snapshot?.provider.rawValue ?? "?")")
        fetch(0)
    }

    func pause() {
        guard active else { return }
        paused = true
        player?.pause()
        stopTimer()
        onPhase?(.paused)
    }

    func resume() {
        guard active, paused else { return }
        paused = false
        if let player {
            player.play()
            startTimer()
            onPhase?(.speaking)
        } else if waiting {
            if let r = results[playIndex] { arrived(playIndex, r) }
            else { onPhase?(.generating(buffering: playIndex > 0)) }
        }
    }

    /// Cancels requests and playback. Safe to call when idle.
    func stop() {
        generation += 1
        teardown()
    }

    // MARK: Pipeline

    private func teardown() {
        active = false
        waiting = false
        paused = false
        stopTimer()
        player?.stop()
        player = nil
        for t in fetches.values { t.cancel() }
        fetches = [:]
        results = [:]
        words = []
        lastWord = -1
    }

    private func fetch(_ i: Int) {
        guard i < chunks.count, fetches[i] == nil, results[i] == nil, let snapshot else { return }
        let range = chunks[i].range
        let input = text.substring(with: range)
        let client = client()
        let gen = generation
        fetches[i] = Task { [weak self] in
            let result: Result<TTSClip, Error>
            do { result = .success(try await client.synthesize(input, settings: snapshot)) }
            catch is CancellationError { DebugLog.write("speak", "remote chunk \(i) cancelled"); return }
            catch { result = .failure(error) }
            if Task.isCancelled { return }
            guard let self, self.generation == gen else { return }
            DebugLog.write("speak", "remote chunk \(i) \(result.isSuccess ? "arrived" : "failed")")
            self.fetches[i] = nil
            self.results[i] = result
            if self.waiting, self.playIndex == i, !self.paused { self.arrived(i, result) }
        }
    }

    /// The chunk we are waiting on is here: play it, or end the read with its error.
    private func arrived(_ i: Int, _ result: Result<TTSClip, Error>) {
        guard active, i == playIndex else { return }
        switch result {
        case let .failure(error):
            fail(error)
        case let .success(clip):
            do {
                let p = try makePlayer(clip.audio)
                waiting = false
                player = p
                let chunk = chunks[i]
                let local = clip.words ?? WordTiming.estimate(text: text.substring(with: chunk.range) as NSString,
                                                              duration: p.duration)
                words = local.map {
                    TimedWord(start: $0.start, end: $0.end,
                              range: NSRange(location: $0.range.location + chunk.range.location, length: $0.range.length))
                }
                lastWord = -1
                p.play()
                DebugLog.write("speak", "remote chunk \(i) playing, \(words.count) words, \(clip.words == nil ? "estimated" : "server") timings")
                onPhase?(.speaking)
                startTimer()
                fetch(i + 1)            // the next chunk generates while this one plays
                tick()
            } catch {
                fail(TTSError.badResponse)
            }
        }
    }

    private func fail(_ error: Error) {
        let message = (error as? TTSError)?.message ?? "The voice server failed"
        DebugLog.write("speak", "remote failed: \(message)")
        generation += 1
        teardown()
        onPhase?(.failed(message))
    }

    // MARK: Highlight

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// One look at the player: move the highlight, and move on when the clip is over.
    func tick() {
        guard active, let player, !paused else { return }
        if let i = WordTiming.index(at: player.currentTime, in: words), i != lastWord {
            lastWord = i
            onWord?(words[i].range)
        }
        if !player.isPlaying { clipEnded() }
    }

    private func clipEnded() {
        stopTimer()
        player = nil
        playIndex += 1
        if playIndex >= chunks.count {
            active = false
            onFinished?()
            return
        }
        waiting = true
        if let r = results[playIndex] {
            arrived(playIndex, r)
        } else {
            // The next chunk is late: show it, and keep waiting.
            onPhase?(.generating(buffering: true))
            fetch(playIndex)
        }
    }
}

private extension Result {
    var isSuccess: Bool { if case .success = self { return true } else { return false } }
}
