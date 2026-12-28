import AppKit
import SwiftUI
import Testing
@testable import FreefallApp

/// The Settings and History windows can be made larger, and every Settings
/// page scrolls to its end.
@Suite(.serialized) @MainActor struct SettingsWindowTests {
    static func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    static func sample() -> AppState {
        Shots.isolateSettings(store: UserDefaults(suiteName: "ai.freefall.app.settings-window-tests"))
        return Shots.sample()
    }

    static func scrollViews(_ v: NSView) -> [NSScrollView] {
        (v as? NSScrollView).map { [$0] } ?? [] + v.subviews.flatMap(scrollViews)
    }

    /// The page beside the sidebar: the widest scroll view.
    static func page(_ w: NSWindow) -> NSScrollView? {
        scrollViews(w.contentView!).max { $0.frame.width < $1.frame.width }
    }

    @Test(arguments: ["settings", "history"]) func opensLargeEnoughAndResizes(_ name: String) throws {
        let w = AppWindows.make(name, state: Self.sample())
        defer { w.close() }
        w.orderFrontRegardless()
        Self.pump(0.3)
        let room = NSScreen.main?.visibleFrame.height ?? 900
        #expect(w.styleMask.contains(.resizable))
        #expect(w.contentView!.frame.width >= 760)
        #expect(w.contentView!.frame.height >= min(560, room - 20))
        #expect(w.frame.height <= room)
        for size in [NSSize(width: 1000, height: 620), NSSize(width: 720, height: 480)] {
            w.setContentSize(size)
            Self.pump(0.2)
            #expect(w.contentView!.frame.size == size)
            #expect(try #require(Self.page(w)).frame.width > size.width * 0.6)
        }
    }

    @Test(arguments: SettingsView.Pane.allCases) func everyPageScrollsToItsEnd(_ pane: SettingsView.Pane) throws {
        let state = Self.sample()
        let w = AppWindows.make("settings", state: state)
        defer { w.close() }
        w.contentViewController = NSHostingController(rootView: SettingsView(state: state, pane: pane))
        w.setContentSize(NSSize(width: 700, height: 440))
        w.orderFrontRegardless()
        Self.pump(0.4)
        let s = try #require(Self.page(w))
        // A two-finger swipe the way a trackpad sends it: began, changed, ended.
        for i in 0...12 {
            let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                         wheel1: i == 12 ? 0 : -300, wheel2: 0, wheel3: 0))
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : i == 12 ? 4 : 2)
            s.scrollWheel(with: try #require(NSEvent(cgEvent: e)))
            Self.pump(0.016)
        }
        Self.pump(0.5)
        let bottom = try #require(s.documentView).frame.height
        #expect(s.contentView.bounds.maxY >= bottom - 1, "\(pane.rawValue)")
    }
}
