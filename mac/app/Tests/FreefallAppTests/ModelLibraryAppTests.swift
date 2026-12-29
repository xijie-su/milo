import AppKit
import Foundation
import SwiftUI
import Testing
@testable import FreefallApp
import FreefallCore

/// 一个假引擎：记下收到的请求，按规矩改状态。
@MainActor final class FakeEngine {
    var loaded: Set<String> = ["Qwen4"], calls: [String] = [], active = 0, failLoad = false, swaps = false
    func reply(_ method: String, _ url: String) -> ModelLibraryModel.Reply {
        let path = url.replacingOccurrences(of: "http://e", with: "")
        if method == "POST" { calls.append(path) }
        if path == "/api/status" { return (200, Data(#"{"active_requests": \#(active), "waiting_requests": 0}"#.utf8)) }
        if path == "/v1/models/status" {
            let rows = ["Qwen4", "org/4B"].map { #"{"id": "\#($0)", "loaded": \#(loaded.contains($0)), "estimated_size": 5, "engine_type": "vlm"}"# }
            return (200, Data(#"{"swaps": \#(swaps), "final_ceiling": 100, "models": [\#(rows.joined(separator: ","))]}"#.utf8))
        }
        let id = path.contains("4B") ? "org/4B" : "Qwen4"
        if path.hasSuffix("/unload") { loaded.remove(id); return (202, Data()) }
        if path.hasSuffix("/load") {
            if failLoad { return (507, Data(#"{"detail": "too big"}"#.utf8)) }
            if swaps { loaded = [] }
            loaded.insert(id)
            return (200, Data())
        }
        return (404, Data())
    }
}

@Suite(.serialized) @MainActor struct ModelLibraryAppTests {
    static func pair() -> (FakeEngine, ModelLibraryModel) {
        let e = FakeEngine(), m = ModelLibraryModel()
        m.send = { method, url, _ in await e.reply(method, url) }
        return (e, m)
    }
    static let small = ModelLibrary.Item(id: "org/4B", bytes: 5)

    @Test func unloadsTheOldOneThenLoads() async {
        let (e, m) = Self.pair()
        #expect(await m.load(Self.small, at: "http://e/v1"))
        #expect(e.calls == ["/v1/models/Qwen4/unload", "/v1/models/org%2F4B/load"], "先卸后装，名字里的斜杠要转义")
        #expect(e.loaded == ["org/4B"])
        #expect(m.listing?.items.first { $0.id == "org/4B" }?.loaded == true)
        #expect(m.working == nil && m.error == nil)
    }

    @Test func aSwappingServiceOnlyGetsTheLoad() async {
        let (e, m) = Self.pair()
        e.swaps = true
        #expect(await m.load(Self.small, at: "http://e/v1"))
        #expect(e.calls == ["/v1/models/org%2F4B/load"], "不先卸：卸了手机就没模型用了")
        #expect(m.listing?.items.filter(\.loaded).map(\.id) == ["org/4B"])
    }

    @Test func neverInterruptsAModelThatIsWorking() async {
        let (e, m) = Self.pair()
        e.active = 1
        #expect(await m.load(Self.small, at: "http://e/v1") == false)
        #expect(e.calls.isEmpty, "别人在用就不卸")
        #expect(m.error?.contains("is busy with another app") == true)
        await m.unload(ModelLibrary.Item(id: "Qwen4", loaded: true), at: "http://e/v1")
        #expect(e.calls.isEmpty)
    }

    @Test func aFailedLoadSaysWhyAndSwitchesNothing() async {
        let (e, m) = Self.pair()
        e.failLoad = true
        #expect(await m.load(Self.small, at: "http://e/v1") == false)
        #expect(m.error == "Couldn't switch: Doesn't fit in memory (too big). Still using the old model.")
        #expect(m.working == nil)
    }

    @Test func aServerThatLoadsByItselfIsJustUsed() async {
        let m = ModelLibraryModel()
        var posts = 0
        m.send = { method, url, _ in
            if method == "POST" { posts += 1 }
            return url.hasSuffix("/v1/models") ? (200, Data(#"{"data": [{"id": "q"}]}"#.utf8)) : (404, Data())
        }
        #expect(await m.load(ModelLibrary.Item(id: "q"), at: "http://e/v1"))
        #expect(posts == 0)
    }

    @Test func usingAModelPointsTheBrainThere() {
        let store = UserDefaults(suiteName: "ai.freefall.app.model-library-tests")!
        store.removePersistentDomain(forName: "ai.freefall.app.model-library-tests")
        store.set("OpenAI", forKey: "provider")
        let s = AppState(store: store)
        var restarts = 0
        s.applyBrainSettings = { restarts += 1 }
        s.useModel("org/4B", at: "http://127.0.0.1:8000/v1")
        #expect(s.providerSpec == "ollama:org/4B")
        #expect(s.localBaseURL == "http://127.0.0.1:8000/v1")
        #expect(restarts == 1)
        s.modelPlaces = [.init(name: "显卡机", url: "http://127.0.0.1:18310/v1")]
        let again = AppState(store: store)
        #expect(again.localBaseURL == "http://127.0.0.1:8000/v1" && again.modelPlaces == s.modelPlaces, "重开还记得")
        s.expertPlaces = [.init(name: "军师", url: "http://127.0.0.1:18180/v1")]
        s.voicePlaces = [.init(name: "语音", url: "http://127.0.0.1:19129/v1")]
        let third = AppState(store: store)
        #expect(third.expertPlaces == s.expertPlaces && third.voicePlaces == s.voicePlaces, "三个模型的服务地址各自保存")
    }

    @Test func voiceLibraryWarmsAndUnloadsIndependently() async {
        var loaded = false
        var calls: [String] = []
        let vm = VoiceLibraryModel()
        vm.send = { method, url, _, _ in
            calls.append("\(method) \(url)")
            if url.hasSuffix("/health") {
                return (200, Data(#"{"ok": true, "worker_loaded": \#(loaded), "idle_timeout_seconds": 120}"#.utf8))
            }
            if url.hasSuffix("/models") {
                return (200, Data(#"{"data": [{"id": "zonos3-small"}]}"#.utf8))
            }
            if url.hasSuffix("/audio/speech") {
                loaded = true
                return (200, Data([0, 0, 0, 0]))
            }
            if url.hasSuffix("/v1/unload") {
                loaded = false
                return (200, Data(#"{"ok": true}"#.utf8))
            }
            return (404, Data())
        }
        await vm.refresh("http://127.0.0.1:19129/v1")
        #expect(vm.status?.loaded == false && vm.status?.canUnload == true)
        #expect(await vm.warm(model: "zonos3-small", at: "http://127.0.0.1:19129/v1"))
        #expect(vm.status?.loaded == true)
        await vm.unload(at: "http://127.0.0.1:19129/v1")
        #expect(vm.status?.loaded == false)
        #expect(calls.contains("POST http://127.0.0.1:19129/v1/audio/speech"))
        #expect(calls.contains("POST http://127.0.0.1:19129/v1/unload"))
    }
}

/// 对着真的 oMLX 跑一遍：`FREEFALL_LIVE_ENGINE=http://127.0.0.1:21239/v1`，那里要有至少两个能看图的模型。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["FREEFALL_LIVE_ENGINE"] != nil)) @MainActor struct ModelLibraryLiveTests {
    @Test func loadsSwitchesAndUnloads() async throws {
        let base = ProcessInfo.processInfo.environment["FREEFALL_LIVE_ENGINE"]!
        let m = ModelLibraryModel()
        await m.refresh(base)
        let l = try #require(m.listing)
        for i in l.items { print("  \(i.id): \(ModelLibrary.line(i, in: l))，预计 \(ModelLibrary.estimate(i, in: l) ?? -1) 秒") }
        let two = Array(l.items.filter(\.sees).prefix(2))
        try #require(two.count == 2)
        for i in two + [two[0]] {
            let t = Date()
            #expect(await m.load(i, at: base), "\(m.error ?? "")")
            print(String(format: "  换成 %@ 用了 %.1f 秒", i.id, Date().timeIntervalSince(t)))
            #expect(m.listing?.items.filter(\.loaded).map(\.id) == [i.id], "只剩这一个在内存里")
        }
        await m.unload(two[0], at: base)
        #expect(m.error == nil && m.listing?.items.contains(where: \.loaded) == false)
        #expect(await m.load(.init(id: "没有这个模型"), at: base) == false)
        print("  不存在的模型：\(m.error ?? "")")
    }

    /// 把“模型”页画成图，给人看一眼：`FREEFALL_SHOT=/路径.png`。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FREEFALL_SHOT"] != nil)) func drawsThePage() async throws {
        let base = ProcessInfo.processInfo.environment["FREEFALL_LIVE_ENGINE"]!
        let state = SettingsWindowTests.sample()
        state.modelPlaces = [.init(name: "studio", url: base)]
        state.modelBaseURL = base
        state.provider = "本地"
        state.model = "Qwen3.5-4B-MLX-4bit"
        let other = ModelLibraryModel()
        await other.refresh(base)
        _ = await other.load(.init(id: "Qwen3.5-4B-MLX-4bit"), at: base)
        let w = AppWindows.make("settings", state: state)
        defer { w.close() }
        w.contentViewController = NSHostingController(rootView: SettingsView(state: state, pane: .models))
        w.setContentSize(NSSize(width: 760, height: 620))
        w.orderFrontRegardless()
        try await Task.sleep(nanoseconds: 3_000_000_000)  // 用 RunLoop 空转的话主线程上的任务不会跑
        let v = w.contentView!, rep = try #require(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["FREEFALL_SHOT"]!))
    }

    /// 留着的歌：看、改天数、清；旧的服务没有这个地址，就不显示。
    @MainActor @Test func keptSongsAreShownAndCleared() async {
        var calls: [String] = [], status = 200
        let vm = VoiceLibraryModel()
        vm.send = { method, url, _, _ in
            calls.append("\(method) \(url)")
            return (status, Data((status == 200 ? #"{"count": \#(method == "DELETE" ? 1 : 4), "bytes": 6725663, "days": \#(url.hasSuffix("7") ? 7 : 30).0}"# : #"{"error": {"message": "没有这个地址"}}"#).utf8))
        }
        await vm.cache(at: "http://127.0.0.1:19131/v1")
        #expect(vm.kept == .init(count: 4, bytes: 6_725_663, days: 30))
        await vm.cache("POST", "?days=7", at: "http://127.0.0.1:19131/v1")
        #expect(vm.kept?.days == 7)
        await vm.cache("DELETE", at: "http://127.0.0.1:19131/v1")
        #expect(vm.kept?.count == 1 && calls == ["GET http://127.0.0.1:19131/v1/cache", "POST http://127.0.0.1:19131/v1/cache?days=7", "DELETE http://127.0.0.1:19131/v1/cache"])
        status = 404
        await vm.cache(at: "http://127.0.0.1:19131/v1")
        #expect(vm.kept == nil && vm.error == nil)
    }
}
