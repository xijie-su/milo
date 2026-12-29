import Foundation
import Testing
@testable import FreefallCore

/// 大脑写、设置里改的小文件：自动化任务和长记忆。
@Suite struct MiloFileTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("milo-file-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    @Test func automationsAreShownSwitchedRunAndDeleted() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("automations.json")
        try Data("""
        {"version":1,"automations":[
         {"id":"a1","title":"看热搜","task":"x","steps":["打开","念"],"at":"08:00","days":[0,4],"next":1798588800,"on":true,"runs":3,"fails":0,"ok":true,"result":"念完了","lesson":"q1","made":1.5},
         {"id":"b2","title":"吃药","say":"该吃药了","next":1798588800.5,"on":false},
         {"id":"c3","title":"坏的"}]}
        """.utf8).write(to: url)
        let file = AutomationFile(directory: folder), all = file.load()
        #expect(all.map(\.id) == ["a1", "b2"] && all[0].learned && all[0].days == [0, 4] && all[0].when.hasSuffix(" 08:00") && all[0].when.count > 6)
        #expect(all[0].state.contains("念完了") && all[1].steps == ["该吃药了"] && all[1].at == nil && !all[1].on)
        try file.set("a1", on: false)
        #expect(!file.load()[0].on)
        try file.set("a1", on: true)
        try file.run("a1")
        let raw = try #require(MiloFile(url: url).rows("automations").first)
        #expect(raw["renew"] as? Bool == true && raw["run"] as? Bool == true && raw["task"] as? String == "x" && raw["made"] as? Double == 1.5)
        #expect(file.load()[0].waiting)
        try file.remove("b2")
        #expect(file.load().map(\.id) == ["a1"] && MiloFile(url: url).rows("automations").count == 2)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func longMemoryIsShownAndDeleted() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = LongMemoryFile(directory: folder)
        #expect(file.facts().isEmpty && file.past == 0 && file.bytes == 0)
        try file.clear()
        try Data(#"{"facts":[{"id":"1","text":"对花生过敏","at":1.5},{"id":"2","text":"叫老苏","at":2}],"past":[{"ask":"a","answer":"b","at":1,"done":true}]}"#.utf8)
            .write(to: folder.appendingPathComponent("long-memory.json"))
        #expect(file.facts().map(\.text) == ["对花生过敏", "叫老苏"] && file.past == 1 && file.bytes > 100)
        try file.remove("1")
        #expect(file.facts().map(\.id) == ["2"] && file.past == 1)
        try file.clear()
        #expect(file.facts().isEmpty)
    }
}
