import Foundation
import Testing
@testable import ReadrSpeak

// MARK: - Chunking, timing, mapping

@Suite struct Chunking {
    static let sentence = "This is a plain sentence of moderate length for chunking. "

    private func chunks(_ s: String, from: Int = 0) -> [String] {
        let ns = s as NSString
        return TextChunker.chunks(in: ns, from: from).map { ns.substring(with: $0.range) }
    }

    @Test func groupsSentencesIntoMidSizedChunks() {
        let text = String(repeating: Self.sentence, count: 30)
        let parts = chunks(text)
        #expect(parts.count > 3)
        #expect(parts.first!.count <= TextChunker.firstMaxLength)
        for p in parts.dropFirst().dropLast() {
            #expect(p.count >= TextChunker.minLength && p.count <= TextChunker.maxLength, "\(p.count)")
        }
        #expect(parts.allSatisfy { $0.count <= TextChunker.maxLength })
        // Nothing lost: the words come back in order.
        #expect(parts.joined(separator: " ").split(separator: " ") == text.split(separator: " "))
    }

    @Test func rangesAreOrderedTrimmedAndDisjoint() {
        let ns = String(repeating: Self.sentence, count: 12) as NSString
        let cs = TextChunker.chunks(in: ns)
        var end = 0
        for c in cs {
            #expect(c.range.location >= end)
            end = NSMaxRange(c.range)
            let t = ns.substring(with: c.range)
            #expect(t == t.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    @Test func startsFromAnOffset() {
        let text = "First one. Second one. Third one."
        let from = (text as NSString).range(of: "Second").location
        #expect(chunks(text, from: from).joined(separator: " ") == "Second one. Third one.")
        #expect(chunks(text, from: 10_000).isEmpty)
    }

    @Test func shortTextIsOneChunkAndBlankTextNone() {
        #expect(chunks("Hello there.") == ["Hello there."])
        #expect(chunks("  \n\n  ").isEmpty)
        #expect(chunks("...  !!!").isEmpty)
    }

    @Test func aRunOnSentenceSplitsAtClausesWithinTheLimit() {
        let long = (0..<120).map { "word\($0)" }.joined(separator: ", ")
        let parts = chunks(long)
        #expect(parts.count > 1)
        #expect(parts.allSatisfy { $0.count <= TextChunker.maxLength })
        #expect(parts.joined(separator: " ").replacingOccurrences(of: ",", with: "").split(separator: " ").count == 120)
    }

    @Test func neverCutsAnEmojiInHalf() {
        let text = String(repeating: "\u{1F600}", count: 500)
        for c in TextChunker.chunks(in: text as NSString) {
            let t = (text as NSString).substring(with: c.range)
            #expect(t.unicodeScalars.allSatisfy { $0 == "\u{1F600}" })
        }
    }
}

@Suite struct Timing {
    @Test func estimateSpansTheClipAndWeightsByLength() {
        let text = "a bb cccccc" as NSString
        let w = WordTiming.estimate(text: text, duration: 9)
        #expect(w.count == 3)
        #expect(w.first!.start == 0)
        #expect(abs(w.last!.end - 9) < 1e-9)
        #expect(zip(w, w.dropFirst()).allSatisfy { abs($0.end - $1.start) < 1e-9 })
        // 1 : 2 : 6 characters of 9.
        #expect(abs((w[0].end - w[0].start) - 1) < 1e-9)
        #expect(abs((w[2].end - w[2].start) - 6) < 1e-9)
        #expect(text.substring(with: w[2].range) == "cccccc")
    }

    @Test func punctuationAddsPausesAndIsNotHighlighted() {
        let text = "Stop. Go on, now" as NSString
        let w = WordTiming.estimate(text: text, duration: 10)
        #expect(text.substring(with: w[0].range) == "Stop")
        #expect(text.substring(with: w[2].range) == "on")
        // "Stop." (4 chars + sentence pause) outweighs "Go" (2 chars, no pause).
        #expect((w[0].end - w[0].start) > (w[1].end - w[1].start))
        // No pause is added after the last word.
        let plain = WordTiming.estimate(text: "ab cd" as NSString, duration: 4)
        let tail = WordTiming.estimate(text: "ab cd." as NSString, duration: 4)
        #expect(abs((plain[1].end - plain[1].start) - (tail[1].end - tail[1].start)) < 0.5)
    }

    @Test func emptyOrZeroDurationGivesNothing() {
        #expect(WordTiming.estimate(text: "" as NSString, duration: 3).isEmpty)
        #expect(WordTiming.estimate(text: "hi" as NSString, duration: 0).isEmpty)
    }

    @Test func serverScalarOffsetsMapToUTF16() {
        // The emoji is one scalar (Python counts 1) but two UTF-16 units.
        let text = "Hi \u{1F600} there friend"
        let words = WordTiming.fromServer([
            ("Hi", 0, 0.2, 0, 2),
            ("there", 0.4, 0.8, 5, 10),
            ("friend", 0.8, 1.2, 11, 17),
        ], in: text)
        let ns = text as NSString
        #expect(words.map { ns.substring(with: $0.range) } == ["Hi", "there", "friend"])
    }

    @Test func serverPunctuationIsLeftOutOfTheHighlight() {
        let words = WordTiming.fromServer([("there,", 0, 1, 6, 12)], in: "Hello there, you")
        #expect(("Hello there, you" as NSString).substring(with: words[0].range) == "there")
    }

    @Test func serverOffsetsOutOfRangeAreDroppedOrClamped() {
        let words = WordTiming.fromServer([
            ("ok", 0, 1, 0, 2), ("bad", 1, 2, 50, 53), ("neg", 2, 3, -1, 2), ("long", 3, 4, 3, 99),
        ], in: "ok yes")
        #expect(words.count == 2)
        #expect(NSMaxRange(words[1].range) == 6)
    }

    @Test func wordLookupFindsTheLastStartedWord() {
        let w = [TimedWord(start: 0, end: 1, range: NSRange(location: 0, length: 1)),
                 TimedWord(start: 1, end: 2, range: NSRange(location: 2, length: 1)),
                 TimedWord(start: 2, end: 3, range: NSRange(location: 4, length: 1))]
        #expect(WordTiming.index(at: -0.1, in: w) == nil)
        #expect(WordTiming.index(at: 0, in: w) == 0)
        #expect(WordTiming.index(at: 1.5, in: w) == 1)
        #expect(WordTiming.index(at: 99, in: w) == 2)
    }
}

// MARK: - Settings

final class FakeSecrets: SecretStore, @unchecked Sendable {
    var store: [String: String] = [:]
    func read(account: String) -> String? { store[account] }
    func write(_ secret: String, account: String) {
        let t = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { store[account] = nil } else { store[account] = t }
    }
}

func scratchDefaults() -> UserDefaults {
    let name = "readr.tests.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@Suite struct ProviderSettingsSnapshot {
    @Test func defaultsToAppleWithNoNetworkFields() {
        let s = ProviderSettings.current(defaults: scratchDefaults(), keychain: FakeSecrets())
        #expect(s.provider == .apple)
        #expect(s.apiKey.isEmpty)
    }

    @Test func eachProviderHasItsOwnPrefilledDefaults() {
        let d = scratchDefaults()
        d.set("openai", forKey: "speak.provider")
        var s = ProviderSettings.current(defaults: d, keychain: FakeSecrets())
        #expect(s.baseURL == "https://api.openai.com/v1")
        #expect(s.model == "gpt-4o-mini-tts")
        #expect(s.voice == "alloy")
        d.set("custom", forKey: "speak.provider")
        s = ProviderSettings.current(defaults: d, keychain: FakeSecrets())
        #expect(s.baseURL == "http://100.86.228.89:8765")
    }

    @Test func savedFieldsWinAndKeysStayOutOfUserDefaults() {
        let d = scratchDefaults()
        let keys = FakeSecrets()
        d.set("custom", forKey: "speak.provider")
        d.set("http://studio:9000", forKey: "speak.custom.baseURL")
        d.set("kokoro", forKey: "speak.custom.model")
        d.set("af_bella", forKey: "speak.custom.voice")
        keys.write("sk-secret", account: "custom")
        let s = ProviderSettings.current(defaults: d, keychain: keys)
        #expect(s == ProviderSettings(provider: .custom, baseURL: "http://studio:9000", apiKey: "sk-secret",
                                      model: "kokoro", voice: "af_bella", speed: s.speed))
        let all = d.dictionaryRepresentation().values.map { "\($0)" }
        #expect(!all.contains { $0.contains("sk-secret") })
    }

    @Test func blankFieldsFallBackToDefaults() {
        let d = scratchDefaults()
        d.set("openai", forKey: "speak.provider")
        d.set("   ", forKey: "speak.openai.model")
        #expect(ProviderSettings.current(defaults: d, keychain: FakeSecrets()).model == "gpt-4o-mini-tts")
    }

    @Test func endpointDoesNotDoubleV1() {
        #expect(TTSClient.endpoint("https://api.openai.com/v1", "audio/speech")?.absoluteString == "https://api.openai.com/v1/audio/speech")
        #expect(TTSClient.endpoint("http://h:8765", "audio/speech")?.absoluteString == "http://h:8765/v1/audio/speech")
        #expect(TTSClient.endpoint("http://h:8765/", "voices")?.absoluteString == "http://h:8765/v1/voices")
    }
}

// MARK: - Remote engine against a stub server

/// A URLProtocol that plays server: records requests and answers from a handler.
final class StubServer: URLProtocol, @unchecked Sendable {
    enum Reply { case reply(Int, Data), hang }
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest, Data) -> Reply)?
    nonisolated(unsafe) static var requests: [(path: String, body: Data)] = []
    nonisolated(unsafe) static var stopped = 0
    private static let lock = NSLock()

    static func reset(_ h: @escaping @Sendable (URLRequest, Data) -> Reply) {
        lock.withLock { handler = h; requests = []; stopped = 0 }
    }
    static var paths: [String] { lock.withLock { requests.map(\.path) } }
    static var stoppedCount: Int { lock.withLock { stopped } }

    static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubServer.self]
        return URLSession(configuration: c)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                body.append(buf, count: n)
            }
            stream.close()
        } else { body = request.httpBody ?? Data() }
        let path = request.url?.path ?? ""
        let h = Self.lock.withLock { () -> (@Sendable (URLRequest, Data) -> Reply)? in
            Self.requests.append((path, body)); return Self.handler
        }
        switch h?(request, body) ?? .reply(500, Data()) {
        case let .reply(code, data):
            let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .hang: break
        }
    }

    override func stopLoading() { Self.lock.withLock { Self.stopped += 1 } }
}

@MainActor
final class FakePlayer: ClipPlayer {
    var duration: TimeInterval
    var currentTime: TimeInterval = 0
    var isPlaying = false
    var played = false
    init(duration: TimeInterval = 3) { self.duration = duration }
    func play() { isPlaying = true; played = true }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
    func finish() { isPlaying = false; currentTime = duration }
}

@MainActor
func until(_ what: String = "", timeout: Double = 3, _ cond: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !cond() {
        if Date() > end { return false }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return true
}

@MainActor @Suite(.serialized) struct RemoteEngine {
    let wav = Data("RIFFstub-audio".utf8)

    final class Probe {
        var words: [NSRange] = []
        var phases: [SpeechPhase] = []
        var finished = 0
        var players: [FakePlayer] = []
    }

    func make(_ probe: Probe, base: String = "http://stub.test:8765", defaults: UserDefaults? = nil,
              duration: Double = 3) -> RemoteSpeechEngine {
        let d = defaults ?? scratchDefaults()
        let settings = ProviderSettings(provider: .custom, baseURL: base, apiKey: "", model: "tts-1",
                                        voice: "alloy", speed: 1)
        let e = RemoteSpeechEngine(
            settings: { settings },
            client: { TTSClient(session: StubServer.session(), support: TimestampSupport(defaults: d), timeout: 5) },
            makePlayer: { _ in let p = FakePlayer(duration: duration); probe.players.append(p); return p },
            tickInterval: 0.01)
        e.onWord = { probe.words.append($0) }
        e.onPhase = { probe.phases.append($0) }
        e.onFinished = { probe.finished += 1 }
        return e
    }

    nonisolated static func timestamped(_ input: String, words: [(String, Double, Double, Int, Int)]) -> Data {
        let ws = words.map { ["word": $0.0, "start": $0.1, "end": $0.2, "char_start": $0.3, "char_end": $0.4] as [String: Any] }
        let body: [String: Any] = ["audio_base64": Data("RIFFstub-audio".utf8).base64EncodedString(),
                                   "sample_rate": 24000, "words": ws]
        return try! JSONSerialization.data(withJSONObject: body)
    }

    @Test func usesServerTimingsAndRemembersSupport() async throws {
        let text = "Hello brave world." as NSString
        StubServer.reset { req, _ in
            req.url!.path.hasSuffix("speech_with_timestamps")
                ? .reply(200, Self.timestamped("Hello brave world.", words: [("Hello", 0, 1, 0, 5), ("brave", 1, 2, 6, 11), ("world", 2, 3, 12, 17)]))
                : .reply(500, Data())
        }
        let defaults = scratchDefaults()
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak(text, from: 0)
        #expect(await until { probe.players.first?.played == true })
        #expect(probe.phases.first == .generating(buffering: false))
        #expect(probe.phases.contains(.speaking))
        let p = probe.players[0]
        p.currentTime = 0.5
        #expect(await until { probe.words.count == 1 })
        p.currentTime = 1.5
        #expect(await until { probe.words.count == 2 })
        p.currentTime = 2.5
        #expect(await until { probe.words.count == 3 })
        #expect(probe.words.map { text.substring(with: $0) } == ["Hello", "brave", "world"])
        p.finish()
        #expect(await until { probe.finished == 1 })
        #expect(TimestampSupport(defaults: defaults).get("http://stub.test:8765") == true)
    }

    @Test func fallsBackToEstimatedTimingsWhenTimestampsAre404() async throws {
        let text = "One two three four." as NSString
        StubServer.reset { req, body in
            req.url!.path.hasSuffix("speech_with_timestamps") ? .reply(404, Data()) : .reply(200, Data("RIFFstub-audio".utf8))
        }
        let defaults = scratchDefaults()
        let probe = Probe()
        let e = make(probe, defaults: defaults, duration: 4)
        e.speak(text, from: 0)
        #expect(await until { probe.players.first?.played == true })
        #expect(StubServer.paths == ["/v1/audio/speech_with_timestamps", "/v1/audio/speech"])
        #expect(TimestampSupport(defaults: defaults).get("http://stub.test:8765") == false)
        probe.players[0].currentTime = 3.9
        #expect(await until { probe.words.last.map { text.substring(with: $0) } == "four" })

        // The second read skips the probe.
        probe.players[0].finish()
        #expect(await until { probe.finished == 1 })
        e.speak(text, from: 0)
        #expect(await until { probe.players.count == 2 })
        #expect(StubServer.paths.suffix(1) == ["/v1/audio/speech"])
        #expect(StubServer.paths.filter { $0.hasSuffix("timestamps") }.count == 1)
    }

    @Test func requestBodyCarriesModelVoiceSpeedAndWav() async throws {
        StubServer.reset { _, _ in .reply(404, Data()) }
        let probe = Probe()
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        let e = make(probe, defaults: defaults)
        StubServer.reset { _, _ in .reply(200, Data("RIFFstub-audio".utf8)) }
        e.speak("Say this." as NSString, from: 0)
        #expect(await until { probe.players.first?.played == true })
        let body = try #require(try JSONSerialization.jsonObject(with: StubServer.requests[0].body) as? [String: Any])
        #expect(body["model"] as? String == "tts-1")
        #expect(body["voice"] as? String == "alloy")
        #expect(body["input"] as? String == "Say this.")
        #expect(body["response_format"] as? String == "wav")
        #expect(body["speed"] as? Double == 1)
    }

    @Test func fetchesTheNextChunkWhileTheFirstPlaysAndShowsBufferingWhenLate() async throws {
        let text = (String(repeating: "A sentence that is long enough to count for a chunk of its own here. ", count: 12)) as NSString
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        let hold = NSLock()
        nonisolated(unsafe) var released = false
        StubServer.reset { _, body in
            // Chunk 0 answers at once; later chunks hang until released.
            let input = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["input"] as? String ?? ""
            _ = input
            return StubServer.paths.count <= 1 ? .reply(200, Data("RIFFstub-audio".utf8)) : (hold.withLock { released } ? .reply(200, Data("RIFFstub-audio".utf8)) : .hang)
        }
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak(text, from: 0)
        #expect(await until { probe.players.count == 1 })
        // Chunk 1 is requested as chunk 0 starts, not before and not all at once.
        #expect(await until { StubServer.paths.count == 2 })
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(StubServer.paths.count == 2)
        // Chunk 0 ends before chunk 1 is ready: buffering.
        probe.players[0].finish()
        #expect(await until { probe.phases.last == .generating(buffering: true) })
        #expect(probe.finished == 0)
        e.stop()
        #expect(await until { StubServer.stoppedCount >= 1 })
    }

    @Test func playsChunksBackToBackAndFinishesOnce() async throws {
        let text = (String(repeating: "Another sentence that is long enough to fill a chunk nicely. ", count: 10)) as NSString
        let chunkCount = TextChunker.chunks(in: text).count
        #expect(chunkCount >= 2)
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        StubServer.reset { _, _ in .reply(200, Data("RIFFstub-audio".utf8)) }
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak(text, from: 0)
        for i in 0..<chunkCount {
            #expect(await until { probe.players.count > i })
            probe.players[i].finish()
        }
        #expect(await until { probe.finished == 1 })
        try await Task.sleep(nanoseconds: 80_000_000)
        #expect(probe.finished == 1)
        // Highlights stay inside the full text and move forward.
        #expect(probe.words.allSatisfy { NSMaxRange($0) <= text.length })
        #expect(zip(probe.words, probe.words.dropFirst()).allSatisfy { $0.location <= $1.location })
    }

    @Test func unauthorizedEndsTheReadWithAOneLineMessage() async throws {
        StubServer.reset { _, _ in .reply(401, Data()) }
        let probe = Probe()
        let e = make(probe)
        e.speak("Hello there." as NSString, from: 0)
        #expect(await until { probe.phases.contains { if case .failed = $0 { true } else { false } } })
        #expect(probe.phases.last == .failed(TTSError.unauthorized.message))
        #expect(!TTSError.unauthorized.message.contains("\n"))
        #expect(probe.players.isEmpty)
        #expect(probe.finished == 0)
    }

    @Test func serverErrorAndUnreachableMessages() async throws {
        StubServer.reset { _, _ in .reply(503, Data()) }
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak("Hello there." as NSString, from: 0)
        #expect(await until { probe.phases.last == .failed(TTSError.http(503).message) })
        #expect(TTSError.unreachable("h").message.contains("h"))
    }

    @Test func stopCancelsInFlightRequestsAndSilencesCallbacks() async throws {
        StubServer.reset { _, _ in .hang }
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak("Hello there." as NSString, from: 0)
        #expect(await until { StubServer.paths.count == 1 })
        e.stop()
        #expect(await until { StubServer.stoppedCount == 1 })
        try await Task.sleep(nanoseconds: 80_000_000)
        #expect(probe.finished == 0 && probe.players.isEmpty)
    }

    @Test func aNewSpeakCancelsTheOldRead() async throws {
        StubServer.reset { _, _ in .hang }
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak("First read." as NSString, from: 0)
        #expect(await until { StubServer.paths.count == 1 })
        e.speak("Second read." as NSString, from: 0)       // a click-to-jump
        #expect(await until { StubServer.stoppedCount == 1 })
        #expect(await until { StubServer.paths.count == 2 })
    }

    @Test func pausedWhileWaitingDoesNotPlayUntilResumed() async throws {
        let gate = NSLock()
        nonisolated(unsafe) var open = false
        let defaults = scratchDefaults()
        TimestampSupport(defaults: defaults).set("http://stub.test:8765", false)
        StubServer.reset { _, _ in gate.withLock { open } ? .reply(200, Data("RIFFstub-audio".utf8)) : .hang }
        let probe = Probe()
        let e = make(probe, defaults: defaults)
        e.speak("Hello there." as NSString, from: 0)
        #expect(await until { StubServer.paths.count == 1 })
        e.pause()
        #expect(probe.phases.last == .paused)
        e.resume()
        #expect(probe.phases.last == .generating(buffering: false))
        e.stop()
    }

    @Test func timestampBodyWithRawPCMIsWrappedAsWav() {
        let pcm = Data(repeating: 0, count: 100)
        let body: [String: Any] = ["audio_base64": pcm.base64EncodedString(), "sample_rate": 22050, "words": []]
        let clip = TTSClient.decodeTimestamped(try! JSONSerialization.data(withJSONObject: body), input: "hi")
        #expect(clip?.audio.starts(with: Data("RIFF".utf8)) == true)
        #expect(clip?.audio.count == 144)
        #expect(clip?.words == nil)
    }
}
