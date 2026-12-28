import Foundation
import Metal
import Testing
@testable import FreefallClient

/// 会说话的三维头像：模型、口型、动作。手机版 `HeadTest.kt` 查的是同样的事。
@Suite struct HeadTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func mouth(_ vowel: String) throws -> MouthShape? {
        let d = try Data(contentsOf: root.appendingPathComponent("Tests/Data/vowel_\(vowel).pcm"))
        let pcm = d.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let t = MouthTrack(), now = Date()
        t.feed(pcm, rate: 24000, at: now)
        return t.at(now.addingTimeInterval(0.2))
    }

    @Test func everyHeadLoadsWithAtLeast300kTriangles() throws {
        guard let gpu = MTLCreateSystemDefaultDevice() else { return }
        let files = try FileManager.default.contentsOfDirectory(at: Self.root.appendingPathComponent("../../shared/secretaries"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "head" }
        #expect(!files.isEmpty)
        for f in files {
            let m = try #require(HeadModel(url: f, device: gpu), "\(f.lastPathComponent) 读不出来")
            #expect(m.info.tris.reduce(0, +) >= 300_000)
        }
    }

    @Test func openVowelsOpenTheMouthAndRoundOnesRoundIt() throws {
        let a = try #require(try Self.mouth("a")), u = try #require(try Self.mouth("u"))
        #expect(a.a > 0.35 && a.a > a.o)
        #expect(u.o > 0.4 && u.o > u.a)
        #expect(MouthTrack().at() == nil)
    }

    @Test func moodsBecomeExpressionsAndItComesToRest() {
        let m = HeadMotion()
        m.mouth = { _ in nil }
        var t = Date(timeIntervalSince1970: 1000), p = m.step(t)
        func run(_ s: Double) { for _ in 0 ..< Int(s * 30) { t += 1 / 30.0; p = m.step(t) } }
        m.mood = .done
        run(1.5)
        #expect(p.smile > 0.7)
        m.mood = .asleep
        run(2)
        #expect(p.blink > 0.95 && m.resting && m.wake == .distantFuture)
        m.mood = .idle
        var rested = 0, blinked = false
        for _ in 0 ..< 6000 { t += 1 / 30.0; p = m.step(t); rested += m.resting ? 1 : 0; blinked = blinked || p.blink > 0.8 }
        #expect(rested > 2400 && blinked, "闲着差不多一半时间不用画，实际 \(rested)/6000")
        m.speaking = true
        var opened = 0.0
        for _ in 0 ..< 60 { t += 1 / 30.0; p = m.step(t); opened = max(opened, p.a) }
        #expect(opened > 0.2 && !m.resting)
    }

    @Test func wordsSetTheTone() {
        #expect(HeadMotion.tone(of: "音乐关小了，搞定。") > 0.5)
        #expect(HeadMotion.tone(of: "抱歉，没找到这个文件。") < -0.5)
    }
}
