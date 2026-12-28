import Foundation
import Testing
@testable import FreefallCore

@Suite struct ModelLibraryTests {
    static let status = Data("""
    {"final_ceiling": 30000000000, "load_seconds_per_gb_estimate": 0.4, "models": [
      {"id": "Whisper", "loaded": false, "estimated_size": 1000000000, "engine_type": "audio_stt"},
      {"id": "Qwen4", "loaded": true, "is_loading": false, "estimated_size": 20000000000, "engine_type": "vlm"},
      {"id": "drafter", "loaded": true, "is_helper": true, "engine_type": "batched"},
      {"id": "Big", "loaded": false, "estimated_size": 90000000000, "engine_type": "vlm"},
      {"id": "4B", "loaded": false, "estimated_size": 3000000000, "engine_type": "vlm"}]}
    """.utf8)

    @Test func readsTheEngineStatus() throws {
        let l = try #require(ModelLibrary.parseStatus(Self.status))
        #expect(l.canLoad)
        #expect(l.items.map(\.id) == ["4B", "Big", "Qwen4", "Whisper"], "助手模型不列，看不了屏幕的排最后")
        #expect(l.items.map { ModelLibrary.line($0, in: l) }
            == ["3.0 GB · Not loaded", "90.0 GB · Doesn't fit in memory", "20.0 GB · In memory", "1.0 GB · Can't see the screen, so it can't be used"])
        #expect(l.items.map { ModelLibrary.fits($0, in: l) } == [true, false, true, true])
        #expect(ModelLibrary.toUnload(for: "4B", in: l) == ["Qwen4"], "一次只放一个")
        #expect(ModelLibrary.toUnload(for: "Qwen4", in: l) == [])
        #expect(ModelLibrary.estimate(l.items[2], in: l) == 8)
    }

    /// 4090 的换挡台：叫它加载新的就行，不先卸，也没有卸载按钮。
    @Test func aSwappingServiceIsNeverUnloadedFirst() throws {
        let l = try #require(ModelLibrary.parseStatus(Data("""
        {"swaps": true, "note": "一次只放得下一个", "models": [{"id": "q", "loaded": true, "engine_type": "vlm"}, {"id": "m", "loaded": false, "engine_type": "vlm"}]}
        """.utf8)))
        #expect(l.swaps && l.canLoad && l.note == "一次只放得下一个")
        #expect(ModelLibrary.toUnload(for: "m", in: l) == [])
        #expect(try #require(ModelLibrary.parseStatus(Self.status)).swaps == false)
    }

    @Test func readsAPlainModelList() throws {
        let l = try #require(ModelLibrary.parseModels(Data("""
        {"data": [{"id": "text-only", "input_modalities": ["text"]}, {"id": "q", "modalities": {"input": ["text", "image"]}}, {"id": "llava"}]}
        """.utf8)))
        #expect(!l.canLoad)
        #expect(l.items.map(\.id) == ["llava", "q", "text-only"])
        #expect(l.items.map(\.sees) == [true, true, false])
        #expect(ModelLibrary.parseModels(Data("<html>".utf8)) == nil)
        #expect(ModelLibrary.parseStatus(Data("{\"data\": []}".utf8)) == nil)
    }

    @Test func takesOnlyAddressesTheBrainAccepts() {
        #expect(ModelLibrary.address(" 127.0.0.1:8000/ ") == "http://127.0.0.1:8000/v1")
        #expect(ModelLibrary.address("https://gpu.example.com/ai/v1/") == "https://gpu.example.com/ai/v1")
        #expect(ModelLibrary.address("192.168.1.20:8000") == nil, "没加密的外部地址会把画面明文传出去")
        #expect(ModelLibrary.address("") == nil)
    }

    @Test func saysWhyALoadFailed() {
        #expect(ModelLibrary.failure(status: 507, body: Data(#"{"detail":"need 90 GB"}"#.utf8)) == "Doesn't fit in memory (need 90 GB)")
        #expect(ModelLibrary.failure(status: 500, body: nil) == "Engine error 500")
    }

    @Test func expertAllowsTextOnlyAndShowsFriendlyLabel() throws {
        let l = try #require(ModelLibrary.parseModels(Data("""
        {"data": [{"id": "expert", "name": "DeepSeek V4.1 Flash", "input_modalities": ["text"]}]}
        """.utf8)))
        let item = try #require(l.items.first)
        #expect(item.label == "DeepSeek V4.1 Flash")
        #expect(!item.sees)
        #expect(ModelLibrary.line(item, in: l, needsVision: true).contains("Can't see the screen"))
        #expect(!ModelLibrary.line(item, in: l, needsVision: false).contains("Can't see the screen"))
        #expect(ModelLibrary.line(item, in: l, needsVision: false).contains("DeepSeek V4.1 Flash"))
    }

    @Test func parsesVoiceServerHealthAndModels() throws {
        let zHealth = Data(#"{"ok": true, "worker_loaded": false, "idle_timeout_seconds": 120, "available_voices": ["calm", "gentle"]}"#.utf8)
        let zModels = Data(#"{"data": [{"id": "zonos3-small"}]}"#.utf8)
        let z = try #require(ModelLibrary.parseVoice(health: zHealth, modelsData: zModels))
        #expect(z.ok && !z.loaded && z.canUnload && z.idleTimeoutSec == 120 && z.sampleRate == 44_100 && z.models == ["zonos3-small"])

        let vHealth = Data(#"{"ok": true, "voices": ["calm"], "rate": 48000, "vram_gb": 6.03}"#.utf8)
        let v = try #require(ModelLibrary.parseVoice(health: vHealth, modelsData: nil))
        #expect(v.ok && v.loaded && !v.canUnload && v.sampleRate == 48_000 && v.models == ["voxcpm2"])
        #expect(ModelLibrary.parseVoice(health: nil, modelsData: nil) == nil)
    }
}
