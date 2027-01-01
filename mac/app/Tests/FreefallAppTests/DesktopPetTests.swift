import AppKit
import FreefallClient
import SwiftUI
import Testing
@testable import FreefallApp

/// 桌面小气泡：点、按住、拖、右键，以及永远拖不出屏幕。
@Suite(.serialized) @MainActor struct DesktopPetTests {
    static func pump(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func pet() async -> (DesktopPet, AppState) {
        let store = UserDefaults(suiteName: "ai.freefall.app.pet-tests")!
        store.removePersistentDomain(forName: "ai.freefall.app.pet-tests")
        let s = AppState(store: store)
        s.quietSessions = true
        let p = DesktopPet(state: s)
        await pump(0.2)
        return (p, s)
    }

    static func event(_ t: NSEvent.EventType, _ p: DesktopPet) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: CGPoint(x: 42, y: 42), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: p.body.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func aShortPressIsAClickAndAHoldIsNot() async throws {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        var clicks = 0
        p.onClick = { clicks += 1 }
        let v = try #require(p.body.contentView as? PetHostingView)
        v.mouseDown(with: Self.event(.leftMouseDown, p))
        #expect(p.look.pressed)
        v.mouseUp(with: Self.event(.leftMouseUp, p))
        #expect(clicks == 1 && !p.look.pressed)
        // 没同意过条款时按住：会走 startListening，但不会当成点击。
        s.showDisclosure = {}
        v.mouseDown(with: Self.event(.leftMouseDown, p))
        await Self.pump(DesktopPet.holdSeconds + 0.15)
        #expect(s.needsDisclosure)
        v.mouseUp(with: Self.event(.leftMouseUp, p))
        #expect(clicks == 1)
    }

    @Test func itCannotLeaveTheScreen() async {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        for to in [CGPoint(x: -900, y: -900), CGPoint(x: 9_000, y: 9_000), CGPoint(x: 700, y: -690)] {
            p.moved(to: to)
            #expect(NSScreen.screens.contains { $0.visibleFrame.contains(p.body.frame) })
        }
        p.dropped()
        #expect(DesktopPet.savedOrigin(s.defaults) == p.body.frame.origin)
        // 存下的位置在一块已经拔掉的屏幕上：回到还在的屏幕里。
        let screen = CGRect(x: 0, y: 81, width: 1470, height: 842)
        let back = DesktopPet.inside(CGRect(x: 3_000, y: 1_500, width: 84, height: 84), screens: [screen])
        #expect(screen.contains(CGRect(origin: back, size: CGSize(width: 84, height: 84))))
        // 字永远朝屏幕里面。
        p.moved(to: CGPoint(x: 9_000, y: 300))
        #expect(!p.look.tailOnLeft)
        p.moved(to: CGPoint(x: 0, y: 300))
        #expect(p.look.tailOnLeft)
    }

    /// 真的挪动鼠标来拖（光标搬动不需要权限）。
    @Test func draggingItWithTheMouseMovesIt() async throws {
        let (p, _) = await Self.pet()
        defer { p.show(false) }
        var clicks = 0
        p.onClick = { clicks += 1 }
        let v = try #require(p.body.contentView as? PetHostingView), top = try #require(NSScreen.screens.first).frame.maxY
        p.moved(to: CGPoint(x: 400, y: 300))
        let start = p.body.frame.origin
        func warp(_ x: CGFloat, _ y: CGFloat) async {
            CGWarpMouseCursorPosition(CGPoint(x: x, y: top - y))
            for _ in 0..<40 where hypot(NSEvent.mouseLocation.x - x, NSEvent.mouseLocation.y - y) > 1 { await Self.pump(0.025) }
        }
        await warp(start.x + 42, start.y + 42)
        v.mouseDown(with: Self.event(.leftMouseDown, p))
        for i in 1...6 {
            await warp(start.x + 42 + CGFloat(i) * 20, start.y + 42 + CGFloat(i) * 10)
            v.mouseDragged(with: Self.event(.leftMouseDragged, p))
        }
        v.mouseUp(with: Self.event(.leftMouseUp, p))
        #expect(abs(p.body.frame.minX - start.x - 120) <= 1 && abs(p.body.frame.minY - start.y - 60) <= 1)
        #expect(clicks == 0)
    }

    @Test func clicksGoThroughItWhileFreefallDrives() async {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        s.driveConsent = true
        s.mode = .drive
        s.overlay.model.set(state: .working)
        await Self.pump(0.1)
        #expect(p.body.ignoresMouseEvents && OwnWindows.snapshot().clickThrough.contains(p.body.windowNumber))
        s.overlay.model.set(state: .paused)
        await Self.pump(0.1)
        #expect(!p.body.ignoresMouseEvents && !OwnWindows.snapshot().clickThrough.contains(p.body.windowNumber))
        s.mode = .background
        s.overlay.model.set(state: .working)
        await Self.pump(0.1)
        #expect(!p.body.ignoresMouseEvents)
    }

    /// 拖到边上：贴住，闲三秒缩进去；有事、有字、鼠标过来就出来。
    @Test func itTucksIntoTheEdgeWhenIdle() async throws {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        let v = try #require(NSScreen.main).visibleFrame
        p.moved(to: CGPoint(x: v.midX, y: v.midY))
        #expect(p.look.edge == 0 && !DesktopPet.mayTuck(p.look))
        for (x, edge) in [(v.maxX - p.body.frame.width - 30, 1.0), (v.minX + 30, -1.0)] {
            p.moved(to: CGPoint(x: x, y: v.midY))
            p.dropped()
            #expect(p.look.edge == edge && (edge > 0 ? p.body.frame.maxX == v.maxX : p.body.frame.minX == v.minX))
        }
        await Self.pump(DesktopPet.tuckSeconds + 0.6)
        #expect(p.look.tucked)
        p.look.hover = true
        await Self.pump(0.3)
        #expect(!p.look.tucked)
        p.look.hover = false
        await Self.pump(DesktopPet.tuckSeconds + 0.6)
        #expect(p.look.tucked)
        s.overlay.model.set(state: .working)
        await Self.pump(0.3)
        #expect(!p.look.tucked && !p.look.text.isEmpty)
    }

    /// 实时模式光听着也缩，听见声音才出来；学习时要让你点得到它，不缩。
    @Test func liveListeningCountsAsIdle() {
        let l = DesktopPet.Look()
        (l.edge, l.state, l.live) = (1, .listening, true)
        #expect(DesktopPet.mayTuck(l))
        l.level = 0.5
        #expect(!DesktopPet.mayTuck(l))
        (l.level, l.learning) = (0, true)
        #expect(!DesktopPet.mayTuck(l))
        (l.learning, l.live) = (false, false)
        #expect(!DesktopPet.mayTuck(l))
    }

    @Test func itShowsWhatWasSaidAndGoesAway() async {
        let (p, s) = await Self.pet()
        #expect(s.overlay.model.petShown && Set(OwnWindows.pet()) == Set([p.body, p.bubble].map { UInt32($0.windowNumber) }))
        s.overlay.model.say("一年有春夏秋冬四个季节。")
        await Self.pump(0.1)
        #expect(p.look.text == "一年有春夏秋冬四个季节。" && p.look.kind == .said)
        s.overlay.model.set(state: .thinking)
        await Self.pump(0.1)
        #expect(p.look.text == "一年有春夏秋冬四个季节。")  // 话没看完，不被状态盖掉
        #expect(DesktopPet.seconds(String(repeating: "字", count: 40), yours: false) == 11)
        s.showPet = false
        await Self.pump(0.1)
        #expect(!p.body.isVisible && !s.overlay.model.petShown && OwnWindows.pet().isEmpty)
        #expect(!AppState(store: s.defaults).showPet)
    }

    /// 出错和“空闲”几乎同时到：以前只闪一下“出错了”，看不到原因，还可能收不掉。
    @Test func anErrorSaysWhyAndGoesAwayByItself() async {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        let m = s.overlay.model
        m.set(state: .thinking)
        await Self.pump(0.1)
        m.showError("It is down")
        m.setLabel("Idle")
        await Self.pump(1)
        #expect(p.look.text == "It is down" && p.look.kind == .problem && p.bubble.alphaValue == 1)
        await Self.pump(5)
        #expect(p.look.text.isEmpty && p.bubble.alphaValue == 0)
    }

    @Test func clickingItOrStartingAgainClearsTheError() async throws {
        let (p, s) = await Self.pet()
        defer { p.show(false) }
        let m = s.overlay.model
        let v = try #require(p.body.contentView as? PetHostingView)
        m.showError("The model is down")  // 状态还停在出错上也收得掉
        await Self.pump(0.2)
        #expect(p.look.kind == .problem)
        v.mouseDown(with: Self.event(.leftMouseDown, p))
        v.mouseUp(with: Self.event(.leftMouseUp, p))
        await Self.pump(0.2)
        #expect(p.look.text.isEmpty)
        m.setLabel("Idle")
        m.showError("The model is down")
        m.setLabel("Idle")
        await Self.pump(0.2)
        m.setLabel("Thinking")
        await Self.pump(0.2)
        #expect(p.look.kind == .status && !p.look.text.isEmpty && p.look.text != "The model is down")
        m.setLabel("Idle")
        await Self.pump(0.8)
        #expect(p.look.text.isEmpty)
    }

    /// 不管字是怎么留下来的，闲着就会收。
    @Test func aLeftoverStatusNeverStays() async {
        let (p, _) = await Self.pet()
        defer { p.show(false) }
        (p.look.kind, p.look.text) = (.status, "Something went wrong")
        await Self.pump(1)
        #expect(p.look.text.isEmpty)
    }
}
