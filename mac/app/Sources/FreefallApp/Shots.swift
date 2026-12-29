import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// `FreefallApp --shot NAME`: render one window with sample data so the
/// design can be checked against the mock. No brain, no microphone, no prompts.
enum Shots {
    static var keep: [AnyObject] = []
    static let suite = "ai.freefall.app.shots"
    /// 出图用的样例账本；平时没有。
    nonisolated(unsafe) static var tokens: TokenBook?
    /// 出图用的样例作品；`--works 文件夹` 里的图当小图。
    @MainActor static var studio: Studio?
    /// `--studio-tab video`：创作页开在哪一栏。
    @MainActor static var studioTab: StudioView.Tab?

    /// Sample settings go to a throwaway suite. They used to go to the user's
    /// own settings: a shot of the dry-run page left the real install on the
    /// 演示模型, which plans and never acts.
    static func isolateSettings(store given: UserDefaults? = nil) {
        guard let store = given ?? UserDefaults(suiteName: suite) else { exit(2) }
        if given == nil { store.removePersistentDomain(forName: suite) }
        AppState.store = store
        HistoryStore.enabled = false
    }

    static func run(name: String, argv: [String]) {
        isolateSettings()
        // 帮手和唱歌的设置也用样子货，不读用户自己的。
        let sampleDir = FileManager.default.temporaryDirectory.appendingPathComponent("milo-shots")
        try? FileManager.default.createDirectory(at: sampleDir, withIntermediateDirectories: true)
        try? HelperFile(directory: sampleDir).save(Helpers(expert: .init(url: "http://127.0.0.1:18180/v1", model: "deepseek-v4.1-flash"), singing: .init()))
        AppState.memoryDirectory = sampleDir
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if let i = argv.firstIndex(of: "--theme"), i + 1 < argv.count {
            app.appearance = NSAppearance(named: argv[i + 1] == "dark" ? .darkAqua : .aqua)
        }
        let state = sample()
        var book = TokenBook()
        for (back, n) in [38, 61, 24, 83, 52, 97, 46].enumerated() {
            let d = Date().addingTimeInterval(-86_400 * Double(6 - back))
            book.add("qwen4-35b-a3b", input: n * 9_300, output: n * 1_450, first: 0.3, took: 0.6, at: d)
            if back % 2 == 0 { book.add("deepseek-v4.1-flash", input: n * 1_900, output: n * 420, role: "expert", first: 5, took: 11, at: d) }
            book.add("zonos3-small", input: n * 90, output: n * 62, role: "voice", first: 0.8, took: 2.6, at: d)
        }
        // `--usage 文件`：用真的账本；`--height 点`：窗口拉高，一页全装下。
        if let i = argv.firstIndex(of: "--usage"), i + 1 < argv.count { book = TokenBook.read(URL(fileURLWithPath: argv[i + 1])) }
        tokens = book
        if let i = argv.firstIndex(of: "--pane"), i + 1 < argv.count { state.wantedPane = SettingsView.Pane(rawValue: argv[i + 1]) }
        let pictures = argv.firstIndex(of: "--works").flatMap { i in i + 1 < argv.count ? try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: argv[i + 1]), includingPropertiesForKeys: nil) : nil } ?? []
        let done = pictures.sorted { $0.path < $1.path }.enumerated().map { n, u in (Studio.Work(id: "w\(n)", kind: u.lastPathComponent.contains(".film.") ? "video" : "image", stage: "done", title: u.deletingPathExtension().lastPathComponent.replacingOccurrences(of: ".film", with: "")), NSImage(contentsOf: u)) }
        MainActor.assumeIsolated {
            if let i = argv.firstIndex(of: "--studio-tab"), i + 1 < argv.count { studioTab = StudioView.Tab(rawValue: argv[i + 1]) }
            studio = Studio(sample: [.init(id: "now", kind: "image", stage: "making", title: L("雨后的小镇"), progress: 0.6, seconds: 21)] + done.map(\.0),
                            thumbs: Dictionary(done.compactMap { w, i in i.map { (w.id, $0) } }, uniquingKeysWith: { a, _ in a }))
        }
        if let i = argv.firstIndex(of: "--model-tab"), i + 1 < argv.count { state.wantedModelTab = ModelRoleTab(rawValue: argv[i + 1]) }
        (state.provider, state.model) = ("本地", "qwen4-35b-a3b")
        (state.voiceOn, state.voiceEngine, state.voiceServer) = (true, .local, VoiceServer(url: "http://127.0.0.1:19129/v1", model: "zonos3-small", rate: 44_100))
        let w: NSWindow
        switch name {
        case "popover", "popover-demo":
            if name == "popover-demo" {  // the 演示模型 with a Codex CLI signed in
                state.provider = "演示"
                state.model = "demo"
                state.status = .off
                state.tasks = []
                state.chatgptSignIn = .chatgpt
                state.keyIsSaved = { _ in false }
            }
            let host = NSHostingView(rootView: PopoverView(state: state)
                .background(P.surface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.popover))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.popover).stroke(P.hairline, lineWidth: 0.5)))
            let size = host.fittingSize
            w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.contentView = host
        case _ where name == "onboarding" || name.hasPrefix("onboarding-"):
            // onboarding (agent), onboarding-share, -permissions, -voice, -practice (old names still work)
            let step = OnboardingRender.step(named: String(name.dropFirst("onboarding".count).drop { $0 == "-" }))
            w = AppWindows.make("onboarding", state: state)
            w.contentViewController = NSHostingController(rootView: OnboardingView(state: state, flow: .walked(to: step)))
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
        case "pet":
            let host = NSHostingView(rootView: PetSheet())
            w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
        default:
            w = AppWindows.make(name, state: state)
        }
        if let i = argv.firstIndex(of: "--height"), i + 1 < argv.count, let h = Double(argv[i + 1]) { w.setContentSize(NSSize(width: w.contentLayoutRect.width, height: h)) }
        if let i = argv.firstIndex(of: "--png"), i + 1 < argv.count { return save(w, to: argv[i + 1]) }
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.center()
        w.orderFrontRegardless()
        keep.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            let mainH = CGDisplayBounds(CGMainDisplayID()).height
            let f = w.frame
            let s = String(format: "%.0f,%.0f,%.0f,%.0f", f.minX, mainH - f.maxY, f.width, f.height)
            // Window id for `screencapture -l` (captures only this window).
            if let i = argv.firstIndex(of: "--frame-file"), i + 1 < argv.count {
                try? String(w.windowNumber).write(toFile: argv[i + 1], atomically: true, encoding: .utf8)
            }
            print("窗口 \(w.windowNumber) \(s)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { exit(0) }
        app.run()
    }

    /// `--png 文件`：不在屏幕上露面，画完存成图就退出。
    static func save(_ w: NSWindow, to path: String) {
        keep.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard let v = w.contentView else { exit(2) }
            v.layoutSubtreeIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(2) }
            v.cacheDisplay(in: v.bounds, to: rep)
            let ok = (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) != nil
            exit(ok ? 0 : 1)
        }
        NSApplication.shared.run()
    }

    /// 桌面上的米洛和它旁边的字，各种状态排成一张。
    struct PetSheet: View {
        static func look(_ s: BuddyState, _ text: String = "", _ kind: DesktopPet.Kind = .status, _ more: (DesktopPet.Look) -> Void = { _ in }) -> DesktopPet.Look {
            let l = DesktopPet.Look()
            l.state = s
            l.text = text
            l.kind = kind
            l.who = Secretary.allCases[(BuddyState.allCases.firstIndex(of: s) ?? 0) % 4]
            more(l)
            return l
        }
        let looks = [look(.idle), look(.listening, "帮我把音乐关小一点", .heard) { $0.level = 0.6 }, look(.thinking, "在想"), look(.working, "正在操作"),
                     look(.waiting, "等你确认"), look(.done, "关小了，现在是 30%。", .said) { $0.speaking = true }, look(.paused, "已暂停"), look(.error, "出错了"),
                     look(.listening) { $0.live = true; $0.level = 0.1 }, look(.idle, "正在看你做，做完点我一下") { $0.learning = true },
                     look(.idle) { $0.edge = 1; $0.tucked = true }, look(.idle) { $0.edge = -1; $0.tucked = true }]
        var body: some View {
            LazyVGrid(columns: [GridItem(.fixed(400)), GridItem(.fixed(400))], spacing: 0) {
                ForEach(looks.indices, id: \.self) { i in
                    HStack(spacing: -20) { PetView(look: looks[i]); PetBubble(look: looks[i]).frame(height: 104) }
                }
            }
            .padding(12).background(Color(nsColor: .windowBackgroundColor))
        }
    }

    /// Sample tasks shaped like the design mock. Never saved to disk.
    static func sample() -> AppState {
        let s = AppState.shared
        s.keyIsSaved = { _ in true }  // the sample has a working model: no Keychain read, no offer
        s.chatgptSignIn = .missing  // and the Codex CLI is never run for a shot
        s.status = .connected
        s.label = .waiting
        s.mode = .background
        let now = Date()
        func step(_ id: String, _ line: String, _ text: String, _ st: Step.Status, _ c: [Double], waited: Double? = nil) -> Step {
            var x = Step(id: id, line: line, text: text, status: st)
            if c.count == 6 { (x.see, x.send, x.think, x.act, x.app, x.check) = (c[0], c[1], c[2], c[3], c[4], c[5]) }
            x.waitedMs = waited
            return x
        }
        var current = TaskRecord(id: "9", run: TaskBook.run(session: nil, task: "9"), title: "搜索 Jev", state: "active", started: now.addingTimeInterval(-6), mode: "background")
        current.steps = [
            step("c1", "说“查找林小满”", "听到“查找林小满”", .done, [120, 60, 520, 40, 80, 80]),
            step("c2", "click 712 116", "选中搜索框", .done, [90, 40, 610, 60, 210, 130]),
            step("c3", "type \"Jev\"", "输入了“Jev”", .done, [80, 40, 430, 90, 120, 80]),
            step("c4", "click 852 116", "按 Search", .waiting, []),
            step("c5", "done \"检查结果\"", "检查结果", .todo, []),
        ]
        var t1 = TaskRecord(id: "8", title: "搜索 Jev", state: "done", started: now.addingTimeInterval(-600), ended: now.addingTimeInterval(-591.6), mode: "background",
                            notes: ["在 Directory 中输入了 Jev，并在 3 秒确认后按了 Search。只有一条结果：Jev Lindqvist。"])
        t1.steps = [
            step("a1", "click 712 116", "选中搜索框", .done, [90, 40, 610, 120, 180, 100]),
            step("a2", "type \"Jev\"", "输入联系人姓名", .done, [80, 40, 430, 90, 120, 80]),
            step("a3", "click 852 116", "已按 Search", .done, [90, 40, 410, 3260, 120, 100], waited: 3000),
            step("a4", "检查“Jev 的结果”", "检查匹配结果", .done, [60, 30, 300, 0, 0, 70]),
        ]
        let t2 = TaskRecord(id: "7", title: "在访达重命名季度汇报", state: "done", started: now.addingTimeInterval(-7200), ended: now.addingTimeInterval(-7186), mode: "background")
        let t3 = TaskRecord(id: "6", title: "在邮件中查找酒店发票", state: "done", started: now.addingTimeInterval(-14400), ended: now.addingTimeInterval(-14378), mode: "dry-run")
        let t4 = TaskRecord(id: "5", title: "预约周四下午的评审会", state: "stopped", started: now.addingTimeInterval(-90000), ended: now.addingTimeInterval(-89991), mode: "background")
        s.tasks = [current, t1, t2, t3, t4]
        return s
    }
}

struct VisualEffect: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
