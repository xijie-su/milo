import AVFoundation
import FreefallCore
import Foundation

/// Spoken replies: every `say` line is spoken as it arrives.
///
/// The default engine is the on-device voice (AVSpeechSynthesizer): no key,
/// no network. The optional cloud voice uses the OpenAI key the app already
/// keeps for the brain, streams PCM and starts playing on the first chunk.
/// It is off by default and falls back to the on-device voice without a key.
/// `stop()` silences either engine at once (talk shortcut, Esc).
public protocol SpeechEngine: AnyObject {
    var name: String { get }
    /// Queue one line; lines play in order.
    func speak(_ text: String)
    /// Stop now and drop everything queued.
    func stop()
    /// A reply is coming soon: a server that puts its model away when it rests may fetch it now.
    func warm()
}

public extension SpeechEngine {
    func warm() {}
}

/// Local change: the address of a speech server the user runs (or pays for), in the format of OpenAI's `/v1/audio/speech`.
/// Empty: the one Milo looks for on this Mac (LocalVoice).
public struct VoiceServer: Codable, Equatable, Sendable {
    public var url = "", model = ""
    /// Samples a second of its raw audio. OpenAI's own servers send 24 000.
    public var rate = 24_000
    public init(url: String = "", model: String = "", rate: Int = 24_000) { (self.url, self.model, self.rate) = (url, model, rate) }

    /// `http://127.0.0.1:19129`, `…/v1` and the whole address all mean the same server.
    var endpoint: URL? {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("http://") || s.hasPrefix("https://"), !model.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        while s.hasSuffix("/") { s.removeLast() }
        if !s.hasSuffix("/audio/speech") { s += (s.hasSuffix("/v1") ? "" : "/v1") + "/audio/speech" }
        guard let u = URL(string: s), let host = u.host, !host.isEmpty else { return nil }
        // Unencrypted only as far as this Mac: what is read aloud can be private.
        return u.scheme == "https" || ["127.0.0.1", "localhost", "::1"].contains(host) ? u : nil
    }
}

/// What the user picked in Settings > Voice.
public struct SpeechSettings: Equatable, Sendable {
    public enum Engine: String, CaseIterable, Sendable {
        case system  // on-device, default
        case local   // local change: the user's own speech server (LocalVoice)
        case openai  // cloud, optional
        case member  // local change: OpenAI's voices through the user's ChatGPT plan, no key (MemberVoice)
    }

    /// Spoken replies are opt-in: off unless the user turned them on.
    public var enabled = false
    public var engine: Engine = .system
    /// On-device: an AVSpeechSynthesisVoice identifier (nil = the system
    /// voice for the user's language). Cloud: an OpenAI voice name.
    public var voice: String?
    /// 0...1, 0.5 is normal speed.
    public var rate: Double = 0.5
    public var server = VoiceServer()

    public init(enabled: Bool = false, engine: Engine = .system, voice: String? = nil, rate: Double = 0.5, server: VoiceServer = VoiceServer()) {
        self.server = server
        self.enabled = enabled
        self.engine = engine
        self.voice = voice
        self.rate = rate
    }

    /// Local change: voices of the user's own speech server, first = default.
    public static let localVoices = [
        (id: "calm", name: L("沉稳男声")), (id: "deep", name: L("低沉磁性男声")), (id: "warm", name: L("温暖男声")),
        (id: "young", name: L("年轻男声")), (id: "anchor", name: L("播音男声")), (id: "story", name: L("说书大叔")),
        (id: "butler", name: L("儒雅管家")), (id: "bright", name: L("清爽女声")), (id: "gentle", name: L("温柔女声")),
    ]

    /// OpenAI's own voices for a ChatGPT plan, men first.
    public static let memberVoices = [
        (id: "cove", name: L("Cove（男声）")), (id: "ember", name: L("Ember（男声）")), (id: "arbor", name: L("Arbor（男声）")),
        (id: "spruce", name: L("Spruce（男声）")), (id: "breeze", name: L("Breeze（中音）")), (id: "vale", name: L("Vale（中音）")),
        (id: "juniper", name: L("Juniper（女声）")), (id: "sol", name: L("Sol（女声）")), (id: "maple", name: L("Maple（女声）")),
    ]

    static let womenVoices: Set = ["bright", "gentle", "juniper", "sol", "maple"]

    /// 听懂“换个声音”“换成年轻男声”“你有几个声音”。返回要换成的声音（只是问就是 nil）和回话。
    public static func localVoice(asked text: String, current: String, member: Bool = false) -> (id: String?, reply: String) {
        let voices = member ? memberVoices : localVoices
        let words: [(String, [String])] = member ? memberVoices.map { ($0.id, [$0.id]) } : [
            ("calm", ["沉稳", "稳重", "calm", "落ち着", "차분", "tranquil", "calme", "ruhig", "спокойн"]),
            ("deep", ["低沉", "磁性", "低音", "deep", "低い", "낮은", "grave", "tief", "низк"]),
            ("warm", ["温暖", "温和", "亲切", "warm", "温か", "あたたか", "따뜻", "cálid", "chaleureu", "тёпл", "тепл"]),
            ("young", ["年轻", "小伙", "阳光", "young", "若い", "젊은", "joven", "jeune", "jung", "молод"]),
            ("anchor", ["播音", "新闻", "主播", "主持", "news", "announcer", "アナウンサー", "ニュース", "아나운서", "locutor", "présentateur", "sprecher", "диктор"]),
            ("story", ["说书", "大叔", "沙哑", "讲故事", "story", "語り", "이야기", "narrador", "conteur", "erzähl", "рассказ"]),
            ("butler", ["管家", "儒雅", "斯文", "butler", "執事", "집사", "mayordomo", "majordome", "дворец"]),
            ("bright", ["清爽", "清亮", "bright", "明るい", "밝은", "alegre", "claire", "hell", "звонк"]),
            ("gentle", ["温柔", "gentle", "soft", "優しい", "やさしい", "부드러운", "suave", "douce", "sanft", "нежн", "мягк"]),
        ]
        let said = text.lowercased()
        func has(_ ws: [String]) -> Bool { ws.contains { said.contains($0) } }
        func pick(_ id: String) -> (id: String?, reply: String) {
            (id, L("好，换成\(voices.first { $0.id == id }?.name ?? "")了，你听听怎么样？"))
        }
        if let named = words.first(where: { has($0.1) }) { return pick(named.0) }
        let men = voices.filter { !womenVoices.contains($0.id) }, women = voices.filter { womenVoices.contains($0.id) }
        if has(["几个", "几种", "哪些", "哪几", "多少", "how many", "which", "what voices", "いくつ", "何種類", "どんな", "몇", "어떤", "cuánt", "cuál", "combien", "quelles", "wie viele", "welche", "сколько", "какие"]) {
            let comma = L("、")
            return (nil, L("我有\(men.count)个男声：\(men.map(\.name).joined(separator: comma))。还有女声：\(women.map(\.name).joined(separator: comma))。想换就说，换成年轻男声。"))
        }
        // 没点名：换下一个；说了男声、女声就在那几个里换。先认女，因为 female 里有 male、woman 里有 man。
        let wantsWomen = has(["女", "여자", "여성", "woman", "female", "mujer", "femenin", "femme", "féminin", "frau", "weiblich", "женск"])
        let wantsMen = !wantsWomen && has(["男", "남자", "남성", "man", "male", "hombre", "masculin", "homme", "männ", "мужск"])
        let ids = (wantsWomen ? women : wantsMen ? men : voices).map(\.id)
        let at = ids.firstIndex(of: current).map { ($0 + 1) % ids.count } ?? 0
        return pick(ids[at])
    }

    public static let cloudVoices = ["alloy", "ash", "coral", "echo", "fable", "nova", "onyx", "sage", "shimmer"]
}

public enum Speech {
    /// The engine for these settings, or nil when voice is off. The cloud
    /// voice needs an OpenAI key; without one the on-device voice speaks.
    public static func make(_ s: SpeechSettings, openAIKey: () -> String?) -> SpeechEngine? {
        guard s.enabled else { return nil }
        let local = SystemSpeech(voice: s.engine == .system ? s.voice : nil, rate: s.rate)
        if s.engine == .member {
            let voice = s.voice.flatMap { v in SpeechSettings.memberVoices.first { $0.id == v }?.id } ?? SpeechSettings.memberVoices[0].id
            // The user's own speech server, when there is one, is nearer to it than the Mac's voice.
            let own = OpenAISpeech(key: "", voice: SpeechSettings.womenVoices.contains(voice) ? "gentle" : SpeechSettings.localVoices[0].id,
                                   sink: VoicePlayer(sampleRate: LocalVoice.sampleRate), fallback: local, server: LocalVoice.server)
            return OpenAISpeech(key: "", voice: voice, sink: VoicePlayer(sampleRate: MemberVoice.server.sampleRate), fallback: own,
                                server: MemberVoice.server, fetch: MemberVoice.fetch)
        }
        if s.engine == .local {
            let voice = s.voice.flatMap { v in SpeechSettings.localVoices.first { $0.id == v }?.id } ?? SpeechSettings.localVoices[0].id
            let usual = OpenAISpeech(key: "", voice: voice, sink: VoicePlayer(sampleRate: LocalVoice.sampleRate), fallback: local,
                                     server: LocalVoice.server)
            guard let own = s.server.endpoint else { return usual }
            // A big voice may still be loading: the usual one reads until it is there.
            return OpenAISpeech(key: "", voice: voice, sink: VoicePlayer(sampleRate: Double(s.server.rate)), fallback: usual,
                                server: .init(url: own, model: s.server.model, sampleRate: Double(s.server.rate), timeout: 3, events: true))
        }
        if s.engine == .openai, let key = openAIKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            let voice = s.voice.flatMap { SpeechSettings.cloudVoices.contains($0) ? $0 : nil } ?? "alloy"
            return OpenAISpeech(key: key, voice: voice, rate: s.rate, fallback: local)
        }
        return local
    }
}

/// Local change: while this Mac reads a reply aloud. Hands-free voice on this
/// Mac keeps the microphone open and has no echo cancellation, so without this
/// it would take its own voice for a request. The microphone's thread reads it
/// while the main thread and the speech callbacks write: one lock.
public final class SelfTalk: @unchecked Sendable {
    public static let shared = SelfTalk()
    /// The room and the speaker's buffer ring on for a moment.
    static let tail = 0.35
    private let lock = NSLock()
    private var lines: [ObjectIdentifier: Date] = [:]  // line -> when it counts as over even without a callback
    private var quietUntil = Date.distantPast

    func begin(_ id: ObjectIdentifier, characters: Int, now: Date = Date()) {
        lock.withLock { lines[id] = now.addingTimeInterval(4 + Double(characters) * 0.6) }
    }

    func end(_ id: ObjectIdentifier, now: Date = Date()) {
        lock.withLock { if lines.removeValue(forKey: id) != nil { quietUntil = now.addingTimeInterval(Self.tail) } }
    }

    /// Streamed audio handed to the player: heard until `end`.
    func hold(until end: Date) {
        lock.withLock { quietUntil = max(quietUntil, end.addingTimeInterval(Self.tail)) }
    }

    /// The player was silenced: only the room's tail is left.
    func release(now: Date = Date()) {
        lock.withLock { quietUntil = min(quietUntil, now.addingTimeInterval(Self.tail)) }
    }

    public func isOn(now: Date = Date()) -> Bool {
        lock.withLock {
            lines = lines.filter { $0.value > now }
            return !lines.isEmpty || now < quietUntil
        }
    }
}

// MARK: - On-device

public final class SystemSpeech: NSObject, SpeechEngine, AVSpeechSynthesizerDelegate {
    public let name = "system"
    let synth = AVSpeechSynthesizer()
    let voice: AVSpeechSynthesisVoice?
    let rate: Float

    public init(voice: String? = nil, rate: Double = 0.5) {
        self.voice = voice.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? Self.bestVoice()
        // AVSpeechUtterance's own scale: 0...1, default 0.5.
        let lo = Double(AVSpeechUtteranceMinimumSpeechRate), hi = Double(AVSpeechUtteranceMaximumSpeechRate)
        self.rate = Float(lo + (hi - lo) * min(1, max(0, rate)))
        super.init()
        synth.delegate = self
    }

    /// Local change: with no voice picked, the best installed voice for the
    /// user's first language. The system's own choice can be an English voice
    /// (or the lowest quality one) for Chinese text.
    static func bestVoice(_ preferred: [String] = Locale.preferredLanguages,
                          installed: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechSynthesisVoice? {
        guard let first = preferred.first, first.hasPrefix("zh") else { return nil }
        let language = first.hasPrefix("zh-Hant") ? "zh-TW" : "zh-CN"
        let own = installed.filter { $0.language == language && !$0.identifier.contains("eloquence") }
        return own.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }

    /// The utterance `speak` plays for a line; nil for a blank one.
    public func utterance(_ text: String) -> AVSpeechUtterance? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let u = AVSpeechUtterance(string: t)
        u.voice = voice
        u.rate = rate
        u.volume = OwnVolume.gain
        return u
    }

    public func speak(_ text: String) {
        guard let u = utterance(text) else { return }
        SelfTalk.shared.begin(ObjectIdentifier(u), characters: u.speechString.count)
        lock.withLock { mine[ObjectIdentifier(u)] = u }
        synth.speak(u)  // queued after anything still speaking
    }

    /// Lines handed to the synthesizer and not over yet (kept alive, so their identity stays unique).
    private var mine: [ObjectIdentifier: AVSpeechUtterance] = [:]
    private let lock = NSLock()

    private func over(_ id: ObjectIdentifier) {
        SelfTalk.shared.end(id)
        lock.withLock { _ = mine.removeValue(forKey: id) }
    }

    public func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { over(ObjectIdentifier(u)) }
    public func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { over(ObjectIdentifier(u)) }

    deinit { for id in mine.keys { SelfTalk.shared.end(id) } }

    public func stop() {
        synth.stopSpeaking(at: .immediate)
        for id in lock.withLock({ Array(mine.keys) }) { over(id) }  // queued lines get no callback
    }

    /// Installed voices for the Settings picker: (identifier, "Name (language)").
    public static var voices: [(id: String, name: String)] {
        AVSpeechSynthesisVoice.speechVoices()
            .sorted { ($0.language, $0.name) < ($1.language, $1.name) }
            .map { ($0.identifier, "\($0.name) (\($0.language))") }
    }
}

// MARK: - Cloud (OpenAI), streamed

/// Where streamed PCM16 24 kHz mono audio goes. `VoicePlayer` plays it.
public protocol PCMSink: AnyObject {
    func play(_ pcm: Data)
    func flush()
}

extension VoicePlayer: PCMSink {}

/// Local change: the user's own speech server (VoxCPM2 on the home GPU, same
/// request format as OpenAI's), reached through an SSH tunnel on this Mac.
/// Nothing goes to the internet; without it the on-device voice speaks.
public enum LocalVoice {
    public static let sampleRate = 48_000.0
    static let server = OpenAISpeech.Server(url: URL(string: "http://127.0.0.1:8179/v1/audio/speech")!, model: "voxcpm2",
                                            sampleRate: sampleRate, timeout: 6)
}

public final class OpenAISpeech: SpeechEngine {
    /// Where the lines go and what comes back.
    public struct Server: Sendable {
        var url: URL, model: String, sampleRate: Double, timeout: TimeInterval
        /// Ask for server-sent events: the audio in pieces as it is made, and at the end how many tokens it took.
        var events = false
        public static let openAI = Server(url: OpenAISpeech.endpoint, model: OpenAISpeech.model, sampleRate: 24_000, timeout: 20)
    }

    public let name = "openai"
    public static let endpoint = URL(string: "https://api.openai.com/v1/audio/speech")!
    public static let model = "gpt-4o-mini-tts"
    /// 100 ms of PCM16 at 24 kHz: the first chunk played, and each after it.
    static let chunkBytes = 4_800

    /// Bytes of the response body as they arrive; throws on a non-2xx status.
    public typealias Fetch = (URLRequest) -> AsyncThrowingStream<Data, Error>

    let key: String
    let voice: String
    let speed: Double
    let sink: PCMSink
    let fetch: Fetch
    let fallback: SpeechEngine?
    let server: Server
    /// When the audio handed to the player so far is over.
    private var heardUntil = Date.distantPast
    /// Until about then the fallback voice reads; a call that is ready meanwhile must not talk over it.
    private var fallbackUntil = Date.distantPast
    /// Plain-words errors (never the key), for the client log.
    public var onError: ((String) -> Void)?
    /// Model, tokens read and written, seconds until the first sound and until all of it was there.
    public var onUsage: ((String, Int, Int, TimeInterval, TimeInterval) -> Void)? = TokenBook.countVoice

    /// Local change: one short word nobody hears, at most every 90 seconds.
    public func warm() {
        guard server.events, lock.withLock({ () -> Bool in
            guard queue.isEmpty, worker == nil, Date().timeIntervalSince(warmed) > 90 else { return false }
            warmed = Date()
            return true
        }) else { return }
        var r = request(for: "嗯。")
        r.timeoutInterval = 60
        let pieces = fetch(r)
        Task { do { for try await _ in pieces {} } catch {} }
    }

    private var warmed = Date.distantPast
    private let lock = NSLock()
    private var queue: [String] = []
    private var worker: Task<Void, Never>?
    private var generation = 0

    public init(key: String, voice: String = "alloy", rate: Double = 0.5, sink: PCMSink = VoicePlayer(),
                fallback: SpeechEngine? = nil, server: Server = .openAI, fetch: @escaping Fetch = OpenAISpeech.urlSessionFetch) {
        self.server = server
        self.key = key
        self.voice = voice
        // 0.5 -> 1x; 0 -> 0.5x; 1 -> 2x (the API takes 0.25...4).
        self.speed = pow(2, (min(1, max(0, rate)) - 0.5) * 2)
        self.sink = sink
        self.fallback = fallback
        self.fetch = fetch
    }

    public func request(for text: String) -> URLRequest {
        var r = URLRequest(url: server.url)
        r.httpMethod = "POST"
        r.timeoutInterval = server.timeout
        if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": server.model, "input": text, "voice": voice, "response_format": "pcm",
                                   "speed": (speed * 100).rounded() / 100]
        if server.events { body["stream_format"] = "sse" }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    public func speak(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        lock.lock()
        queue.append(String(t.prefix(4_000)))
        let start = worker == nil
        let gen = generation
        if start { worker = Task { [weak self] in await self?.drain(gen) } }
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        generation += 1
        queue.removeAll()
        worker?.cancel()
        worker = nil
        lock.unlock()
        sink.flush()
        fallback?.stop()
        lock.withLock { (heardUntil, fallbackUntil) = (.distantPast, .distantPast) }
        SelfTalk.shared.release()
    }

    /// Play a piece, and keep hands-free voice from hearing it.
    private func play(_ pcm: Data) {
        sink.play(pcm)
        let end = lock.withLock { () -> Date in
            heardUntil = max(heardUntil, Date()).addingTimeInterval(Double(pcm.count / 2) / server.sampleRate)
            return heardUntil
        }
        SelfTalk.shared.hold(until: end)
    }

    func next(_ gen: Int) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard gen == generation, !queue.isEmpty else {
            if gen == generation { worker = nil }
            return nil
        }
        return queue.removeFirst()
    }

    func current(_ gen: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return gen == generation && !Task.isCancelled
    }

    /// One line at a time; each line's audio is scheduled while it streams,
    /// so the player starts on the first chunk and lines stay in order.
    func drain(_ gen: Int) async {
        while let text = next(gen) {
            if lock.withLock({ Date() < fallbackUntil }) { fallBack(text); continue }
            var pending = Data()
            var played = false
            var events = SpeechEvents()
            let asked = Date()
            var first: TimeInterval?
            do {
                for try await bytes in fetch(request(for: text)) {
                    guard current(gen) else { return }
                    pending.append(server.events ? events.audio(in: bytes) : bytes)
                    if first == nil, !pending.isEmpty { first = Date().timeIntervalSince(asked) }
                    while pending.count >= Self.chunkBytes {
                        play(pending.prefix(Self.chunkBytes))
                        pending.removeFirst(Self.chunkBytes)
                        played = true
                    }
                }
                guard current(gen) else { return }
                let even = pending.count - pending.count % 2
                if even > 0 { play(pending.prefix(even)); played = true }
                if let u = events.usage { onUsage?(server.model, u.input, u.output, first ?? 0, Date().timeIntervalSince(asked)) }
                if server.events, !played { throw FetchError.status(204) }
            } catch {
                guard current(gen) else { return }
                onError?("\(server.url.host == "127.0.0.1" ? "local" : server.url.scheme == "codex" ? "ChatGPT plan" : "cloud") voice failed: \(Self.describe(error)); using the on-device voice")
                if !played { fallBack(text) }
            }
        }
    }

    private func fallBack(_ text: String) {
        fallback?.speak(text)
        guard server.url.scheme == "codex" else { return }
        lock.withLock { fallbackUntil = max(fallbackUntil, Date()).addingTimeInterval(1 + Double(text.count) * 0.25) }
    }

    public enum FetchError: Error, Equatable { case status(Int) }

    static func describe(_ error: Error) -> String {
        if case FetchError.status(let code) = error { return "HTTP \(code)" }
        if let e = error as? MemberVoice.Failure { return "\(e)" }
        return (error as? URLError).map { "network error \($0.code.rawValue)" } ?? "error"
    }

    /// This Mac's own ports never go through a system proxy.
    private static let direct: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c)
    }()

    /// URLSession streaming: yields the body in pieces as they arrive.
    public static func urlSessionFetch(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = request.url?.host == "127.0.0.1" ? direct : URLSession.shared
                    let (bytes, response) = try await session.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        throw FetchError.status(http.statusCode)
                    }
                    let events = response.mimeType == "text/event-stream"  // an event is over at its line's end: no waiting for more
                    var buf = Data()
                    buf.reserveCapacity(chunkBytes)
                    for try await b in bytes {
                        buf.append(b)
                        if buf.count >= chunkBytes || events && b == 10 {
                            continuation.yield(buf)
                            buf = Data()
                            buf.reserveCapacity(chunkBytes)
                        }
                    }
                    if !buf.isEmpty { continuation.yield(buf) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// The events of a speech server: `speech.audio.delta` carries audio, `speech.audio.done` the tokens. A server that does not
/// know them answers with plain audio, which passes through.
struct SpeechEvents {
    private var line = Data()
    private var plain: Bool?
    private(set) var usage: (input: Int, output: Int)?

    mutating func audio(in bytes: Data) -> Data {
        if plain == nil {
            line.append(bytes)
            guard line.count >= 6 else { return Data() }
            plain = !(line.starts(with: Data("data:".utf8)) || line.starts(with: Data("event:".utf8)) || line.starts(with: Data(":".utf8)))
            let all = line
            line = Data()
            return audio(in: all)
        }
        if plain == true { return bytes }
        line.append(bytes)
        var out = Data()
        while let end = line.firstIndex(of: 10) {
            let l = line[line.startIndex..<end]
            line = Data(line[line.index(after: end)...])
            guard l.starts(with: Data("data:".utf8)), let o = try? JSONSerialization.jsonObject(with: l.dropFirst(5)) as? [String: Any] else { continue }
            if let a = o["audio"] as? String, let d = Data(base64Encoded: a) { out.append(d) }
            if let u = o["usage"] as? [String: Any] { usage = (u["input_tokens"] as? Int ?? 0, u["output_tokens"] as? Int ?? 0) }
        }
        return out
    }
}
