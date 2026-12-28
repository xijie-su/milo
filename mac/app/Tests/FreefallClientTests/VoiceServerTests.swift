import Foundation
import Testing
@testable import FreefallClient

/// Local change: a speech server of the user's own (its address, its events) and the book of what each model used.
struct VoiceServerTests {
    @Test func theAddressIsReadHoweverItIsWritten() {
        let whole = "http://127.0.0.1:19129/v1/audio/speech"
        for s in ["http://127.0.0.1:19129", "http://127.0.0.1:19129/", "http://127.0.0.1:19129/v1", whole, " \(whole) "] {
            #expect(VoiceServer(url: s, model: "m").endpoint?.absoluteString == whole)
        }
        #expect(VoiceServer(url: "https://voice.example.com/v1", model: "m").endpoint != nil)
        #expect(VoiceServer(url: "http://voice.example.com/v1", model: "m").endpoint == nil)  // read aloud in the clear
        #expect(VoiceServer(url: "http://127.0.0.1:19129", model: " ").endpoint == nil)
        #expect(VoiceServer().endpoint == nil)
    }

    @Test func eventsGiveAudioThenTokensHoweverTheyAreCut() {
        let a = Data((0..<900).map { UInt8($0 % 251) }), b = Data([1, 2, 3, 4])
        let text = "data: {\"type\":\"speech.audio.delta\",\"audio\":\"\(a.base64EncodedString())\"}\n\ndata: {\"type\":\"speech.audio.delta\",\"audio\":\"\(b.base64EncodedString())\"}\n\n"
            + "data: {\"type\":\"speech.audio.done\",\"usage\":{\"input_tokens\":89,\"output_tokens\":62}}\n\n"
        for size in [1, 7, 4_800] {
            var e = SpeechEvents(), out = Data(), rest = Data(text.utf8)
            while !rest.isEmpty { out.append(e.audio(in: Data(rest.prefix(size)))); rest = Data(rest.dropFirst(size)) }
            #expect(out == a + b)
            #expect(e.usage?.input == 89 && e.usage?.output == 62)
        }
        var plain = SpeechEvents()
        #expect(plain.audio(in: Data([0, 0, 1])) + plain.audio(in: Data([0, 2, 0, 3, 0])) == Data([0, 0, 1, 0, 2, 0, 3, 0]))
        #expect(plain.usage == nil)
    }

    final class Sink: PCMSink { var heard = Data(); func play(_ d: Data) { heard.append(d) }; func flush() {} }
    final class Mute: SpeechEngine { let name = "mute"; var lines: [String] = []; func speak(_ t: String) { lines.append(t) }; func stop() {} }

    @Test func aLineIsCountedAndAColdServerIsReadForByTheOther() async {
        let server = OpenAISpeech.Server(url: URL(string: "http://127.0.0.1:1/v1/audio/speech")!, model: "big", sampleRate: 44_100, timeout: 3, events: true)
        let sink = Sink(), other = Mute()
        var bodies: [String] = [], cold = false
        let engine = OpenAISpeech(key: "", voice: "calm", sink: sink, fallback: other, server: server) { r in
            bodies.append(String(decoding: r.httpBody ?? Data(), as: UTF8.self))
            let fail = cold
            return AsyncThrowingStream { c in
                if fail { return c.finish(throwing: URLError(.timedOut)) }
                c.yield(Data("data: {\"audio\":\"AQACAA==\"}\n\ndata: {\"usage\":{\"input_tokens\":9,\"output_tokens\":4}}\n\n".utf8))
                c.finish()
            }
        }
        var told: [String] = []
        engine.onUsage = { m, i, o, _, _ in told.append("\(m) \(i) \(o)") }
        engine.speak("好。")
        for _ in 0..<100 where told.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(sink.heard == Data([1, 0, 2, 0]) && told == ["big 9 4"] && other.lines.isEmpty)
        #expect(bodies[0].contains("\"stream_format\":\"sse\""))
        cold = true
        engine.speak("再说一句。")
        for _ in 0..<100 where other.lines.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(other.lines == ["再说一句。"] && told.count == 1)
    }

    @Test func theBookKeepsWhatEachModelIsFor() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let day = TokenBook.stamp(Date())
        // What the brain wrote, an old day's "expert" without a role among it.
        try Data("{\"\(day)\":{\"qwen\":{\"input\":100,\"output\":10,\"requests\":2,\"first\":600,\"took\":1200,\"timed\":2},\"expert\":{\"input\":50,\"output\":5,\"requests\":1}}}".utf8)
            .write(to: dir.appendingPathComponent("usage.json"))
        for _ in 0..<2 { TokenBook.write(in: dir) { $0.add("voice-model", input: 9, output: 4, role: "voice", first: 0.8, took: 2) } }
        let book = TokenBook.read(dir.appendingPathComponent("usage.json")), roles = book.roles(7)
        #expect(roles.map(\.role) == [.hands, .expert, .voice])
        #expect(roles.map(\.use.total) == [110, 55, 26])
        #expect(roles.map(\.use.seconds) == [0.6, nil, 0.8])
        #expect(book.models(7).map(\.name) == ["qwen", "expert", "voice-model"])
    }
}
