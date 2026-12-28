import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// 本机定制：输入框窗口。黄色按钮最小化到程序坞，绿色按钮放大和还原，拖边和角改大小。
/// 没改过大小时，高度跟着内容走；改过就一直用你定的大小，下次打开也一样。
final class CommandPanel: NSPanel {
    static let least = NSSize(width: 340, height: 320)
    private let defaults: UserDefaults
    private var before: NSRect?
    private var follows = false
    /// 放大、还原的动画也会报“正在改大小”，那不是你在拖。
    private var zooming = false
    /// 内容不滚动就能全放下的高度（PopoverView 量出来的）。
    private var natural: CGFloat = 0
    private var watch: [NSObjectProtocol] = []

    init(_ box: PopoverView, defaults: UserDefaults) {
        self.defaults = defaults
        super.init(contentRect: NSRect(origin: .zero, size: Self.least),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        var box = box
        box.resizable = true
        box.onNaturalHeight = { [weak self] h in
            guard let self, abs(self.natural - h) >= 1 else { return }
            self.natural = h
            self.fit()
        }
        let host = NSHostingView(rootView: box)
        host.sizingOptions = []  // 大小归窗口管，不让内容把它拽回去
        contentView = host
        title = L("米洛")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // 不进单独的全屏桌面：绿色按钮就是放大和还原。
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        setAccessibilityLabel(L("米洛命令框"))
        contentMinSize = Self.least
        // 系统自己的放大会去找分屏菜单，这里直接用下面的 zoom。
        standardWindowButton(.zoomButton)?.target = self
        standardWindowButton(.zoomButton)?.action = #selector(zoom(_:))
        if let s = Self.savedSize(defaults) { followContent(false); setContentSize(s) } else { followContent(true) }
        host.layoutSubtreeIfNeeded()  // 先量好再摆位置
        let c = NotificationCenter.default
        watch = [
            c.addObserver(forName: NSWindow.willStartLiveResizeNotification, object: self, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.zooming == false { self?.followContent(false) } }
            },
            c.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: self, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.zooming == false { self?.keepSize() } }
            },
        ]
    }

    deinit { watch.forEach(NotificationCenter.default.removeObserver) }

    static func savedSize(_ d: UserDefaults) -> NSSize? {
        guard let a = d.array(forKey: "commandPanelSize") as? [Double], a.count == 2 else { return nil }
        return NSSize(width: max(a[0], least.width), height: max(a[1], least.height))
    }

    func keepSize() {
        before = nil
        defaults.set([Double(frame.width), Double(frame.height)], forKey: "commandPanelSize")
    }

    /// 窗口高度跟不跟着内容变。
    func followContent(_ on: Bool) {
        follows = on
        fit()
    }

    private func fit() {
        guard follows, natural > 0 else { return }
        // 顶边不动，往下长。
        let old = frame, h = max((natural + (contentView?.safeAreaInsets.top ?? 0)).rounded(.up), Self.least.height)
        let r = NSRect(x: old.minX, y: old.maxY - h, width: 360, height: h)
        guard r != old else { return }
        setFrame(isVisible ? CommandBox.clamped(r, to: screen?.visibleFrame ?? r) : r, display: true)
    }

    /// 绿色按钮：放大到半个屏幕宽、整个可用高度；再点一下回到原来的大小和位置。
    override func zoom(_ sender: Any?) {
        guard let v = (screen ?? NSScreen.main)?.visibleFrame, !zooming else { return }
        zooming = true
        defer { zooming = false }
        if let b = before {
            before = nil
            setFrame(CommandBox.clamped(b, to: v), display: true, animate: sender != nil)
            if Self.savedSize(defaults) == nil { followContent(true) }
            return
        }
        before = frame
        followContent(false)
        let w = max(frame.width, (v.width / 2).rounded())
        setFrame(CommandBox.clamped(NSRect(x: frame.midX - w / 2, y: v.minY, width: w, height: v.height), to: v),
                 display: true, animate: sender != nil)
    }

    override var isZoomed: Bool { before != nil }
}
