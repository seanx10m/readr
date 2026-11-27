import Foundation

/// One synthesized chunk: audio plus, when the server supplied them, word timings.
struct TTSClip {
    var audio: Data                 // a WAV file
    var words: [TimedWord]?         // UTF-16 ranges into the input text; nil means estimate
}

enum TTSError: Error, Equatable {
    case unreachable(String)
    case timedOut
    case unauthorized
    case http(Int)
    case badResponse

    /// A one-line message for the panel.
    var message: String {
        switch self {
        case let .unreachable(host): return "Can't reach the voice server\(host.isEmpty ? "" : " (\(host))")"
        case .timedOut: return "The voice server took too long to answer"
        case .unauthorized: return "The voice server rejected the API key"
        case let .http(code): return "The voice server returned an error (\(code))"
        case .badResponse: return "The voice server sent audio Readr can't play"
        }
    }
}

/// Remembers, per base URL, whether the server answers `speech_with_timestamps`.
struct TimestampSupport {
    var defaults: UserDefaults = .standard

    func get(_ base: String) -> Bool? {
        (defaults.dictionary(forKey: SpeakSettings.timestampSupportKey) as? [String: Bool])?[base]
    }
    func set(_ base: String, _ supported: Bool) {
        var d = (defaults.dictionary(forKey: SpeakSettings.timestampSupportKey) as? [String: Bool]) ?? [:]
        d[base] = supported
        defaults.set(d, forKey: SpeakSettings.timestampSupportKey)
    }
}

/// A voice a server offers.
struct ServerVoice: Equatable, Identifiable {
    var id: String
    var ready: Bool
}

/// Talks to an OpenAI-compatible speech server. Stateless apart from the support cache,
/// so many requests can be in flight at once.
struct TTSClient {
    var session: URLSession = .shared
    var support = TimestampSupport()
    var timeout: TimeInterval = 240    // a local model can be slow: ~54 s per 13 s of audio when the Studio is busy

    /// `{base}/v1/<path>`, without doubling `/v1` when the base already ends with it
    /// (OpenAI's is `https://api.openai.com/v1`).
    static func endpoint(_ base: String, _ path: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        if !b.hasSuffix("/v1") { b += "/v1" }
        return URL(string: b + "/" + path)
    }

    /// Cache key: the base URL without a trailing slash.
    static func cacheKey(_ base: String) -> String {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    func synthesize(_ input: String, settings s: ProviderSettings) async throws -> TTSClip {
        let key = Self.cacheKey(s.baseURL)
        if support.get(key) != false, let url = Self.endpoint(s.baseURL, "audio/speech_with_timestamps") {
            switch try await post(url, input, s, allowUnsupported: true) {
            case let .some((data, _)):
                support.set(key, true)
                if let clip = Self.decodeTimestamped(data, input: input) { return clip }
                // A 200 we can't read: treat the endpoint as unsupported and use plain audio.
                support.set(key, false)
            case .none:
                support.set(key, false)
            }
        }
        guard let url = Self.endpoint(s.baseURL, "audio/speech") else { throw TTSError.unreachable("") }
        guard let (data, _) = try await post(url, input, s, allowUnsupported: false) else { throw TTSError.badResponse }
        guard !data.isEmpty else { throw TTSError.badResponse }
        return TTSClip(audio: data, words: nil)
    }

    /// POSTs the speech body. With `allowUnsupported`, a 404 or 405 returns nil instead of throwing.
    private func post(_ url: URL, _ input: String, _ s: ProviderSettings,
                      allowUnsupported: Bool) async throws -> (Data, HTTPURLResponse)? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !s.apiKey.isEmpty { req.setValue("Bearer \(s.apiKey)", forHTTPHeaderField: "Authorization") }
        let body: [String: Any] = ["model": s.model, "input": input, "voice": s.voice,
                                   "speed": s.speed, "response_format": "wav"]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TTSError.badResponse }
            switch http.statusCode {
            case 200..<300: return (data, http)
            case 401, 403: throw TTSError.unauthorized
            case 404, 405 where allowUnsupported: return nil
            default: throw TTSError.http(http.statusCode)
            }
        } catch let e as TTSError {
            throw e
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw TTSError.timedOut
            default: throw TTSError.unreachable(url.host ?? "")
            }
        }
    }

    // MARK: Timestamped responses

    private struct TimestampedBody: Decodable {
        struct W: Decodable {
            var word: String
            var start: Double
            var end: Double
            var char_start: Int?
            var char_end: Int?
        }
        var audio_base64: String
        var sample_rate: Int?
        var words: [W]?
    }

    static func decodeTimestamped(_ data: Data, input: String) -> TTSClip? {
        guard let body = try? JSONDecoder().decode(TimestampedBody.self, from: data),
              let raw = Data(base64Encoded: body.audio_base64), !raw.isEmpty else { return nil }
        let wav = raw.starts(with: Data("RIFF".utf8)) ? raw : wavWrapping(pcm16: raw, sampleRate: body.sample_rate ?? 24_000)
        var words: [TimedWord]?
        if let ws = body.words, !ws.isEmpty, ws.allSatisfy({ $0.char_start != nil && $0.char_end != nil }) {
            let mapped = WordTiming.fromServer(ws.map { ($0.word, $0.start, $0.end, $0.char_start!, $0.char_end!) }, in: input)
            words = mapped.isEmpty ? nil : mapped
        }
        return TTSClip(audio: wav, words: words)
    }

    /// A 16-bit mono WAV around raw samples.
    static func wavWrapping(pcm16 pcm: Data, sampleRate: Int) -> Data {
        func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        var d = Data("RIFF".utf8)
        d += le32(36 + pcm.count)
        d += Data("WAVEfmt ".utf8)
        d += le32(16) + le16(1) + le16(1) + le32(sampleRate) + le32(sampleRate * 2) + le16(2) + le16(16)
        d += Data("data".utf8) + le32(pcm.count) + pcm
        return d
    }

    // MARK: Voices

    /// `GET {base}/v1/voices` -> `{"voices":[{"id","ready"}]}`. Empty when the server has no such endpoint.
    func voices(settings s: ProviderSettings) async -> [ServerVoice] {
        guard let url = Self.endpoint(s.baseURL, "voices") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        if !s.apiKey.isEmpty { req.setValue("Bearer \(s.apiKey)", forHTTPHeaderField: "Authorization") }
        struct Body: Decodable {
            struct V: Decodable { var id: String; var ready: Bool? }
            var voices: [V]
        }
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(Body.self, from: data) else { return [] }
        return body.voices.map { ServerVoice(id: $0.id, ready: $0.ready ?? true) }
    }
}
