import Foundation
import Testing
@testable import FreefallCore

@Suite struct HelperFileTests {
    @Test func whatTheSettingsWriteIsReadBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = HelperFile(directory: dir)
        #expect(file.load() == Helpers())
        var h = Helpers(expert: .init(url: "https://a.example/v1", model: "big"), tools: [.init(name: "t", command: "/usr/bin/python3 /x y.py")], singing: .init(voice: "gentle"))
        h.tools?[0].on = false
        try file.save(h)
        #expect(file.load() == h)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func onlyEncryptedOrLocalAddressesAreTaken() {
        #expect(Helpers.Tools(name: "", line: "https://mcp.example/sse")?.name == "mcp.example")
        #expect(Helpers.Tools(name: "箱", line: " npx -y some-server ")?.command == "npx -y some-server")
        #expect(Helpers.Tools(name: "x", line: "http://127.0.0.1:9000/mcp")?.url != nil)
        for bad in ["", "http://192.168.1.2/mcp", "ftp://a.example"] { #expect(Helpers.Tools(name: "x", line: bad) == nil) }
    }

    @Test func theBrainGetsTheExpertsKeyAndNoOther() {
        #expect(Helpers().expertKeyAccount == nil)
        #expect(Helpers(expert: .init(spec: "anthropic:claude-opus-5-6")).expertKeyAccount == "ANTHROPIC_API_KEY")
        #expect(Helpers(expert: .init(spec: "chatgpt:default")).expertKeyAccount == nil)
        #expect(Helpers(expert: .init(url: "https://a.example/v1", model: "m")).expertKeyAccount == Helpers.ownServerKey)
        #expect(BrainLaunch.brainKeyAccounts(provider: "演示", liveProvider: "x", expert: Helpers.ownServerKey) == ["OPENAI_API_KEY", Helpers.ownServerKey])
        // 从外壳带进来的同名变量不算数。
        #expect(BrainLaunch.childEnvironment(base: [Helpers.ownServerKey: "stale"], keys: [:])[Helpers.ownServerKey] == nil)
    }
}

@Suite struct EarsFileTests {
    @Test func theBrainCanReadHowLongToListenOn() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try EarsFile(stay: 60, sameVoice: false).save(in: dir)
        let d = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("ears.json"))) as? [String: Any]
        #expect(d?["stay"] as? Int == 60 && d?["same_voice"] as? Bool == false)
        #expect(EarsFile.choices.contains(EarsFile.usual))
    }
}
