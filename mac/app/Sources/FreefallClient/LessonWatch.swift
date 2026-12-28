import AppKit
import FreefallCore

/// 学习模式（本机定制）：用户亲手做一遍时，报告点了哪个控件、在哪个输入框里打了字、按了什么快捷键。
/// 只在大脑说 `learn.state watching` 时开着。密码框只报“没看”，普通按键一个也不报。
final class LessonWatch {
    private let send: (LearnSaw) -> Void
    private let allowed: (pid_t) -> Bool
    private let now: () -> Double
    private let work = DispatchQueue(label: "freefall.learn")
    private var observer: NSObjectProtocol?
    private var pause: DispatchWorkItem?
    private var typing = false
    private var down: CGPoint?
    private var lastScroll = -10.0

    static let typingPause = 0.7, dragSlack: CGFloat = 12

    /// `allowed`：专看一个应用时，别的应用不看。
    init(now: @escaping () -> Double, allowed: @escaping (pid_t) -> Bool, send: @escaping (LearnSaw) -> Void) {
        self.now = now
        self.allowed = allowed
        self.send = send
    }

    func start() {
        appeared(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            self?.appeared(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        pause?.cancel()
    }

    private func appeared(_ app: NSRunningApplication?) {
        guard let app, ours(app.processIdentifier) else { return }
        ElementReader.enableElectronAccessibility(app.processIdentifier)
        send(LearnSaw("app", app: app.localizedName, bundle: app.bundleIdentifier, at: now()))
    }

    private func ours(_ pid: pid_t) -> Bool { pid != getpid() && allowed(pid) }

    /// 一个鼠标或键盘事件（主线程）。读控件要问别的应用，放到自己的队列上。
    func saw(_ type: CGEventType, _ event: CGEvent) {
        let p = event.location, at = now()
        switch type {
        case .leftMouseDown, .rightMouseDown:
            finishTyping()  // 输入框马上要失去焦点
            down = p
            let clicks = event.getIntegerValueField(.mouseEventClickState)
            guard clicks <= 2 else { return }
            let what = type == .rightMouseDown ? "right" : clicks == 2 ? "double" : "click"
            work.async { [weak self] in self?.pointed(what, p, at) }
        case .leftMouseUp:
            guard let from = down else { return }
            down = nil
            if hypot(p.x - from.x, p.y - from.y) > Self.dragSlack { work.async { [weak self] in self?.pointed("drag", p, at) } }
        case .scrollWheel:
            guard at - lastScroll > 1 else { return }
            lastScroll = at
            send(LearnSaw("scroll", at: at))
        case .keyDown:
            key(event, at)
        default: break
        }
    }

    private func key(_ event: CGEvent, _ at: Double) {
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let chars = NSEvent(cgEvent: event)?.charactersIgnoringModifiers ?? ""
        guard let name = Self.shortcut(code: code, flags: event.flags, chars: chars) else {
            typing = true
            pause?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.finishTyping() }
            pause = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.typingPause, execute: w)
            return
        }
        if typing, Self.choosing.contains(code), event.flags.isDisjoint(with: [.maskCommand, .maskControl]) { return }  // 输入法选字
        finishTyping()
        work.async { [weak self] in
            guard let self, let app = NSWorkspace.shared.frontmostApplication, self.ours(app.processIdentifier) else { return }
            self.send(LearnSaw("key", label: name, app: app.localizedName, bundle: app.bundleIdentifier, at: at))
        }
    }

    static let named: [UInt16: String] = [36: L("回车"), 76: L("回车"), 48: "Tab", 53: "Esc", 49: L("空格"), 51: L("删除"), 117: L("向前删除"),
                                          123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: L("上一页"), 121: L("下一页")]
    static let choosing: Set<UInt16> = [123, 124, 125, 126, 116, 121]

    /// 快捷键和回车这类键叫什么；nil = 普通打字，不报按了哪个键。
    static func shortcut(code: UInt16, flags: CGEventFlags, chars: String) -> String? {
        var s = ""
        if flags.contains(.maskControl) { s += "⌃" }
        if flags.contains(.maskAlternate) { s += "⌥" }
        if flags.contains(.maskShift) { s += "⇧" }
        if flags.contains(.maskCommand) { s += "⌘" }
        let combo = flags.contains(.maskCommand) || flags.contains(.maskControl)
        if let n = named[code] { return !combo && (code == 49 || code == 51 || code == 117) ? nil : combo || s == "⇧" ? s + n : n }
        if (chars.unicodeScalars.first?.value).map({ (0xF704...0xF726).contains($0) }) == true {
            return s + "F\(chars.unicodeScalars.first!.value - 0xF703)"
        }
        return combo && !chars.isEmpty ? s + chars.uppercased() : nil
    }

    /// 打字停下来了：看输入框现在是什么样。
    private func finishTyping() {
        pause?.cancel()
        guard typing else { return }
        typing = false
        let at = now()
        work.async { [weak self] in
            guard let self, let app = NSWorkspace.shared.frontmostApplication, self.ours(app.processIdentifier) else { return }
            var e = LearnSaw("type", app: app.localizedName, bundle: app.bundleIdentifier, at: at)
            if let f = AXNode.application(pid: app.processIdentifier).focused {
                e.label = Self.fieldName(f)
                e.text = f.isSecure || !(f.isText || f.role == "AXWebArea") ? nil : f.value.map { $0.count > 200 ? "…" + $0.suffix(100) : $0 }
            }
            self.send(e)
        }
    }

    private func pointed(_ what: String, _ p: CGPoint, _ at: Double) {
        let hit = AXNode.systemWide.element(at: p)
        guard let pid = hit?.pid ?? Apps.pidAt(p), ours(pid) else { return }
        let app = NSRunningApplication(processIdentifier: pid)
        send(LearnSaw(what, label: hit.map(Self.label) ?? "", app: app?.localizedName, bundle: app?.bundleIdentifier,
                      x: Double(p.x), y: Double(p.y), at: at))
    }

    // MARK: 控件叫什么

    private static func first(_ s: [String?]) -> String? {
        s.lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    static func fieldName(_ n: AXNode) -> String {
        first([n.title, n.label, n.string("AXPlaceholderValue"), n.node(kAXTitleUIElementAttribute)?.value]) ?? ""
    }

    private static func words(_ n: AXNode, _ depth: Int = 0) -> String? {
        if n.isSecure { return nil }
        if let s = first([n.title, n.label, n.role == "AXStaticText" ? n.value : nil]) { return s }
        guard depth < 3 else { return nil }
        let inside = n.children.prefix(8).compactMap { words($0, depth + 1) }
        return inside.isEmpty ? nil : inside.prefix(3).joined(separator: " ")
    }

    private static let plain: Set<String> = ["AXStaticText", "AXImage", "AXRow", "AXCell", "AXHeading"]
    private static let ends: Set<String> = ["AXWindow", "AXApplication", "AXWebArea", "AXScrollArea", "AXSplitGroup", "AXToolbar"]

    /// 点到的那个东西上写着什么；从点到的地方往外找，找到能按的那一层为止。"" = 没有名字，只能看图。
    static func label(_ hit: AXNode) -> String {
        var near = ""
        var node: AXNode? = hit
        for _ in 0..<6 {
            guard let n = node, !ends.contains(n.role) else { break }
            if n.isSecure { return L("密码框") }
            if n.isText { return fieldName(n) + L("（输入框）") }
            if n.isPressable, let s = words(n) ?? first([n.string(kAXHelpAttribute)]) {
                return String(s.prefix(60)) + (n.role == "AXMenuBarItem" ? L("（菜单栏）") : n.role == "AXMenuItem" ? L("（菜单项）") : "")
            }
            if near.isEmpty, plain.contains(n.role), let s = words(n) { near = s }
            node = n.parent
        }
        return String(near.prefix(60))
    }
}
