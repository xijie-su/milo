import AppKit
import AVFoundation
import Foundation
import FreefallCore
import ImageIO
import UniformTypeIdentifiers

/// 画图和做视频：会员（MemberStudio）或者你自己的创作服务做，做好了存进“图片/米洛”。
/// 自己的服务只要有这几个地址：`POST /v1/works`、`GET /v1/works`、`GET /v1/works/<id>`、`/file`、`/thumb`、`DELETE /v1/works/<id>`。
@MainActor public final class Studio: ObservableObject {
    public static let shared = Studio()

    public struct Work: Decodable, Identifiable, Equatable, Sendable {
        public var id: String, kind: String, stage: String, title: String, prompt: String, shape: String
        public var progress: Double, seconds_so_far: Double
        public var error: String?
        /// 存在这台电脑上的那一份。
        public var file: URL?
        enum CodingKeys: String, CodingKey { case id, kind, stage, title, prompt, shape, progress, seconds_so_far, error }
        public var isFilm: Bool { kind == "video" }
        public var isOver: Bool { stage == "done" || stage == "failed" }
        public init(id: String, kind: String, stage: String, title: String, prompt: String = "", shape: String = "square", progress: Double = 0, seconds: Double = 0, error: String? = nil) {
            (self.id, self.kind, self.stage, self.title, self.prompt, self.shape, self.progress, seconds_so_far, self.error) = (id, kind, stage, title, prompt, shape, progress, seconds, error)
        }
    }

    /// 自己的机器能做哪几样；空的是连不上。
    @Published public private(set) var can: [String] = []
    /// 各家会员：装了没有、登录了没有。
    @Published public private(set) var accounts: [StudioMaker: AgentAccount] = [:]
    @Published public private(set) var works: [Work] = []
    @Published public private(set) var thumbs: [String: NSImage] = [:]
    @Published public var error: String?
    /// 要对用户说的话：没做成。
    public var tell: (String) -> Void = { _ in }

    var send: (_ method: String, _ url: String, _ body: Data?, _ type: String, _ timeout: Double) async throws -> SongPlayer.Reply = SongPlayer.http
    var pause: Duration = .seconds(1.5)
    var folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("米洛", isDirectory: true)
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var member: @Sendable (StudioMaker, WorkEvent, Data?, @escaping () -> Bool) throws -> Data = { try MemberStudio.run($0, $1, picture: $2, stopped: $3) }
    private var stops: [String: Stop] = [:]
    /// “不要了”：后台那头隔一会儿看一眼。
    final class Stop: @unchecked Sendable {
        private let lock = NSLock()
        private var is_on = false
        var on: Bool { get { lock.withLock { is_on } } set { lock.withLock { is_on = newValue } } }
    }
    /// 这次开着的时候让它做的，做好了要存下来、打开。
    private var mine: Set<String> = []
    private var watching: Task<Void, Never>?
    private var base = Helpers.Studio.usual

    init() {}

    /// 出样图用。
    public init(sample works: [Work], thumbs: [String: NSImage]) {
        (can, self.works, self.thumbs) = (["image", "video"], works, thumbs)
        accounts = [.workbuddy: .signedIn, .chatgpt: .signedIn, .google: .signedOut]
    }

    public func ready(_ m: StudioMaker, for kind: String) -> Bool { m.makes(kind) && (m == .server ? can.contains(kind) : accounts[m] == .signedIn) }

    private struct Health: Decodable { var can: [String] }
    private struct List: Decodable { var works: [Work] }
    struct Ask: Encodable { var kind: String, title: String, prompt: String, shape: String, large: Bool, seconds: Double, pictures: [String], from: String? }

    /// 看一遍：各家会员、自己的机器、存下来的作品。`needed`：正用着自己的机器，连不上要说。
    public func refresh(_ base: String, needed: Bool = true) async {
        async let found = Task.detached { () -> [StudioMaker: AgentAccount] in
            await withTaskGroup(of: (StudioMaker, AgentAccount).self) { g in
                for m in StudioMaker.allCases where m != .server { g.addTask { (m, MemberStudio.account(m)) } }
                return await g.reduce(into: [:]) { $0[$1.0] = $1.1 }
            }
        }.value
        await reach(base, needed: needed)
        accounts = await found
    }

    private func reach(_ base: String, needed: Bool) async {
        error = nil
        guard Helpers.allowed(base) else {
            if needed { error = L("创作服务的地址要在本机，或者以 https:// 开头。") }
            return await list()
        }
        self.base = base
        let root = base.hasSuffix("/v1") ? String(base.dropLast(3)) : base
        if let h = try? await send("GET", root + "/health", nil, "", 5), h.status == 200, let ok = try? JSONDecoder().decode(Health.self, from: h.body) {
            can = ok.can
        } else {
            can = []
            if needed { error = L("连不上创作服务。看看那台机器开着没有。") }
        }
        await list()
        if works.contains(where: { !$0.isOver && $0.file == nil && !stops.keys.contains($0.id) }) { watch() }
    }

    /// 正在做的、存在这台电脑上的、还在服务上没取回来的，合在一起。
    private func list() async {
        var there: [Work] = []
        if !can.isEmpty, let r = try? await send("GET", base + "/works", nil, "", 10), r.status == 200, let l = try? JSONDecoder().decode(List.self, from: r.body) {
            there = l.works.filter { Self.plain($0.id) }
        }
        let folder = folder
        let kept = await Task.detached { Self.kept(folder) }.value
        let names = Set(kept.compactMap { $0.file?.lastPathComponent })
        works = works.filter { stops.keys.contains($0.id) } + there.filter { !$0.isOver } + kept + there.filter { $0.isOver && !names.contains(file($0).lastPathComponent) }
        for w in works.prefix(80) where w.stage == "done" && thumbs[w.id] == nil {
            if let f = w.file {
                if let i = await Task.detached(operation: { await Self.small(f) }).value { thumbs[w.id] = NSImage(cgImage: i, size: .zero) }
            } else if let t = try? await send("GET", "\(base)/works/\(w.id)/thumb", nil, "", 10), t.status == 200, let i = NSImage(data: t.body) { thumbs[w.id] = i }
        }
    }

    /// 那句话记在文件自己身上，“再用这句话”要用。
    nonisolated static let note = "ai.milo.prompt"

    nonisolated static func kept(_ folder: URL) -> [Work] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return all.filter { ["png", "mp4"].contains($0.pathExtension) }.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.prefix(80).map { f, at in
            var words = [UInt8](repeating: 0, count: 20_000)
            let n = max(0, getxattr(f.path, note, &words, words.count, 0, 0))
            let id = "k" + (f.lastPathComponent + "\(Int(at.timeIntervalSince1970))").utf8.map { String($0, radix: 16) }.joined()
            var w = Work(id: id, kind: f.pathExtension == "mp4" ? "video" : "image", stage: "done", title: f.deletingPathExtension().lastPathComponent, prompt: String(decoding: words[..<n], as: UTF8.self))
            w.file = f
            return w
        }
    }

    nonisolated static func small(_ f: URL) async -> CGImage? {
        if f.pathExtension == "mp4" {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: f))
            g.maximumSize = CGSize(width: 480, height: 480)
            return try? await g.image(at: .zero).image
        }
        guard let s = CGImageSourceCreateWithURL(f as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary)
    }

    static func plain(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    /// 做一件。`from` 是做过的那张的编号，`event.picture` 是文件。
    public func make(_ event: WorkEvent, from: String? = nil, at base: String, by maker: StudioMaker = .server) async {
        var (event, from) = (event, from)
        if let w = works.first(where: { $0.id == from }), maker != .server || w.file != nil {     // 换一家来改：把那张图给它
            guard let f = await saved(w) else { return }
            (event.picture, from) = (f.path, nil)
        }
        if maker != .server { return await make(event, by: maker) }
        guard Helpers.allowed(base) else { return error = L("创作服务的地址要在本机，或者以 https:// 开头。") }
        (self.base, error) = (base, nil)
        do {
            var pictures: [String] = []
            if let p = event.picture {
                guard let d = Self.shrink(URL(fileURLWithPath: p)) else { throw SongError(L("这张图片打不开。")) }
                pictures = [d.base64EncodedString()]
            }
            let ask = Ask(kind: event.what, title: event.title, prompt: event.prompt, shape: event.shape, large: event.large, seconds: event.seconds, pictures: pictures, from: from)
            let r = try await send("POST", base + "/works", try JSONEncoder().encode(ask), "application/json", 60)
            guard r.status == 202, let w = try? JSONDecoder().decode(Work.self, from: r.body), Self.plain(w.id) else { throw SongError(r) }
            mine.insert(w.id)
            works.insert(w, at: 0)
            watch()
        } catch { fail(error) }
    }

    private func make(_ event: WorkEvent, by maker: StudioMaker) async {
        error = nil
        var picture: Data?
        if let p = event.picture {
            picture = Self.shrink(URL(fileURLWithPath: p))
            if picture == nil { return fail(SongError(L("这张图片打不开。"))) }
        }
        let id = "m" + UUID().uuidString.filter { $0 != "-" }, stop = Stop(), since = Date(), run = member, given = picture
        let usual = maker.usual(event.what, editing: picture != nil) * (event.what == "video" ? max(1, event.seconds / 5) : 1)
        works.insert(Work(id: id, kind: event.what, stage: "making", title: event.title, prompt: event.prompt, shape: event.shape), at: 0)
        stops[id] = stop
        let clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let i = self.works.firstIndex(where: { $0.id == id }) else { return }
                let t = Date().timeIntervalSince(since)
                (self.works[i].seconds_so_far, self.works[i].progress) = (t, min(0.95, t / usual))
            }
        }
        defer { clock.cancel() }
        let result = await withCheckedContinuation { (c: CheckedContinuation<Result<Data, Error>, Never>) in
            Thread.detachNewThread { c.resume(returning: Result { try run(maker, event, given, { stop.on }) }) }
        }
        let f = file(works.first { $0.id == id } ?? Work(id: id, kind: event.what, stage: "done", title: event.title))
        stops[id] = nil
        works.removeAll { $0.id == id }
        do {
            let d = try result.get()
            guard !stop.on else { return }
            try keep(d, f, event.prompt)
            await list()
            open(f)
        } catch { if !(error is CancellationError) { fail(error) } }
    }

    private func keep(_ d: Data, _ f: URL, _ prompt: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try d.write(to: f, options: .atomic)
        let words = Array(prompt.utf8.prefix(20_000))
        setxattr(f.path, Self.note, words, words.count, 0, 0)
    }

    private func fail(_ e: Error) {
        let why = (e as? SongError)?.why ?? L("连不上创作服务。看看那台机器开着没有。")
        error = why
        tell(L("没做成：\(why)"))
    }

    /// 有没做完的就隔一会儿看一眼；做好的存下来、打开。
    private func watch() {
        guard watching == nil else { return }
        watching = Task { [weak self] in
            var missed = 0
            while let self, !Task.isCancelled, self.works.contains(where: { !$0.isOver && self.stops[$0.id] == nil }) || !self.mine.isEmpty {
                try? await Task.sleep(for: self.pause)
                for w in self.works where self.stops[w.id] == nil && (!w.isOver || self.mine.contains(w.id)) {
                    guard let r = try? await self.send("GET", "\(self.base)/works/\(w.id)", nil, "", 10) else { missed += 1; continue }
                    missed = 0
                    guard r.status == 200, let now = try? JSONDecoder().decode(Work.self, from: r.body) else {     // 不要了的
                        self.mine.remove(w.id)
                        self.works.removeAll { $0.id == w.id }
                        continue
                    }
                    if let i = self.works.firstIndex(where: { $0.id == w.id }) { self.works[i] = now }
                    guard now.isOver, self.mine.remove(now.id) != nil else { continue }
                    if now.stage == "failed" { self.fail(SongError(now.error ?? "")) } else { await self.show(now) }
                }
                if missed > 40 { self.fail(URLError(.cannotConnectToHost)); self.mine = []; break }
            }
            self?.watching = nil
            await self?.list()
        }
    }

    public func file(_ w: Work) -> URL {
        if let f = w.file { return f }
        let name = w.title.components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.controlCharacters)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return folder.appendingPathComponent((name.isEmpty ? w.id : name) + (w.isFilm ? ".mp4" : ".png"))
    }

    /// 存在这台电脑上的那一份；还没有就取来。
    public func saved(_ w: Work) async -> URL? {
        let f = file(w)
        if FileManager.default.fileExists(atPath: f.path) { return f }
        do {
            let r = try await send("GET", "\(base)/works/\(w.id)/file", nil, "", 120)
            guard r.status == 200 else { throw SongError(r) }
            try keep(r.body, f, w.prompt)
            return f
        } catch {
            fail(error)
            return nil
        }
    }

    public func show(_ w: Work) async { if let f = await saved(w) { open(f) } }

    /// 没做完的停下；做完的，这台电脑上的放进废纸篓，服务上的删掉。
    public func remove(_ w: Work) async {
        mine.remove(w.id)
        if let s = stops[w.id] { return s.on = true }
        if let f = w.file { try? FileManager.default.trashItem(at: f, resultingItemURL: nil) }
        else { _ = try? await send("DELETE", "\(base)/works/\(w.id)", nil, "", 10) }
        works.removeAll { $0.id == w.id }
        thumbs[w.id] = nil
    }

    /// 读一张图，最长的边压到 2048，转成 PNG 或 JPEG。
    nonisolated static func shrink(_ url: URL) -> Data? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2048] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }

    /// 起个不重样的名字：开头几个字加时间。
    public nonisolated static func name(_ prompt: String, at: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMdd-HHmmss"
        return prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(16) + " " + f.string(from: at)
    }
}
