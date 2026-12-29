import Foundation
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// 创作：发一件、等做好、存下来打开。不连服务，不开窗口。
@MainActor @Suite struct StudioTests {
    static func work(_ stage: String, kind: String = "image", title: String = "伞/红", error: String? = nil) -> Data {
        var d: [String: Any] = ["id": "abc123", "kind": kind, "stage": stage, "title": title, "prompt": "p", "shape": "square", "progress": 0.5, "seconds_so_far": 3]
        d["error"] = error
        return try! JSONSerialization.data(withJSONObject: d)
    }

    func studio(_ stages: [Data]) -> (Studio, () -> [String], () -> [URL], URL) {
        let s = Studio(), dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var asked: [String] = [], opened: [URL] = [], left = stages
        s.pause = .milliseconds(1)
        s.folder = dir
        s.open = { opened.append($0) }
        s.send = { method, url, body, _, _ in
            asked.append("\(method) \(url)" + (body.flatMap { String(data: $0, encoding: .utf8) }.map { " " + $0 } ?? ""))
            if method == "POST" { return (202, Self.work("waiting")) }
            if url.hasSuffix("/health") { return (200, Data(#"{"can":["image"]}"#.utf8)) }
            if url.hasSuffix("/works") { return (200, Data(#"{"works":[]}"#.utf8)) }
            if url.hasSuffix("/file") { return (200, Data("png".utf8)) }
            return (200, left.count > 1 ? left.removeFirst() : left[0])
        }
        return (s, { asked }, { opened }, dir)
    }

    func wait(_ ok: () -> Bool) async { for _ in 0..<500 where !ok() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func aFinishedPictureIsSavedAndOpened() async throws {
        let (s, asked, opened, dir) = studio([Self.work("making"), Self.work("done")])
        defer { try? FileManager.default.removeItem(at: dir) }
        await s.make(WorkEvent(what: "image", title: "伞/红", prompt: "p"), from: "old1", at: Helpers.Studio.usual)
        await wait { !opened().isEmpty }
        #expect(opened().map(\.lastPathComponent) == ["伞 红.png"])
        #expect(try Data(contentsOf: dir.appendingPathComponent("伞 红.png")) == Data("png".utf8))
        #expect(asked()[0].contains(#""from":"old1""#) && asked()[0].contains(#""kind":"image""#))
    }

    @Test func aFailureIsTold() async {
        let (s, _, opened, _) = studio([Self.work("failed", error: "内存不够")])
        var said: [String] = []
        s.tell = { said.append($0) }
        await s.make(WorkEvent(what: "image", title: "a", prompt: "p"), at: Helpers.Studio.usual)
        await wait { !said.isEmpty }
        #expect(said.count == 1 && said[0].contains("内存不够") && opened().isEmpty)
    }

    @Test func onlyThisMachineOrAnEncryptedAddressIsAsked() async {
        let (s, asked, _, _) = studio([])
        await s.make(WorkEvent(what: "image", title: "a", prompt: "p"), at: "http://192.168.1.2:19132/v1")
        #expect(asked().isEmpty && s.error != nil)
        await s.make(WorkEvent(what: "image", title: "a", prompt: "p", picture: "/etc/hosts"), at: Helpers.Studio.usual)
        #expect(asked().isEmpty)     // 不是图片，不发出去
        await s.refresh(Helpers.Studio.usual)
        #expect(s.can == ["image"] && s.error == nil)
    }

    // MARK: - 会员来做

    @Test func aMembersPictureIsKeptWithItsWordsAndCanBeChangedByAnother() async throws {
        let (s, asked, opened, dir) = studio([])
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try #require(MemberStudio.png(Self.picture))
        nonisolated(unsafe) var given: [(StudioMaker, String, Bool)] = []
        s.member = { m, w, p, _ in given.append((m, w.prompt, p != nil)); return png }
        await s.make(WorkEvent(what: "image", title: "伞", prompt: "一把红伞"), at: Helpers.Studio.usual, by: .workbuddy)
        #expect(opened().map(\.lastPathComponent) == ["伞.png"] && asked().isEmpty)
        let w = try #require(s.works.first)
        #expect(w.title == "伞" && w.prompt == "一把红伞" && w.stage == "done" && s.thumbs[w.id] != nil)
        await s.make(WorkEvent(what: "image", title: "伞 蓝", prompt: "改成蓝的"), from: w.id, at: Helpers.Studio.usual, by: .chatgpt)
        #expect(given.map(\.0) == [.workbuddy, .chatgpt] && given.map(\.2) == [false, true])
        #expect(Set(s.works.map(\.title)) == ["伞", "伞 蓝"])
    }

    @Test func aMembersWorkCanBeStoppedAndAFailureIsTold() async {
        let (s, _, opened, dir) = studio([])
        s.member = { _, _, _, stopped in
            while !stopped() { Thread.sleep(forTimeInterval: 0.005) }
            throw CancellationError()
        }
        async let making: Void = s.make(WorkEvent(what: "video", title: "a", prompt: "p"), at: Helpers.Studio.usual, by: .workbuddy)
        await wait { !s.works.isEmpty }
        await s.remove(s.works[0])
        await making
        #expect(s.works.isEmpty && s.error == nil && opened().isEmpty && !FileManager.default.fileExists(atPath: dir.path))
        s.member = { _, _, _, _ in throw SongError("额度用完了") }
        await s.make(WorkEvent(what: "image", title: "a", prompt: "p"), at: Helpers.Studio.usual, by: .google)
        #expect(s.error?.contains("额度用完了") == true && s.works.isEmpty)
    }

    static let picture: Data = {     // 2×2 的 GIF
        Data(base64Encoded: "R0lGODlhAgACAIAAAP8AAAAA/ywAAAAAAgACAAACAoRRADs=")!
    }()

    @Test func eachProgramGetsOneToolAndTheWordsAsTheyAre() {
        let w = WorkEvent(what: "image", title: "a", prompt: "写“春\"风”", shape: "wide")
        let b = MemberStudio.arguments(.workbuddy, w, picture: nil)
        #expect(b.contains("ImageGen,ToolSearch,DeferExecuteTool") && b.last!.contains(#""prompt":"写“春\"风”""#) && b.last!.contains(#""aspect_ratio":"3:2""#))
        #expect(!b.contains { $0.contains("bypass") || $0 == "-y" })
        let v = MemberStudio.arguments(.workbuddy, WorkEvent(what: "video", title: "a", prompt: "走", shape: "tall", seconds: 60), picture: "/tmp/from.jpg").last!
        #expect(v.contains(#""duration":15"#) && v.contains(#""first_frame":"/tmp/from.jpg""#) && v.contains(MemberStudio.film))
        let c = MemberStudio.arguments(.chatgpt, w, picture: "/tmp/from.jpg")
        #expect(c.contains("read-only") && c.contains("--ephemeral") && c[c.firstIndex(of: "-i")! + 1] == "/tmp/from.jpg" && c.last!.contains(w.prompt))
        #expect(MemberStudio.arguments(.google, w, picture: nil).contains("--sandbox"))
        #expect(!StudioMaker.google.makes("video") && StudioMaker.server.makes("video"))
    }

    @Test func onlyItsOwnNumberIsUsedToFindThePicture() {
        let id = "01a2bbec-363c-7000-8000-0123456789ab"
        #expect(MemberStudio.number(.chatgpt, #"{"type":"thread.started","thread_id":"\#(id)"}"#) == id)
        #expect(MemberStudio.number(.google, #"{"event":"init","conversation_id":"\#(id)"}"#) == id)
        #expect(MemberStudio.number(.chatgpt, #"{"thread_id":"../../../../etc/passwd-0123456789abcdef0"}"#) == nil)
        #expect(MemberStudio.notes(.chatgpt, id, ["CODEX_HOME": "/x"]).map(\.path) == ["/x/generated_images/\(id)"])
        #expect(MemberStudio.why(#"{"type":"turn.failed","error":{"message":"You've hit your usage limit"}}"#) == L("这个会员的额度用完了，换一家试试。"))
        #expect(MemberStudio.why(#"{"event":"result","result":{"response":"503 No capacity available"}}"#) == L("那边现在人太多，过一会儿再试，或者换一家。"))
        #expect(MemberStudio.why("").isEmpty == false)
    }

    /// 真的画一张：`MILO_REAL=workbuddy`（或 chatgpt、google）。会用掉一点会员额度，平时不跑。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MILO_REAL"] != nil)) func aRealOne() async throws {
        let env = ProcessInfo.processInfo.environment, maker = try #require(StudioMaker(rawValue: env["MILO_REAL"]!)), since = Date()
        #expect(MemberStudio.account(maker) == .signedIn)
        let w = WorkEvent(what: env["MILO_REAL_WHAT"] ?? "image", title: "a", prompt: env["MILO_REAL_PROMPT"] ?? "一把红色油纸伞放在青石板上，水彩画")
        let from = try env["MILO_REAL_FROM"].map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        let d = try await Task.detached { try MemberStudio.run(maker, w, picture: from, stopped: { false }) }.value
        try d.write(to: URL(fileURLWithPath: env["MILO_REAL_OUT"]!))
        print("\(maker) \(Int(Date().timeIntervalSince(since))) 秒 \(d.count) 字节")
    }
}
