import AppKit
import Combine
import FreefallClient
import FreefallCore
import SwiftUI

/// 桌面上的米洛：一位秘书的三维头像，会说话、有表情。点一下打开输入框，按住说话，拖动挪地方，右键出菜单；
/// 听到的、说的话显示在旁边。拖到屏幕左右边上，闲下来就缩进去半张脸，和手机上一样。
/// 只听 `AppState`，不自己做任何操作。
@MainActor final class DesktopPet: NSObject {
    /// 圆圈的直径，和右键菜单、设置里的叫法。窗口比圈大一圈，头发和声波圈才放得下。
    nonisolated static let sizes: [(name: String, face: Double)] = [(L("小"), 70), (L("中"), 112), (L("大"), 180)]
    nonisolated static func side(_ face: CGFloat) -> CGFloat { (face * 1.48).rounded() }
    static let bubbleSize = CGSize(width: 300, height: 170)
    static let holdSeconds = 0.3, dragSlack: CGFloat = 4
    /// 离边这么近就贴上去；贴着边闲这么多秒就缩进去。
    static let snap: CGFloat = 40, tuckSeconds = 3.0

    final class Look: ObservableObject {
        @Published var state: BuddyState = .idle
        @Published var level = 0.0
        @Published var speaking = false
        @Published var live = false
        @Published var learning = false
        @Published var pressed = false
        @Published var hover = false
        @Published var who = Secretary.first
        @Published var face = CGFloat(DesktopPet.sizes[1].face)
        /// 鼠标在它的哪个方向：-1…1，右、下为正。眼睛会跟着看。
        @Published var gaze = SIMD2<Double>(0, 0)
        /// 这句话该笑着说还是抱歉地说。
        @Published var tone = 0.0
        /// 贴着哪边：-1 左，1 右，0 没贴边。
        @Published var edge = 0.0
        @Published var tucked = false
        @Published var text = ""
        @Published var kind = Kind.status
        @Published var tailOnLeft = true
    }

    /// 旁边那段字是谁的：米洛说的、听到你说的、哪里没成，还是正在做什么。
    enum Kind { case said, heard, problem, status }

    let look = Look()
    let state: AppState
    let body: NSPanel
    let bubble: NSPanel
    var onClick: () -> Void = {}
    var menu: () -> NSMenu = { NSMenu() }
    private var watch: Set<AnyCancellable> = []
    private var tick: Timer?
    private var textUntil = Date.distantPast
    /// 闲下来后，状态字到这时就收。
    private var fadeAt: Date?
    /// 字收掉的时刻；收完一会儿整个小窗口也变透明，画面没跟上也不会留一块。
    private var emptyAt = Date.distantPast
    private var talking = false
    private var busyAt = Date()

    init(state: AppState) {
        self.state = state
        look.face = CGFloat(state.petFace)
        look.who = state.secretary
        body = Self.panel(CGSize(width: Self.side(look.face), height: Self.side(look.face)))
        bubble = Self.panel(Self.bubbleSize)
        super.init()
        let v = PetHostingView(rootView: PetView(look: look))
        v.pet = self
        body.contentView = v
        body.setAccessibilityLabel(L("米洛"))
        bubble.contentView = NSHostingView(rootView: PetBubble(look: look))
        bubble.ignoresMouseEvents = true
        body.addChildWindow(bubble, ordered: .above)
        body.setFrameOrigin(Self.savedOrigin(state.defaults) ?? Self.homeOrigin(Self.side(look.face)))
        settle()

        let m = state.overlay.model
        m.$state.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] s in self?.changed(to: s) }.store(in: &watch)
        m.$labelText.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.showStatus() }.store(in: &watch)
        m.$micLevel.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] v in
            guard let self, self.look.state == .listening || self.look.live else { return }
            self.look.level = v
        }.store(in: &watch)
        m.$bubble.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] b in
            guard let self, let b else { return }  // 旁边的字自己计时，中文念得比原来的 3 秒久
            self.say(b.text, yours: b.style == .transcript)
        }.store(in: &watch)
        m.$problem.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] b in
            if let b { self?.failed(b.text) }
        }.store(in: &watch)
        look.$text.removeDuplicates().sink { [weak self] t in
            guard let self else { return }
            if t.isEmpty { self.emptyAt = Date() } else { self.bubble.alphaValue = 1 }
        }.store(in: &watch)
        state.$live.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.look.live = on }.store(in: &watch)
        state.$learning.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] now in
            self?.look.learning = now == "watching"
            self?.showStatus()
        }.store(in: &watch)
        state.$secretary.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] s in self?.look.who = s }.store(in: &watch)
        state.$petFace.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] f in self?.resize(CGFloat(f)) }.store(in: &watch)
        state.$showPet.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.show(on) }.store(in: &watch)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &watch)
    }

    static func panel(_ size: CGSize) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        return p
    }

    func show(_ on: Bool) {
        state.overlay.model.petShown = on
        tick?.invalidate()
        tick = nil
        guard on else {
            body.orderOut(nil)
            bubble.orderOut(nil)
            OwnWindows.setPetWindows([])
            return
        }
        settle()
        body.orderFrontRegardless()
        bubble.orderFrontRegardless()
        OwnWindows.setPetWindows([body, bubble].map { UInt32($0.windowNumber) })
        OwnWindows.set(bubble.windowNumber, ignoresMouseEvents: true)
        NotificationCenter.default.post(name: DrawOverlayController.windowsChanged, object: nil)  // 截图重新挑窗口，别拍到它
        tick = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
    }

    // MARK: 位置：永远整个留在屏幕里

    static func homeOrigin(_ side: CGFloat) -> CGPoint {
        let v = NSScreen.main?.visibleFrame ?? .zero
        return CGPoint(x: v.maxX - side, y: v.minY + v.height * 0.3)
    }

    static func savedOrigin(_ d: UserDefaults) -> CGPoint? {
        guard let a = d.array(forKey: "petOrigin") as? [Double], a.count == 2 else { return nil }
        return CGPoint(x: a[0], y: a[1])
    }

    /// 离 `frame` 最近的位置，整个在某块屏幕的可用区域里（不压菜单栏和程序坞）。
    static func inside(_ frame: CGRect, screens: [CGRect]) -> CGPoint {
        func gap(_ v: CGRect) -> CGFloat {
            let dx = max(v.minX - frame.midX, 0, frame.midX - v.maxX), dy = max(v.minY - frame.midY, 0, frame.midY - v.maxY)
            return dx * dx + dy * dy
        }
        guard let v = screens.min(by: { gap($0) < gap($1) }) else { return frame.origin }
        return CommandBox.clamped(frame, to: v).origin
    }

    func settle() {
        body.setFrameOrigin(Self.inside(body.frame, screens: NSScreen.screens.map(\.visibleFrame)))
        let v = (body.screen ?? NSScreen.main)?.visibleFrame ?? body.frame
        look.edge = Self.edge(of: body.frame, in: v)
        // 右边放得下就放右边，否则放左边。
        look.tailOnLeft = body.frame.maxX + Self.bubbleSize.width <= v.maxX
        let x = look.tailOnLeft ? body.frame.maxX - 20 : body.frame.minX + 20 - Self.bubbleSize.width
        bubble.setFrameOrigin(CGPoint(x: x, y: body.frame.midY - Self.bubbleSize.height / 2))
    }

    /// 换大小：中心不动，贴着边的还贴着边。
    func resize(_ face: CGFloat) {
        let old = body.frame, side = Self.side(face), edge = look.edge
        look.face = face
        let x = edge < 0 ? old.minX : edge > 0 ? old.maxX - side : old.midX - side / 2
        body.setFrame(CGRect(x: x, y: old.midY - side / 2, width: side, height: side), display: true)
        dropped()
    }

    func moved(to origin: CGPoint) {
        body.setFrameOrigin(origin)
        settle()
    }

    /// 贴着哪边：-1 左，1 右，0 都没贴。
    static func edge(of f: CGRect, in v: CGRect) -> Double { f.minX <= v.minX + 1 ? -1 : f.maxX >= v.maxX - 1 ? 1 : 0 }

    /// 放手时离左右边不远就贴上去。
    static func snapped(_ f: CGRect, in v: CGRect) -> CGPoint {
        CGPoint(x: f.minX - v.minX < snap ? v.minX : v.maxX - f.maxX < snap ? v.maxX - f.width : f.minX, y: f.minY)
    }

    /// 贴着边、没在忙、旁边没字、鼠标也不在上面，才缩进去。实时模式光听着也算没在忙。
    static func mayTuck(_ l: Look) -> Bool {
        l.edge != 0 && quiet(l) && l.text.isEmpty && !l.pressed && !l.hover && !l.learning && !l.speaking
    }

    static func quiet(_ l: Look) -> Bool { l.state == .idle || (l.live && l.state == .listening && l.level < 0.15) }

    func dropped() {
        if let v = (body.screen ?? NSScreen.main)?.visibleFrame { moved(to: Self.snapped(body.frame, in: v)) }
        state.defaults.set([Double(body.frame.minX), Double(body.frame.minY)], forKey: "petOrigin")
    }

    // MARK: 说话

    func holdBegan() {
        guard !state.live else { return }  // 实时模式一直在听
        talking = true
        state.startListening()
    }

    func holdEnded() {
        guard talking else { return }
        talking = false
        state.stopListening()
    }

    // MARK: 样子

    func changed(to s: BuddyState) {
        look.state = s
        if s != .listening { look.level = 0 }
        // 接管模式下它在操作时，鼠标点击要能穿过小气泡落到下面的窗口；你一动鼠标它就暂停，又能点了。
        let through = state.mode == .drive && (s == .working || s == .thinking)
        if body.ignoresMouseEvents != through { body.ignoresMouseEvents = through }
        OwnWindows.set(body.windowNumber, ignoresMouseEvents: through)
        if look.kind == .problem, s == .thinking || s == .working || s == .waiting { textUntil = .distantPast }  // 又忙起来了，上次的错不用再看
        showStatus()
    }

    /// 没有话要说时，显示正在做什么。
    func showStatus() {
        guard Date() >= textUntil else { return }
        let label = state.overlay.model.labelText
        let was = look.kind
        look.kind = .status
        if state.learning != "off" {
            look.text = state.learning == "watching" ? L("正在看你做，做完点我一下") : L("正在记下来…")
            return
        }
        // 两步之间有一瞬间算闲着：等一小会儿还闲着才收（step），不然字一没一有地闪。
        if resting, was == .status, !look.text.isEmpty { return }
        look.text = resting ? "" : BuddyState.shown(label.isEmpty ? look.state.word : label)
    }

    private var resting: Bool { look.state == .idle || (look.live && look.state == .listening) }

    /// 没做成：说清是什么，留够看的时间，到点自己收；点一下头像也收。
    func failed(_ why: String) {
        let t = BuddyState.shown(why.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !t.isEmpty else { return }
        look.kind = .problem
        look.text = t
        textUntil = Date().addingTimeInterval(max(5, Self.seconds(t, yours: false)))
    }

    /// 点了头像：旁边的字看过了，收起来。正在念的不收。
    func hush() {
        guard !look.speaking, state.learning == "off" else { return }
        textUntil = .distantPast
        if resting || look.state == .error || look.state == .done { look.text = "" } else { showStatus() }
    }

    func say(_ text: String, yours: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        look.kind = yours ? .heard : .said
        look.text = t
        if !yours { look.tone = HeadMotion.tone(of: t) }
        textUntil = Date().addingTimeInterval(Self.seconds(t, yours: yours))
    }

    /// 鼠标离得越远眼睛偏得越多，三百来点外就不再加了。
    static func gaze(at m: CGPoint, from f: CGRect) -> SIMD2<Double> {
        let dx = Double(m.x - f.midX), dy = Double(f.midY - m.y), d = hypot(dx, dy)
        guard d > 1 else { return .zero }
        let k = min(1, d / 320) / d
        return SIMD2(dx * k, dy * k)
    }

    /// 字留多久：看得完；念的时候一直留着（step）。
    static func seconds(_ t: String, yours: Bool) -> Double { yours ? 3 : min(20, 3 + 0.2 * Double(t.count)) }

    private func step() {
        let now = Date()
        let speaking = SelfTalk.shared.isOn(now: now)
        if look.speaking != speaking { look.speaking = speaking }
        if speaking, look.kind == .said, !look.text.isEmpty { textUntil = max(textUntil, now.addingTimeInterval(1)) }
        if textUntil != .distantPast, now >= textUntil {
            textUntil = .distantPast
            showStatus()
        }
        // 每一拍都看一眼：闲着还留着状态字就收，漏掉哪次通知都不会一直挂着。
        if resting, look.kind == .status, !look.text.isEmpty, state.learning == "off" {
            if let f = fadeAt { if now >= f { look.text = "" } } else { fadeAt = now.addingTimeInterval(0.4) }
        } else {
            fadeAt = nil
        }
        if look.text.isEmpty, bubble.alphaValue != 0, now.timeIntervalSince(emptyAt) > 0.5 { bubble.alphaValue = 0 }
        let to = Self.gaze(at: NSEvent.mouseLocation, from: body.frame)
        if hypot(to.x - look.gaze.x, to.y - look.gaze.y) > 0.06 { look.gaze = to }
        if !Self.mayTuck(look) { busyAt = now }
        let tuck = now.timeIntervalSince(busyAt) >= Self.tuckSeconds
        if look.tucked != tuck { look.tucked = tuck }
    }
}

/// 鼠标：短按 = 点击，按住不动 = 说话，移动 = 拖走，右键 = 菜单。
final class PetHostingView: NSHostingView<PetView> {
    weak var pet: DesktopPet?
    private var from: (mouse: CGPoint, origin: CGPoint)?
    private var dragging = false, holding = false
    private var hold: Timer?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        let shift = pet.map { $0.look.tucked ? $0.look.edge * PetView.hide($0.look.face) : 0 } ?? 0
        return hypot(p.x - bounds.midX - shift, p.y - bounds.midY) <= bounds.width * 0.42 ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["pet"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: ["pet": true]))
    }
    override func mouseEntered(with event: NSEvent) { pet?.look.hover = true }
    override func mouseExited(with event: NSEvent) { pet?.look.hover = false }

    override func mouseDown(with event: NSEvent) {
        guard let pet, let w = window else { return }
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        from = (NSEvent.mouseLocation, w.frame.origin)
        dragging = false
        holding = false
        pet.look.pressed = true
        hold?.invalidate()
        hold = Timer.scheduledTimer(withTimeInterval: DesktopPet.holdSeconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.from != nil, !self.dragging else { return }
                self.holding = true
                self.pet?.holdBegan()
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let from, !holding else { return }
        let m = NSEvent.mouseLocation, dx = m.x - from.mouse.x, dy = m.y - from.mouse.y
        if !dragging, hypot(dx, dy) < DesktopPet.dragSlack { return }
        dragging = true
        hold?.invalidate()
        pet?.moved(to: CGPoint(x: from.origin.x + dx, y: from.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        hold?.invalidate()
        pet?.look.pressed = false
        guard from != nil else { return }
        from = nil
        if holding { pet?.holdEnded() } else if dragging { pet?.dropped() } else {
            pet?.hush()
            pet?.onClick()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let pet else { return }
        NSMenu.popUpContextMenu(pet.menu(), with: event, for: self)
    }
}

/// 头像本体：听的时候有声波圈，想事和干活时一道金线绕着转；说话对口型，表情跟着在做的事走，暂停时闭目养神。
struct PetView: View {
    @ObservedObject var look: DesktopPet.Look
    /// 缩边时往外挪多少，露出半张脸。
    static func hide(_ face: CGFloat) -> CGFloat { face * 0.63 }

    var body: some View {
        let face = look.face, side = DesktopPet.side(face), k = face / 70
        let busy = look.state == .thinking || look.state == .working
        ZStack {
            if look.state == .listening || look.live {
                ForEach(0..<2) { i in
                    Circle().stroke(Theme.Palette.canopy.opacity(i == 0 ? 0.5 : 0.22), lineWidth: 2.5)
                        .frame(width: face + 8, height: face + 8)
                        .scaleEffect(1 + (i == 0 ? 0.06 : 0.22) * min(1, look.level * 1.4))
                }
                .animation(.easeOut(duration: 0.12), value: look.level)
            }
            LiveHead(look.who, side: side, face: face, ring: ring,
                     cue: HeadCue(mood: HeadMood(look.state), speaking: look.speaking, look: look.gaze, tone: look.tone))
            .shadow(color: .black.opacity(0.22), radius: 4, y: 3)
            if busy {
                Circle().stroke(Theme.Palette.canopySoft, lineWidth: 3).frame(width: face + 8, height: face + 8)
                TimelineView(.animation(minimumInterval: 1 / 24, paused: Theme.Motion.reduce)) { t in
                    Circle().trim(from: 0, to: 0.28)
                        .stroke(AngularGradient(colors: [Theme.Palette.gold.opacity(0.1), Theme.Palette.gold], center: .center, startAngle: .zero, endAngle: .degrees(100)),
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: face + 8, height: face + 8)
                        .rotationEffect(.degrees((t.date.timeIntervalSinceReferenceDate * 200).truncatingRemainder(dividingBy: 360)))
                }
            }
            if look.learning {
                Circle().fill(Theme.Palette.cutaway).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 15, height: 15).offset(x: 25 * k, y: -25 * k)
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(look.pressed ? 0.93 : look.hover ? 1.05 : 1)
        .offset(x: look.tucked ? look.edge * Self.hide(face) : 0)
        .animation(.spring(duration: 0.22), value: look.pressed)
        .animation(.spring(duration: 0.22), value: look.hover)
        .animation(Theme.Motion.buddy, value: look.tucked)
        .animation(.easeInOut(duration: 0.25), value: look.who)
        .frame(width: side, height: side)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("米洛"))
        .accessibilityHint(L("点一下打开输入框，按住说话，右键有菜单。"))
    }

    /// 圈的颜色：平时淡金，等你确认时橙，出错时红，做好了绿。
    var ring: Color {
        switch look.state {
        case .waiting, .paused: return Theme.Palette.hold
        case .error: return Theme.Palette.cutaway
        case .done: return Theme.Palette.landed
        case .listening: return Theme.Palette.canopy
        default: return Theme.Palette.gold
        }
    }
}

/// 米洛旁边的字：它说的是正文，听到你说的带一个话筒，没做成带一个红色叹号，正在做什么带三个跳动的点。
struct PetBubble: View {
    @ObservedObject var look: DesktopPet.Look

    var body: some View {
        Group {
            if !look.text.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    switch look.kind {
                    case .heard: Image(systemName: "mic.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.Palette.canopy)
                    case .problem: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.Palette.cutaway)
                    case .status where look.state == .thinking || look.state == .working: Dots()
                    default: EmptyView()
                    }
                    Text(look.text)
                        .font(look.kind == .status ? Theme.Typography.label : Theme.Typography.bubble)
                        .foregroundStyle(look.kind == .said ? Theme.Palette.ink : Theme.Palette.ink2)
                        .lineLimit(6).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, look.kind == .status ? 7 : 10).padding(.horizontal, 13)
                .padding(look.tailOnLeft ? .leading : .trailing, 8)
                .background {
                    BubbleShape(tailOnLeft: look.tailOnLeft).fill(Theme.Palette.surface).shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                    BubbleShape(tailOnLeft: look.tailOnLeft).stroke(Theme.Palette.gold.opacity(0.55), lineWidth: 1)
                }
                .padding(10)
                .transition(.scale(scale: 0.92, anchor: look.tailOnLeft ? .leading : .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: look.text.isEmpty)
        .frame(width: DesktopPet.bubbleSize.width, height: DesktopPet.bubbleSize.height, alignment: look.tailOnLeft ? .leading : .trailing)
        .accessibilityHidden(true)
    }

    struct Dots: View {
        var body: some View {
            TimelineView(.animation(minimumInterval: 1 / 20, paused: Theme.Motion.reduce)) { t in
                HStack(spacing: 3) {
                    ForEach(0..<3) { i in
                        Circle().fill(Theme.Palette.canopy).frame(width: 5, height: 5)
                            .offset(y: -2.5 * max(0, sin(t.date.timeIntervalSinceReferenceDate * 6 - Double(i) * 0.9)))
                    }
                }
            }
        }
    }
}
