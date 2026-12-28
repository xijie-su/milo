import AppKit
import SwiftUI
import Testing
@testable import FreefallApp

/// 输入框窗口：能最小化、能拉大拉小、绿色按钮放大再还原，大小记得住。
@Suite(.serialized) @MainActor struct CommandPanelTests {
    static func state() -> AppState {
        let d = UserDefaults(suiteName: "ai.freefall.app.panel-tests")!
        d.removePersistentDomain(forName: "ai.freefall.app.panel-tests")
        let s = AppState(store: d)
        s.quietSessions = true
        return s
    }

    static func panel(_ s: AppState) async -> CommandPanel {
        let p = CommandPanel(PopoverView(state: s, maximumHeight: 800), defaults: s.defaults)
        p.orderFrontRegardless()
        await settle()
        return p
    }

    static func settle() async { try? await Task.sleep(nanoseconds: 300_000_000) }

    /// 等窗口大小半秒没再变；一起跑的测试多时，内容排好得晚，固定等 0.3 秒会量早了。
    static func still(_ p: NSWindow) async {
        var last = p.frame, since = Date()
        let end = Date().addingTimeInterval(8)
        while Date() < end, Date().timeIntervalSince(since) < 0.5 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if p.frame != last { (last, since) = (p.frame, Date()) }
        }
    }

    @Test func allThreeButtonsWork() async throws {
        let s = Self.state(), p = await Self.panel(s)
        let early = p.frame.size
        await Self.still(p)
        defer { p.close() }
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            #expect(p.standardWindowButton(b)?.isEnabled == true)
        }
        let small = p.frame
        #expect(small.width == 360 && small.height > 250 && small.height < 700)
        let room = try #require(p.screen).visibleFrame
        p.standardWindowButton(.zoomButton)?.performClick(nil)
        await Self.settle(); await Self.settle()
        #expect(p.isZoomed && p.frame.height == room.height && p.frame.width >= room.width / 2 - 1)
        p.zoom(nil)
        await Self.still(p)
        #expect(!p.isZoomed && p.frame.size == small.size, "刚打开 \(early)，停稳 \(small.size)，还原后 \(p.frame.size)")
    }

    @Test func itOpensAtTheSizeTheUserChose() async {
        let s = Self.state(), p = await Self.panel(s)
        p.followContent(false)  // 拖边开始
        p.setContentSize(NSSize(width: 520, height: 600))
        p.keepSize()            // 拖边结束
        await Self.settle()
        #expect(p.frame.size == NSSize(width: 520, height: 600))
        s.answer = String(repeating: "很长的回答。", count: 200)
        await Self.settle()
        #expect(p.frame.size == NSSize(width: 520, height: 600))  // 内容变多不改你定的大小
        p.close()
        let again = await Self.panel(s)
        #expect(again.frame.size == NSSize(width: 520, height: 600))
        again.close()
    }

    @Test func untouchedItGrowsWithTheAnswer() async {
        let s = Self.state(), p = await Self.panel(s)
        defer { p.close() }
        let h = p.frame.height
        // 默认大小正好放得下，不用滚动（标题栏那一截也算上）。
        func scroller(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap(scroller).first }
        if let box = p.contentView.flatMap(scroller), let doc = box.documentView {
            #expect(doc.frame.height <= box.contentView.bounds.height + 1)
        }
        s.answer = String(repeating: "很长的回答。", count: 40)
        await Self.settle()
        #expect(p.frame.height > h + 40 && p.frame.width == 360)
    }
}
