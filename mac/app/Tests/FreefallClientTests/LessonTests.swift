import AppKit
import Foundation
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// 学习模式：看用户怎么做、做法文件、中文的“记住……”。不发系统事件，不碰真的 ~/.freefall。
@Suite struct LessonTests {
    @Test func onlyShortcutsAndNamedKeysAreReported() {
        #expect(LessonWatch.shortcut(code: 45, flags: .maskCommand, chars: "n") == "⌘N")
        #expect(LessonWatch.shortcut(code: 21, flags: [.maskCommand, .maskShift], chars: "$") == "⇧⌘$")
        #expect(LessonWatch.shortcut(code: 36, flags: [], chars: "\r") == "Return")
        #expect(LessonWatch.shortcut(code: 36, flags: .maskCommand, chars: "\r") == "⌘Return")
        #expect(LessonWatch.shortcut(code: 53, flags: [], chars: "\u{1b}") == "Esc")
        #expect(LessonWatch.shortcut(code: 96, flags: [], chars: "\u{F708}") == "F5")
        // 普通打字：不说按了哪个键。
        #expect(LessonWatch.shortcut(code: 0, flags: [], chars: "a") == nil)
        #expect(LessonWatch.shortcut(code: 0, flags: .maskShift, chars: "A") == nil)
        #expect(LessonWatch.shortcut(code: 0, flags: .maskAlternate, chars: "å") == nil)
        #expect(LessonWatch.shortcut(code: 49, flags: [], chars: " ") == nil)
        #expect(LessonWatch.shortcut(code: 51, flags: [], chars: "\u{7f}") == nil)
    }

    @Test func lessonsAreReadAndDeleted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("freefall-lessons-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = LessonFile(directory: dir)
        #expect(f.load().isEmpty)
        // 大脑写出来的样子（lessons.py）。
        let json = #"{"version": 1, "lessons": [{"text": "发日报\n应用：微信\n步骤：\n1. 点「发送」", "id": "a1", "at": 1800000000.5}, {"text": "关灯", "id": "b2", "at": 1}]}"#
        try Data(json.utf8).write(to: f.url)
        #expect(f.load().map(\.title) == ["发日报", "关灯"])
        #expect(f.load()[0].details == "应用：微信\n步骤：\n1. 点「发送」")
        try f.remove("a1")
        #expect(f.load().map(\.id) == ["b2"])
        let mode = try (FileManager.default.attributesOfItem(atPath: f.url.path)[.posixPermissions] as! NSNumber).intValue
        #expect(mode & 0o777 == 0o600)
    }

    @Test func chinesePreferences() {
        let kept = [
            "记住我用夸克搜索": "我用夸克搜索", "米洛，你记住，发消息前先问我。": "发消息前先问我",
            "请记住了：我妈叫王芳": "我妈叫王芳", "别忘了我周五不上班": "我周五不上班",
            "以后回我短一点": "以后回我短一点", "米洛，下次先看日历": "下次先看日历", "我不喜欢深色模式": "我不喜欢深色模式",
            "叫我老王就行": "叫我老王就行", "不要再自动播放了": "不要再自动播放了",
        ]
        for (said, want) in kept { #expect(MemoryStore.statedPreference(in: said) == want, "\(said)") }
        for said in ["打开计算器", "以后再说吧", "记住了吗", "我叫", "帮我找一下以后要用的文件", "下次吧"] {
            #expect(MemoryStore.statedPreference(in: said) == nil, "\(said)")
        }
        #expect(MemoryStore.clean("记住我的密码是 abcd1234") == nil)
        #expect(MemoryStore.clean("记住卡号 4111 1111 1111 1111") == nil)
        #expect(MemoryStore.clean("输入密码的时候停下来") != nil)
    }

    @Test func aPreferenceCanBeForgotten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("freefall-memory-\(UUID().uuidString)/m")
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        let m = MemoryStore(directory: dir)
        m.record(task: "记住我用夸克搜索")
        m.record(task: "以后回我短一点")
        #expect(m.contents.preferences.map(\.text) == ["以后回我短一点", "我用夸克搜索"])
        // 设置页给的是从盘上读的，时间只到秒。
        m.remove(m.load().preferences[0])
        #expect(m.contents.preferences.map(\.text) == ["我用夸克搜索"])
        let kept = MemoryStore(directory: dir).contents
        #expect(kept.preferences.map(\.text) == ["我用夸克搜索"] && kept.tasks.map(\.text) == ["记住我用夸克搜索"])
    }

    @Test func learningNeedsTheInputTap() {
        let s = ClientSession(config: SessionConfig())
        #expect(!s.capabilities.contains("learn"))
        s.tap = UserInputTap(clock: s.clock)
        #expect(s.capabilities.contains("learn"))
        var heard: [String] = []
        s.events.learning = { heard.append($0) }
        s.learn("watching")
        #expect(s.watcher != nil && s.tap?.onUserEvent != nil)
        s.learn("watching")
        s.learn("writing")
        #expect(s.watcher == nil && s.tap?.onUserEvent == nil)
        s.learn("off")
        #expect(heard == ["watching", "watching", "writing", "off"])
    }
}
