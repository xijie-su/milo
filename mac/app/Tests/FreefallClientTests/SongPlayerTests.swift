import Foundation
import Testing
import FreefallCore
@testable import FreefallClient

/// 唱歌：排队、放出来、停、没唱成（不出声，不联网）。
@MainActor @Suite(.serialized) struct SongPlayerTests {
    static let song = SongEvent(title: "晚风", lyrics: "一\n二", style: "ballad", seconds: 20, language: "zh")
    static func wav(_ n: Int) -> Data {
        var d = Data("RIFF0000WAVEfmt ".utf8) + Data(count: 20) + Data("data".utf8) + Data([0, 0, 0, 0])
        for i in 0..<n { withUnsafeBytes(of: Int16(i % 100).littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    final class Log { var asked: [String] = []; var body: [String: Any] = [:]; var played = 0; var said: [String] = []; var stages: [String] = [] }

    static func player(_ log: Log, stages: [String], error: String? = nil) -> SongPlayer {
        let p = SongPlayer()
        p.pause = .milliseconds(5)
        p.open = { nil }  // 不真去听电脑里的声音
        p.tell = { log.said.append($0) }
        p.start = { _ in log.played += 1; return 0.4 }
        log.stages = stages
        p.send = { method, url, body, _, _ in
            log.asked.append("\(method) \(url)")
            if url.contains("/audio") { return (200, wav(4_800)) }
            if method == "POST", let body, let o = try? JSONSerialization.jsonObject(with: body) as? [String: Any] { log.body = o }
            let stage = log.stages.count > 1 ? log.stages.removeFirst() : log.stages[0]
            return (method == "POST" ? 202 : 200, try! JSONSerialization.data(withJSONObject: ["id": "abc123", "stage": stage, "error": error ?? NSNull()] as [String: Any]))
        }
        return p
    }

    static func wait(_ ok: () -> Bool) async { for _ in 0..<400 where !ok() { try? await Task.sleep(for: .milliseconds(5)) } }

    @Test func aSongIsAskedForWaitedForAndPlayed() async {
        let log = Log(), p = Self.player(log, stages: ["waiting", "composing", "singing", "done"])
        p.sing(Self.song, voice: "gentle", at: "http://127.0.0.1:19131/v1")
        #expect(p.state != .idle)
        await Self.wait { log.played == 1 }
        #expect(p.state == .playing(title: "晚风"))
        #expect(log.asked.first == "POST http://127.0.0.1:19131/v1/songs" && log.body["voice"] as? String == "gentle" && log.body["lyrics"] as? String == "一\n二")
        #expect(p.last?.voice.count == 4_800 && p.last?.voice[7] == 7)
        await Self.wait { p.state == .idle }
        #expect(p.state == .idle)
        p.again()
        #expect(log.played == 2)
        p.hush()
        #expect(p.state == .idle)
        #expect(log.said.isEmpty)
    }

    @Test func whatWentWrongIsSaid() async {
        let log = Log(), p = Self.player(log, stages: ["waiting", "failed"], error: "没有出声音")
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        await Self.wait { !log.said.isEmpty }
        #expect(log.said.first?.contains("没有出声音") == true && log.played == 0)
    }

    @Test func aSongGivenUpIsNotPlayed() async {
        let log = Log(), p = Self.player(log, stages: ["waiting"])
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.asked.count > 2 }
        p.hush()  // 只是别出声：还在做的接着做
        #expect(p.state != .idle)
        p.cancel()
        log.stages = ["done"]
        try? await Task.sleep(for: .milliseconds(60))
        #expect(p.state == .idle && log.played == 0 && log.said.isEmpty)
        #expect(log.asked.filter { $0.hasPrefix("DELETE") } == ["DELETE http://127.0.0.1:19131/v1/songs/abc123"])
    }

    /// 又点了一首：前一首叫服务别做了，不然它占着位置，新的一直排队。做好了的不用。
    @Test func aNewSongTakesThePlaceOfTheOneStillBeingMade() async {
        let log = Log(), p = Self.player(log, stages: ["waiting"])
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        #expect(p.report?.contains("“晚风” is still being made: NOT ready") == true)
        await Self.wait { log.asked.count > 2 }
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.asked.contains { $0.hasPrefix("DELETE") } }
        log.stages = ["done"]
        await Self.wait { log.played == 1 }
        #expect(p.report == "“晚风” is playing now.")
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.played == 2 }
        #expect(log.asked.filter { $0.hasPrefix("DELETE") }.count == 1 && log.asked.filter { $0.hasPrefix("POST") }.count == 3)
        p.cancel()
        #expect(p.report == nil)
    }

    /// 刚交出去、还没拿到编号就不要了：编号一到就叫服务停。
    @Test func aSongGivenUpBeforeItHasANumberIsStoppedToo() async {
        let log = Log(), p = Self.player(log, stages: ["waiting"])
        p.send = { method, url, _, _, _ in
            log.asked.append("\(method) \(url)")
            if method == "POST" { try? await Task.sleep(for: .milliseconds(40)) }
            return (202, Data(#"{"id":"abc","stage":"waiting"}"#.utf8))
        }
        p.sing(Self.song, voice: "", at: "http://127.0.0.1:19131/v1")
        await Self.wait { !log.asked.isEmpty }
        p.cancel()
        await Self.wait { log.asked.count > 1 }
        #expect(log.asked == ["POST http://127.0.0.1:19131/v1/songs", "DELETE http://127.0.0.1:19131/v1/songs/abc"] && p.state == .idle)
    }

    /// 翻唱：一段做好就先放一段，做完了留着整首。
    @Test func aCoverIsHeardWhileItIsBeingMade() async {
        let log = Log(), p = Self.player(log, stages: [])
        var parts = 0
        p.send = { method, url, body, _, _ in
            log.asked.append("\(method) \(url)")
            if url.contains("/audio") { return (200, Self.wav(url.contains("vocal") ? 2_400 : 100)) }
            if method == "GET" { parts += 1 }
            return (method == "GET" ? 200 : 202, Data(#"{"id":"abc","stage":"\#(parts > 3 ? "done" : "singing")","parts":\#(min(parts, 3))}"#.utf8))
        }
        p.cover(SongEvent(title: "晚 风", lyrics: "", style: "", seconds: 0, language: "", cover: "id:0123456789ab"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.played > 0 }
        #expect(p.state == .playing(title: "晚 风"))
        await Self.wait { p.last != nil }
        #expect(log.played == 3)
        #expect(log.asked[0] == "POST http://127.0.0.1:19131/v1/covers?voice=calm&title=%E6%99%9A%20%E9%A3%8E&from=0123456789ab")
        #expect(log.asked.filter { $0.contains("track=mix&part=") }.count == 3 && log.asked.contains { $0.hasSuffix("track=mix") })
        await Self.wait { p.state == .idle }
        #expect(p.state == .idle && log.said.isEmpty)
    }

    @Test func aCoverStoppedHalfWayStaysSilent() async {
        let log = Log(), p = Self.player(log, stages: [])
        var parts = 0
        p.send = { method, url, _, _, _ in
            if url.contains("/audio") { return (200, Self.wav(100)) }
            parts += 1
            return (200, Data(#"{"id":"abc","stage":"singing","parts":\#(parts)}"#.utf8))
        }
        p.cover(SongEvent(title: "", lyrics: "", style: "", seconds: 0, language: "", cover: "id:0123456789ab"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.played == 1 }
        p.hush()
        let before = log.played
        try? await Task.sleep(for: .milliseconds(60))
        #expect(p.state == .idle && log.played == before && log.said.isEmpty)
    }

    @Test func whatIsPlayingIsListenedToFirst() async {
        let log = Log(), p = Self.player(log, stages: ["done"])
        var asked = 0.0
        p.listen = { asked = $0; return Data([1, 2, 3]) }
        p.cover(SongEvent(title: "", lyrics: "", style: "", seconds: 90, language: "", cover: "playing"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        if case .making(_, "listening", _) = p.state {} else { Issue.record("should be listening") }
        await Self.wait { log.played == 1 }
        #expect(asked == 90 && log.played == 1)
        p.listen = { _ in throw SongError("没有歌在放") }
        p.cover(SongEvent(title: "", lyrics: "", style: "", seconds: 90, language: "", cover: "playing"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { !log.said.isEmpty }
        #expect(log.said.first?.contains("没有歌在放") == true)
        p.cover(SongEvent(title: "", lyrics: "", style: "", seconds: 0, language: "", cover: "/no/such/song.mp3"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.said.count == 2 }
        #expect(log.played == 1 && log.said.count == 2)
    }

    @Test func wordsAreNotSentInTheClear() {
        let log = Log(), p = Self.player(log, stages: ["done"])
        p.sing(Self.song, voice: "", at: "http://example.com/v1")
        #expect(log.asked.isEmpty)
        if case .failed = p.state {} else { Issue.record("should have failed") }
    }

    /// 边放边唱：先开一首空的，听到一段送一段，放完了说一声；停下时原来的歌也放开。
    @Test func whatIsPlayingIsSungAlong() async throws {
        let log = Log(), p = Self.player(log, stages: ["waiting", "singing"])
        var sent: [(String, Int)] = [], tick = 0, let_go = 0
        let base = p.send
        p.send = { m, u, b, t, w in
            if u.contains("/more") {
                sent.append((u, b?.count ?? 0))
                if u.hasSuffix("?end=1") { log.stages = ["done"] }
                return (200, Data())
            }
            return try await base(m, u, b, t, w)
        }
        p.lead = .zero
        p.open = {
            // 半秒静音、三秒有声、六秒静音：静音开头不送，最后一段说放完了。
            let f = SongFeed(heard: {
                tick += 1
                return Data(repeating: (2...7).contains(tick) ? 9 : 0, count: 88_200)
            }, end: { let_go += 1 })
            f.step = .milliseconds(1)
            return f
        }
        p.cover(SongEvent(title: "", lyrics: "", style: "", seconds: 90, language: "", cover: "playing"), voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { sent.last?.0.hasSuffix("?end=1") == true && p.last != nil }
        #expect(log.asked.first?.hasSuffix("/covers?voice=calm&title=&live=1") == true)
        #expect(sent.first?.0 == "http://127.0.0.1:19131/v1/songs/abc123/more" && sent.first?.1 == 264_600)
        #expect(sent.map(\.1).reduce(0, +) == 16 * 88_200 && sent.filter { $0.0.hasSuffix("?end=1") }.count == 1)
        await Self.wait { let_go == 1 }
        #expect(let_go == 1)
        p.cancel()
    }

    /// 没有歌在放就直说；系统不让收声就先听一段再唱。
    @Test func withoutASongToHearItSaysSoOrListensFirst() async {
        let log = Log(), p = Self.player(log, stages: ["done"])
        let song = SongEvent(title: "晚风", lyrics: "", style: "", seconds: 90, language: "", cover: "playing")
        p.open = { throw SongError("没有歌") }
        p.cover(song, voice: "calm", at: "http://127.0.0.1:19131/v1")
        #expect(p.state == .failed("没有歌") && log.asked.isEmpty && log.said.count == 1)
        var heard = 0.0
        p.listen = { heard = $0; return Data(count: 4) }
        p.open = { nil }
        p.cover(song, voice: "calm", at: "http://127.0.0.1:19131/v1")
        await Self.wait { log.played == 1 }
        #expect(heard == 90 && log.played == 1 && log.asked.first?.contains("live") == false)
        p.cancel()
    }
}
