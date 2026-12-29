import AVFoundation
import Foundation
import FreefallCore

/// 唱歌：把歌词交给你自己的唱歌服务，唱好了放出来，三维头像跟着人声对口型。
/// 服务只要有这几个地址就行：`POST /v1/songs`、`POST /v1/covers?voice=&title=`、`GET /v1/songs/<id>`、`GET /v1/songs/<id>/audio?track=mix|vocal`。
/// 不要了的那首发 `DELETE /v1/songs/<id>`，不然它还占着位置，后面的一直排队；服务不认得这个也没关系。
/// 回答里有 `parts` 的，做好一段先放一段（`&part=0`…，44.1k 双声道 WAV）。
/// 边放边唱：`POST /v1/covers?…&live=1`（正文空着），再把听到的一段段 `POST /v1/songs/<id>/more`（44.1k 双声道 16 位裸样点），最后一段带 `?end=1`。
@MainActor public final class SongPlayer: ObservableObject {
    public static let shared = SongPlayer()

    public enum State: Equatable {
        case idle
        case making(title: String, stage: String, since: Date)
        case playing(title: String)
        case failed(String)
    }

    public typealias Reply = (status: Int, body: Data)
    var send: (_ method: String, _ url: String, _ body: Data?, _ type: String, _ timeout: Double) async throws -> Reply = SongPlayer.http
    /// 等多久问一次做好没有。
    var pause: Duration = .seconds(1.5)
    /// 放声音的那一步，测试里换掉。返回这首歌（这一段）多长。
    var start: ((Data) throws -> Double)?
    var listen: (Double) async throws -> Data = SongRecorder.record
    /// 边放边唱的耳朵。测试里换掉。
    var open: () throws -> SongFeed? = SongFeed.open
    /// 边放边唱时晚这么久才开口，后面做得慢一点也不会断。
    var lead: Duration = .seconds(3)

    @Published public private(set) var state = State.idle { didSet { if state != oldValue { changed = Date() } } }
    private var changed = Date.distantPast
    /// 刚唱过的，可以再听一遍。
    @Published public private(set) var last: (title: String, mix: Data, voice: [Int16])?
    /// 要对用户说的话：开始做了、没做成。
    public var tell: (String) -> Void = { _ in }

    private var job: Task<Void, Never>?
    /// 服务那边还在做的那一首的地址。
    private var doing: String?
    private var feed: SongFeed?, feeding: Task<Void, Never>?
    private var player: AVAudioPlayer?, tie: VolumeTie?
    private var tape: SongTape?
    /// 正在放的：从什么时候起、一共多长、人声（对口型用）、后面还有没有。
    private var now: (begin: Date, long: Double, voice: [Int16], more: Bool) = (.distantPast, 0, [], false)
    private var mouth: Task<Void, Never>?

    init() {}

    nonisolated static func http(_ method: String, _ url: String, _ body: Data?, _ type: String, _ timeout: Double) async throws -> Reply {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.timeoutIntervalForRequest = timeout
        let s = URLSession(configuration: c)
        defer { s.finishTasksAndInvalidate() }
        var r = URLRequest(url: u)
        r.httpMethod = method
        if let body {
            r.httpBody = body
            r.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        let (d, resp) = try await s.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    /// 原创：大脑写好的歌词。`voice` 空着就是模型自己的歌手。
    public func sing(_ song: SongEvent, voice: String, at base: String) {
        let ask = SongAsk(lyrics: song.lyrics, style: song.style, seconds: song.seconds, language: song.language, voice: voice)
        guard let body = try? JSONEncoder().encode(ask) else { return }
        make(title: song.title, at: base, path: "/songs", type: "application/json") { body }
    }

    static let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    /// 翻唱：把一首歌里的人声换成 `voice`。`song.cover` 说歌从哪来。
    public func cover(_ song: SongEvent, voice: String, at base: String) {
        let from = song.cover ?? ""
        let title = song.title.isEmpty ? L("正在放的这首") : song.title
        var path = "/covers?voice=\(voice)&title=\(song.title.addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "")"
        if from.hasPrefix("id:") { path += "&from=\(from.dropFirst(3))" }
        let playing = from == "playing", listen = listen, seconds = song.seconds > 0 ? song.seconds : 90
        if playing, Helpers.allowed(base) {
            cancel()     // 自己正在唱的先停，别听成自己
            do {
                if let f = try open() {
                    if song.seconds > 0 { f.most = song.seconds }
                    return make(title: title, at: base, path: path + "&live=1", type: "application/octet-stream", stage: "listening", feed: f) { Data() }
                }
            } catch let e as SongError {
                state = .failed(e.why)
                return tell(L("这首歌没唱成：\(e.why)"))
            } catch {}   // 收不了声：先听一段再唱
        }
        make(title: title, at: base, path: path, type: "application/octet-stream", stage: playing ? "listening" : "waiting") {
            if playing { return try await listen(seconds) }
            if from.hasPrefix("id:") { return Data() }
            guard let d = try? Data(contentsOf: URL(fileURLWithPath: from), options: .mappedIfSafe), d.count <= 80 << 20 else {
                throw SongError(L("这个文件打不开，或者太大（最多 80 MB）。"))
            }
            return d
        }
    }

    private func make(title: String, at base: String, path: String, type: String, stage: String = "waiting", feed: SongFeed? = nil, body: @escaping () async throws -> Data) {
        guard Helpers.allowed(base) else {
            state = .failed(L("唱歌服务的地址要在本机，或者以 https:// 开头。"))
            return
        }
        cancel()
        self.feed = feed
        let since = Date()
        state = .making(title: title, stage: stage, since: since)
        job = Task { [weak self] in
            guard let self else { return }
            do {
                // 交出去了就等到编号：这时候说不要了，也好叫服务别做。
                let d = try await body()
                let r = try await Task { try await self.send("POST", base + path, d, type, 60) }.value
                guard r.status == 202 || r.status == 200, let first = SongProgress.read(r.body) else { throw SongError(r) }
                let at = "\(base)/songs/\(first.id)"
                if Task.isCancelled { return self.drop(at) }
                self.doing = at
                if let feed { self.pass(feed, to: at) }
                var step = first, parts = 0
                while true {
                    if step.stage == "failed" { throw SongError(step.error ?? "") }
                    // 一次就做好的直接放整首；还在做的，做好一段放一段。
                    if step.stage != "done" || parts > 0 {
                        while parts < step.parts ?? 0 {
                            let (m, v) = try await self.sound(at, "&part=\(parts)")
                            if parts == 0 { try await self.quiet() }
                            if parts == 0, feed != nil { try await Task.sleep(for: self.lead) }
                            try self.play(part: m, voice: v, title: title)
                            parts += 1
                        }
                    }
                    if step.stage == "done" { break }
                    if parts == 0 { self.state = .making(title: title, stage: feed != nil && step.stage != "waiting" ? "listening" : step.stage, since: since) }
                    try await Task.sleep(for: parts == 0 ? min(self.pause, .milliseconds(400)) : self.pause)
                    let p = try await self.send("GET", at, nil, "", 20)
                    guard p.status == 200, let next = SongProgress.read(p.body) else { throw SongError(p) }
                    step = next
                }
                self.doing = nil
                self.deaf()
                self.now.more = false
                let (m, v) = try await self.sound(at, "")
                self.last = (title, m, v)
                if parts == 0 {
                    try await self.quiet()
                    try self.play()
                }
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                let why = (error as? SongError)?.why ?? L("连不上唱歌服务。")
                self.doing = nil
                self.deaf()
                self.silence()
                self.state = .failed(why)
                self.tell(L("这首歌没唱成：\(why)"))
            }
        }
    }

    /// 听到一段送一段，直到歌放完。送不过去就不听了，唱的那头会当作放完。
    private func pass(_ feed: SongFeed, to at: String) {
        let send = send
        feeding = Task { [weak self] in
            do {
                while true {
                    let p = try await feed.next()
                    let r = try await send("POST", "\(at)/more\(p.last ? "?end=1" : "")", p.pcm, "application/octet-stream", 20)
                    if p.last || r.status != 200 { break }
                }
                feed.stop()
            } catch {
                feed.stop()
                guard !Task.isCancelled, let why = (error as? SongError)?.why else { return }
                self?.cancel()
                self?.state = .failed(why)
                self?.tell(L("这首歌没唱成：\(why)"))
            }
        }
    }

    /// 不听了：原来的歌先暂停，再放开。
    private func deaf() {
        feeding?.cancel()
        feeding = nil
        feed?.stop()
        feed = nil
    }

    /// 合好的和只有人声的。
    private func sound(_ at: String, _ part: String) async throws -> (Data, [Int16]) {
        async let mix = send("GET", "\(at)/audio?track=mix\(part)", nil, "", 60)
        async let vocal = send("GET", "\(at)/audio?track=vocal\(part)", nil, "", 60)
        let (m, v) = try await (mix, vocal)
        guard m.status == 200 else { throw SongError(m) }
        try Task.checkCancellation()
        return (m.body, v.status == 200 ? SongPlayer.samples(v.body) : [])
    }

    /// 正在说话就等它说完。
    private func quiet() async throws {
        for _ in 0..<40 where SelfTalk.shared.isOn() { try await Task.sleep(for: .milliseconds(250)) }
    }

    public func again() {
        guard last != nil else { return }
        hush()
        do { try play() } catch { state = .failed(L("放不出来。")) }
    }

    /// 嘴型一次只备下一秒的，停下来时后面的就没有了。
    static let ahead = 1.0

    private func play() throws {
        guard let last else { return }
        let long: Double
        if let start { long = try start(last.mix) } else {
            let p = try AVAudioPlayer(data: last.mix)
            tie = VolumeTie { [weak p] in p?.volume = $0 }
            p.prepareToPlay()
            guard p.play(atTime: p.deviceCurrentTime + 0.15) else { throw SongError(L("放不出来。")) }
            player = p
            long = p.duration
        }
        now = (Date().addingTimeInterval(0.15), long, last.voice, false)
        follow(last.title)
    }

    private func play(part: Data, voice: [Int16], title: String) throws {
        let first = tape == nil && mouth == nil
        let long: Double
        if let start { long = try start(part) } else {
            if tape == nil { tape = SongTape() }
            long = try tape!.add(SongPlayer.samples(part))
        }
        if first { now = (Date().addingTimeInterval(0.1), 0, [], true) }
        // 后一段来晚了，中间停过：从现在接着算。
        now.begin = max(now.begin, Date().addingTimeInterval(0.1 - now.long))
        now.long += long
        now.voice += voice
        if first { follow(title) } else { SelfTalk.shared.hold(until: now.begin.addingTimeInterval(now.long)) }
    }

    /// 放着的时候：三维头像对口型，放完收拾。
    private func follow(_ title: String) {
        state = .playing(title: title)
        SelfTalk.shared.hold(until: now.begin.addingTimeInterval(now.long))
        mouth = Task { [weak self] in
            var fed = 0
            let rate = 24_000.0
            while !Task.isCancelled, let n = self?.now {
                let at = Date().timeIntervalSince(n.begin)
                if at >= n.long, !n.more { break }
                let to = min(n.voice.count, Int((max(0, at) + Self.ahead) * rate))
                if to > fed {
                    MouthTrack.shared.feed(Array(n.voice[fed..<to]), rate: rate, at: n.begin.addingTimeInterval(Double(fed) / rate))
                    fed = to
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            self?.silence()
            self?.state = .idle
        }
    }

    private func silence() {
        mouth?.cancel()
        mouth = nil
        player?.stop()
        player = nil
        tape?.stop()
        tape = nil
        now = (.distantPast, 0, [], false)
    }

    /// 别出声：正在放的停下。还没出声的接着做。
    public func hush() {
        guard case .playing = state else { return }
        job?.cancel()
        job = nil
        if feed != nil, let doing {     // 边放边唱：不出声了，也就不用再听、再做
            drop(doing)
            self.doing = nil
        }
        deaf()
        silence()
        MouthTrack.shared.clear()
        SelfTalk.shared.release()
        state = .idle
    }

    /// 不要了：做的也停。
    public func cancel() {
        job?.cancel()
        job = nil
        if let doing { drop(doing) }
        doing = nil
        deaf()
        hush()
        if state != .idle { state = .idle }
    }

    private func drop(_ at: String) {
        let send = send
        Task { _ = try? await send("DELETE", at, nil, "", 5) }
    }

    /// 给大脑看的一句：歌做到哪了。用户问“写好了吗”，它照这个答，不用猜。没有歌的事就是 nil。
    var report: String? {
        switch state {
        case .making(let title, _, _): return "“\(title.prefix(60))” is still being made: NOT ready, not sung yet. It plays by itself when it is; do not ask for it again."
        case .playing(let title): return "“\(title.prefix(60))” is playing now."
        case .failed(let why): return Date().timeIntervalSince(changed) < 600 ? "The last song could not be made: \(why.prefix(100))" : nil
        case .idle: return nil
        }
    }

    /// 16 位单声道 WAV 里的样点。
    nonisolated static func samples(_ wav: Data) -> [Int16] {
        guard wav.count > 44, let mark = wav.range(of: Data("data".utf8), in: 12..<min(wav.count, 4096)) else { return [] }
        let from = mark.upperBound + 4
        guard from < wav.count else { return [] }
        let n = (wav.count - from) / 2
        var out = [Int16](repeating: 0, count: n)
        _ = out.withUnsafeMutableBytes { wav.copyBytes(to: $0, from: from..<(from + n * 2)) }
        return out.map(Int16.init(littleEndian:))
    }

    /// 做到哪一步，给人看的话。
    public nonisolated static func words(_ stage: String) -> String {
        switch stage {
        case "listening": return L("正在听现在放的歌")
        case "composing": return L("正在作曲")
        case "splitting": return L("正在分开人声和伴奏")
        case "singing": return L("正在换成你的助理的嗓子")
        default: return L("排队中")
        }
    }
}

struct SongAsk: Encodable { var lyrics: String, style: String, seconds: Double, language: String, voice: String }

struct SongProgress: Decodable {
    var id: String, stage: String, error: String?, parts: Int?
    static func read(_ d: Data) -> SongProgress? {
        guard let p = try? JSONDecoder().decode(SongProgress.self, from: d), !p.id.isEmpty, p.id.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return p
    }
}

struct SongError: Error {
    var why: String
    init(_ why: String) { self.why = why }
    init(_ r: SongPlayer.Reply) { why = ModelLibrary.failure(status: r.status, body: r.body) }
}
