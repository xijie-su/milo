import AppKit
import AVFoundation
import Carbon
import Combine
import FreefallClient
import FreefallCore
import SwiftUI

// Freefall: menu-bar app. The Drop lives on screen; this shell is the quiet
// utility around it (popover, onboarding, settings, history).
//
//   Milo.app                      normal launch
//   FreefallApp --shot popover|onboarding|settings|history [--theme light|dark] [--frame-file PATH]
//                                     render one window with sample data for screenshots
//                                     (no brain connection, no microphone, no prompts)
//   Freefall --self-test DIR          onboarding to the 演示模型 and a dry run with the
//                                     app's own brain, settings isolated (see SelfTest.swift)
//   FreefallApp --render-onboarding DIR
//                                     every onboarding screen to PNG (ImageRenderer, light
//                                     and dark); needs no visible screen

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let state = AppState.shared
    var statusItem: NSStatusItem?
    let popover = NSPopover()
    var windows: [String: NSWindow] = [:]
    var hotkey: Hotkey?
    var stopHotkey: Hotkey?
    var openHotkey: Hotkey?
    /// The command box as a floating window, when the menu-bar icon cannot hold the popover.
    var commandPanel: NSPanel?
    /// 本机定制：桌面小气泡。
    var pet: DesktopPet?
    private var indicatorObserver: AnyCancellable?
    private var learningObserver: AnyCancellable?

    /// (Local change: Freefall now has a Dock icon, so this menu shows while it is in front.)
    /// An accessory app shows no menu bar, but AppKit still finds the editing shortcuts
    /// (Cmd+V, Cmd+C, Cmd+A, Cmd+Z) through the main menu's key equivalents. Without one,
    /// nothing sends them to the focused field, so a key could not be pasted.
    func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        // 本机定制：有了程序坞图标，Freefall 在前面时菜单栏显示这个菜单。
        let open = appMenu.addItem(withTitle: L("打开命令面板"), action: #selector(openCommandBoxFromMenu), keyEquivalent: "")
        open.target = self
        let settings = appMenu.addItem(withTitle: L("设置…"), action: #selector(openSettingsWindow), keyEquivalent: ",")
        settings.target = self
        let history = appMenu.addItem(withTitle: L("历史"), action: #selector(openHistoryFromMenu), keyEquivalent: "y")
        history.target = self
        let petItem = appMenu.addItem(withTitle: L("显示或收起小气泡"), action: #selector(petToggleFromMenu), keyEquivalent: "")
        petItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("退出米洛"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("编辑"))
        edit.addItem(withTitle: L("撤销"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("重做"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        TokenBook.folder = state.memory.directory
        // Apps a crashed or killed run asked for their accessibility tree go back first.
        try? FileManager.default.createDirectory(at: UpdateController.profile, withIntermediateDirectories: true)
        SecureFieldMask.manualStateFile = UpdateController.profile.appendingPathComponent("manual-accessibility.json")
        SecureFieldMask.restoreAfterCrash()
        Leftovers.sweep()
        MemberVoice.launch = { AppState.codexLaunch().map { ($0.codex, $0.env) } }
        installMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = StatusIcon.image(running: false)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel(L("米洛"))
        statusItem = item

        popover.behavior = .transient
        popover.delegate = self

        state.overlay.model.visible = state.showBuddy
        state.overlay.model.followPointer = state.followCursor
        state.overlay.show()
        let pet = DesktopPet(state: state)
        pet.onClick = { [weak self] in self?.petClicked() }
        pet.menu = { [weak self] in self?.petMenu() ?? NSMenu() }
        self.pet = pet
        indicatorObserver = state.$status.combineLatest(state.$live, state.$captureMode, state.$privateApp)
            .combineLatest(state.$label, state.$listening)
            .sink { [weak self] _ in
                // Published emits before the properties are set.
                DispatchQueue.main.async { self?.refreshIndicator() }
            }
        // 学习模式要看你做事，浮着的输入框会挡在前面。
        learningObserver = state.$learning.removeDuplicates().sink { [weak self] now in
            guard now == "watching" else { return }
            DispatchQueue.main.async {
                self?.commandPanel?.close()
                self?.popover.performClose(nil)
            }
        }
        state.showDisclosure = { [weak self] in
            guard let self, self.windows["onboarding"]?.isVisible != true else { return }
            self.show("disclosure")
        }

        state.runOnboarding = { [weak self] in self?.rerunOnboarding() }
        state.shortcutsChanged = { [weak self] in self?.registerShortcuts() }
        registerShortcuts()
        state.recordStatus()  // what `freefall-client doctor` reports for this app, not for a terminal
        // Look for a signed-in Codex CLI up front, so a user on the 演示模型
        // or without a key is offered the ChatGPT plan without opening Settings.
        // A provider the user never chose is the first model that works here
        // (ModelChoice.firstWorking); the slow checks finish before connecting.
        if !state.onboarded {
            state.pickFirstModel {}
            show("onboarding")
        } else {
            state.pickFirstModel { [weak self] in
                guard let self else { return }
                if self.state.modelOffer != nil, self.state.chatgptSignIn == .unchecked { self.state.checkChatGPTPlan() }
                self.state.connect()
            }
            askForMissingPermissions()
        }
    }

    /// 本机定制：缺麦克风或辅助功能时，启动就让系统弹出授权窗口。
    /// 系统设置的麦克风列表没有“+”，软件不先申请就不会出现在里面。
    func askForMissingPermissions() {
        Task { @MainActor in
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                NSApp.activate(ignoringOtherApps: true)
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            }
            if !AXIsProcessTrusted() {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
        }
    }

    /// Settings > General > 重新运行首次设置: a fresh flow from the welcome.
    /// The consent already given stays; the disclosure page asks again only for a new company.
    func rerunOnboarding() {
        windows["settings"]?.close()
        windows["onboarding"]?.close()
        windows["onboarding"] = nil
        show("onboarding")
    }

    // MARK: 桌面小气泡

    /// 点一下：输入框开在小气泡旁边；再点一下收起来。
    func petClicked() {
        if state.learning == "watching" { state.teach(); return }  // 教完了
        if let p = commandPanel, p.isVisible { p.close(); return }
        guard let pet else { return }
        if !state.onboarded { show("onboarding"); return }
        let wasSmall = commandPanel?.isMiniaturized == true
        showCommandPanel(on: pet.body.screen)
        if wasSmall { return }
        guard let p = commandPanel, let v = (pet.body.screen ?? NSScreen.main)?.visibleFrame else { return }
        let b = pet.body.frame
        let left = b.minX - p.frame.width - 8
        let origin = CGPoint(x: left >= v.minX ? left : b.maxX + 8, y: b.midY - p.frame.height / 2)
        p.setFrame(CommandBox.clamped(CGRect(origin: origin, size: p.frame.size), to: v), display: true)
    }

    func petMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        func add(_ title: String, _ action: Selector, on: Bool = false) {
            let i = m.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
        }
        add(L("打开输入框"), #selector(openCommandBoxFromPet))
        add(L("停下"), #selector(petStop))
        if state.learning == "watching" {
            add(L("教完了"), #selector(petTeach))
            add(L("不教了"), #selector(petUnteach))
        } else {
            add(L("教它做事"), #selector(petTeach))
        }
        m.addItem(.separator())
        add(L("实时模式（喊“\(state.secretary.name)”）"), #selector(petLive), on: state.live)
        add(L("朗读回复"), #selector(petVoice), on: state.voiceOn)
        let loud = NSMenu()
        for v in [1, 0.75, 0.5, 0.25, 0] {
            let item = loud.addItem(withTitle: v == 0 ? L("静音") : "\(Int(v * 100))%", action: #selector(petPickVolume), keyEquivalent: "")
            item.target = self
            item.representedObject = v
            item.state = abs(OwnVolume.shared.level - v) < 0.01 ? .on : .off
        }
        m.addItem(withTitle: L("音量"), action: nil, keyEquivalent: "").submenu = loud
        let people = NSMenu()
        for s in Secretary.allCases {
            let item = people.addItem(withTitle: s.name + Words.remark(s.about), action: #selector(petPickSecretary), keyEquivalent: "")
            item.target = self
            item.representedObject = s.rawValue
            item.state = state.secretary == s ? .on : .off
        }
        m.addItem(withTitle: L("换一位秘书"), action: nil, keyEquivalent: "").submenu = people
        let sizes = NSMenu()
        for z in DesktopPet.sizes {
            let item = sizes.addItem(withTitle: z.name, action: #selector(petPickSize), keyEquivalent: "")
            item.target = self
            item.representedObject = z.face
            item.state = state.petFace == z.face ? .on : .off
        }
        m.addItem(withTitle: L("头像大小"), action: nil, keyEquivalent: "").submenu = sizes
        if [.local, .member].contains(state.voiceEngine) {
            let voices = NSMenu()
            for (i, v) in (state.voiceEngine == .member ? SpeechSettings.memberVoices : SpeechSettings.localVoices).enumerated() {
                let item = voices.addItem(withTitle: v.name, action: #selector(petPickVoice), keyEquivalent: "")
                item.target = self
                item.representedObject = i == 0 ? "" : v.id
                item.state = state.voiceName == (i == 0 ? "" : v.id) ? .on : .off
            }
            m.addItem(withTitle: L("换声音"), action: nil, keyEquivalent: "").submenu = voices
        }
        m.addItem(.separator())
        m.addItem(withTitle: L("模型选择与加载"), action: nil, keyEquivalent: "").submenu = modelsSubmenu()
        add(L("历史"), #selector(openHistoryFromMenu))
        add(L("设置…"), #selector(openSettingsWindow))
        add(L("收起桌面头像"), #selector(petHide))
        return m
    }

    func modelsSubmenu() -> NSMenu {
        let sub = NSMenu()
        for role in ModelRoleTab.allCases {
            let item = sub.addItem(withTitle: "\(role.title)（\(role.subtitle)）…", action: #selector(openModelRoleWindow(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = role.rawValue
        }
        return sub
    }

    @objc func openCommandBoxFromPet() { if commandPanel?.isVisible != true { petClicked() } }
    @objc func petPickSecretary(_ i: NSMenuItem) { if let s = Secretary(rawValue: i.representedObject as? String ?? "") { state.secretary = s } }
    @objc func petPickSize(_ i: NSMenuItem) { if let f = i.representedObject as? Double { state.petFace = f } }
    @objc func petPickVolume(_ i: NSMenuItem) { if let v = i.representedObject as? Double { OwnVolume.shared.level = v } }
    @objc func petStop() { state.stop(); state.session?.stopSpeaking() }
    @objc func petTeach() { state.teach() }
    @objc func petUnteach() { state.ask("不教了") }
    @objc func petLive() { state.setLive(!state.live) }
    @objc func petVoice() { state.voiceOn.toggle() }
    /// 选了就换上，并念一句给你听。
    @objc func petPickVoice(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        state.voiceName = id
        state.playTestReply()
    }
    /// 收起后在「设置 > 通用 > 桌面小气泡」或菜单里再打开。
    @objc func petHide() { state.showPet = false }
    @objc func petToggleFromMenu() { state.showPet.toggle() }

    @objc func openCommandBoxFromMenu() { openCommandBox() }
    @objc func openHistoryFromMenu() { show("history") }

    /// 本机定制：已经开着的命令面板先拉回屏幕内再提到前面。面板被拖到
    /// 屏幕右边缘外时，底部的“退出”会被切掉（12-22 实测 x=1218、宽 360，屏宽 1470）。
    func bringToFront(_ p: NSPanel) {
        if let v = (p.screen ?? NSScreen.main)?.visibleFrame {
            let inside = CommandBox.clamped(p.frame, to: v)
            if inside != p.frame { p.setFrame(inside, display: true) }
        }
        p.makeKeyAndOrderFront(nil)
    }

    /// Opening Freefall again (Dock, Finder, Spotlight) opens the command box,
    /// so it is reachable even when the menu-bar icon hides behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !state.onboarded { show("onboarding") } else { openCommandBox() }
        return false
    }

    /// The command box: the popover under the menu-bar icon when the icon is
    /// on screen and clear of the notch, else a floating window (CommandBox).
    func openCommandBox() {
        NSApp.activate(ignoringOtherApps: true)
        showCommandBox()
    }

    /// The menu-bar click and the open shortcut both come here. The popover
    /// is sized for the screen of the icon before it is shown, and checked
    /// once shown: if any of it is outside that screen's visible frame
    /// (under the menu bar, behind the notch, past an edge), the floating
    /// window opens on that screen instead (public #1007, #854).
    func showCommandBox() {
        state.session?.needScreen()  // a request is likely: the first picture is ready by the time it is typed
        guard !popover.isShown else { return }
        if let p = commandPanel, p.isVisible {  // already open, maybe because the popover did not fit
            bringToFront(p)
            return
        }
        guard commandBoxPresentation == .popover, let b = statusItem?.button, let screen = b.window?.screen else {
            showCommandPanel()
            return
        }
        commandPanel?.close()
        popover.contentViewController = commandView(on: screen).makeController()
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    }

    func commandView(on screen: NSScreen) -> PopoverView {
        PopoverView(state: state, openSettings: { [weak self] in self?.show("settings") },
                    openHistory: { [weak self] in self?.show("history") },
                    maximumHeight: CommandBox.maxHeight(visibleFrame: screen.visibleFrame))
    }

    /// Watches the shown popover's window; AppKit can move or grow it after
    /// it opens (the opening animation, content that grows).
    private var popoverWatch: [NSObjectProtocol] = []

    func popoverDidShow(_ notification: Notification) {
        state.session?.needScreen()  // a request is likely: the first picture is ready by the time it is typed
        guard let w = popover.contentViewController?.view.window else { return }
        let check: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.keepPopoverOnScreen() }
        }
        popoverWatch = [NSWindow.didResizeNotification, NSWindow.didMoveNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: w, queue: .main, using: check)
        }
        keepPopoverOnScreen()
    }

    func popoverDidClose(_ notification: Notification) {
        popoverWatch.forEach(NotificationCenter.default.removeObserver)
        popoverWatch = []
    }

    /// The popover's content (the box under its arrow) must lie inside the
    /// visible frame of its screen; otherwise it gives way to the floating
    /// window there, which is always placed inside it.
    func keepPopoverOnScreen() {
        guard popover.isShown, let v = popover.contentViewController?.view, let w = v.window,
              let screen = w.screen ?? statusItem?.button?.window?.screen else { return }
        let content = w.convertToScreen(v.convert(v.bounds, to: nil))
        if CommandBox.fits(content, in: screen.visibleFrame) { return }
        popover.performClose(nil)
        showCommandPanel(on: screen)
    }

    /// macOS acts on this shortcut itself: an input-source shortcut
    /// (symbolic hotkeys 60 and 61) with more than one keyboard input source.
    func systemHolds(_ s: Shortcut) -> Bool {
        SystemShortcuts.holds(s, symbolicHotKeys: AppState.symbolicHotKeys, keyboardSources: AppState.keyboardSources)
    }

    var commandBoxPresentation: CommandBox.Presentation {
        guard let b = statusItem?.button, let w = b.window else { return .floating }
        let frame = w.convertToScreen(b.convert(b.bounds, to: nil))
        let screen = w.screen
        let notch = screen.flatMap { CommandBox.notch(leftArea: $0.auxiliaryTopLeftArea, rightArea: $0.auxiliaryTopRightArea) }
        return CommandBox.presentation(button: frame, visible: w.occlusionState.contains(.visible),
                                       screen: screen?.frame, notch: notch)
    }

    /// Keeps the floating window inside its screen's visible frame as its
    /// content grows (an NSWindow grows up from its bottom edge); removed
    /// when the window closes.
    private var panelWatch: [NSObjectProtocol] = []

    /// The floating command box, on `screen` or else the screen the pointer
    /// is on, sized for it and placed inside its visible frame. Freefall is
    /// made the active app first, so typing and Esc go to the box even when
    /// it opens from a menu-bar click (or the popover fallback) while
    /// another app is in front.
    func showCommandPanel(on screen: NSScreen? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        popover.performClose(nil)
        if let p = commandPanel, p.isMiniaturized {  // 从程序坞里拿出来，写到一半的话还在
            p.deminiaturize(nil)
            return
        }
        if let p = commandPanel, p.isVisible, screen == nil || p.screen == screen {
            bringToFront(p)
            return
        }
        commandPanel?.close()
        let screens = NSScreen.screens
        let pointer = CommandBox.visibleFrame(at: NSEvent.mouseLocation, screens: screens.map { ($0.frame, $0.visibleFrame) })
        guard let screen = screen ?? screens.first(where: { $0.visibleFrame == pointer }) ?? NSScreen.main else { return }
        let p = CommandPanel(commandView(on: screen), defaults: state.defaults)
        p.setFrameOrigin(CommandBox.floatingOrigin(size: p.frame.size, visibleFrame: screen.visibleFrame))
        stopPanelWatch()
        let center = NotificationCenter.default
        panelWatch = [
            center.addObserver(forName: NSWindow.didResizeNotification, object: p, queue: .main) { [weak p] _ in
                MainActor.assumeIsolated {
                    guard let p else { return }
                    let inside = CommandBox.clamped(p.frame, to: (p.screen ?? screen).visibleFrame)
                    if inside != p.frame { p.setFrame(inside, display: true) }
                }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: p, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    // Only this window's close: a replaced window's close must not drop the new one's watch.
                    guard let self, (note.object as? NSWindow) === self.commandPanel else { return }
                    self.stopPanelWatch()
                }
            },
        ]
        commandPanel = p
        p.makeKeyAndOrderFront(nil)
    }

    func stopPanelWatch() {
        panelWatch.forEach(NotificationCenter.default.removeObserver)
        panelWatch = []
    }

    /// Talk (hold), open the command box, and the optional extra stop
    /// shortcut, from Settings. Esc twice is separate (the input tap) and always on.
    func registerShortcuts() {
        hotkey = nil
        stopHotkey = nil
        openHotkey = nil
        var taken: [String] = []
        let talk = state.companion.talk
        refreshIndicator()  // the tooltip names the chosen talk shortcut
        let h = Hotkey(id: 1, keyCode: UInt32(talk.keyCode), modifiers: talk.carbonModifiers,
                       down: { [weak self] in self?.state.startListening() },
                       up: { [weak self] in self?.state.stopListening() })
        if h.registered { hotkey = h } else { taken.append(talk.display) }
        if let stop = state.companion.stop {
            let s = Hotkey(id: 2, keyCode: UInt32(stop.keyCode), modifiers: stop.carbonModifiers,
                           down: { [weak self] in self?.state.stop() }, up: {})
            if s.registered { stopHotkey = s } else { taken.append(stop.display) }
        }
        // The open shortcut: refused when it is the talk or stop shortcut, or
        // one macOS holds itself; said so in Settings and onboarding.
        let c = state.companion
        var openProblem = CommandBox.openShortcutProblem(open: c.open, talk: c.talk, stop: c.stop,
                                                         systemHeld: c.open.map(systemHolds) ?? false)
        if let open = c.open, openProblem == nil {
            let o = Hotkey(id: 3, keyCode: UInt32(open.keyCode), modifiers: open.carbonModifiers,
                           down: { [weak self] in self?.openCommandBox() }, up: {})
            if o.registered {
                openHotkey = o
            } else {
                openProblem = CommandBox.openShortcutProblem(open: open, talk: c.talk, stop: c.stop,
                                                             systemHeld: false, registered: false)
            }
        }
        state.openShortcutNote = openProblem
        let held = systemHolds(talk)
        state.shortcutNote = !taken.isEmpty
            ? L("\(taken.joined(separator: " and ")) 已被其他应用占用，请换一个快捷键。")
            : (held ? SystemShortcuts.note(talk) : nil)
    }

    func applicationWillTerminate(_ n: Notification) {
        state.session?.close()
        state.cancelChatGPTSignIn?()  // a `codex login` still waiting stops with the app
        state.brain.stop()  // only stops a brain this app started
        SecureFieldMask.restoreManualAccessibility()  // Electron apps and browsers go back as they were
    }

    /// "屏幕 → OpenAI" next to the icon while frames stream, with the full
    /// sentence as tooltip and accessibility label; the bare icon otherwise.
    func refreshIndicator() {
        guard let item = statusItem, let b = item.button else { return }
        let activity = state.menuBarActivity
        b.image = StatusIcon.image(running: activity.isActive)
        let label = activity.displayLabel
        let word = label == .idle ? "" : "，\(BuddyState.shown(label.word))"
        if state.status == .connected {
            item.length = NSStatusItem.variableLength
            b.imagePosition = .imageLeading
            b.title = " " + state.menuBarTitle
            b.toolTip = L("\(state.sendingText)。按住 \(state.companion.talk.display) 说话。")
            b.setAccessibilityLabel(L("米洛\(word)。\(state.sendingText)"))
        } else {
            item.length = NSStatusItem.squareLength
            b.title = ""
            b.imagePosition = .imageOnly
            b.toolTip = L("米洛：按住 \(state.companion.talk.display) 说话。暂不发送任何内容。")
            b.setAccessibilityLabel(L("米洛\(word)"))
        }
    }

    @objc func togglePopover() {
        guard let b = statusItem?.button else { return }
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            popover.performClose(nil)
            statusMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 4), in: b)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else if let p = commandPanel, p.isVisible {
            p.close()
        } else {
            showCommandBox()
        }
    }

    /// Right-click (or Control-click) on the menu-bar icon.
    func statusMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        m.addItem(withTitle: L("模型选择与加载"), action: nil, keyEquivalent: "").submenu = modelsSubmenu()
        let settings = NSMenuItem(title: L("设置…"), action: #selector(openSettingsWindow), keyEquivalent: ",")
        settings.target = self
        m.addItem(settings)
        m.addItem(withTitle: L("退出米洛"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    @objc func openSettingsWindow() { show("settings") }
    @objc func openModelsWindow() { state.wantedPane = .models; show("settings") }
    @objc func openModelRoleWindow(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let role = ModelRoleTab(rawValue: raw) {
            state.wantedModelTab = role
        }
        state.wantedPane = .models
        show("settings")
    }

    /// The app menu's update item follows the update phase (title, progress, enabled).
    func show(_ name: String) {
        popover.performClose(nil)
        if let w = windows[name] {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = AppWindows.make(name, state: state) { [weak self] in
            self?.windows[name]?.close()
            if name != "disclosure" { self?.state.connect() }  // accepting connects by itself
        }
        w.isReleasedWhenClosed = false
        w.center()
        windows[name] = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

enum AppWindows {
    static func make(_ name: String, state: AppState, onboardingDone: @escaping () -> Void = {}) -> NSWindow {
        let view: AnyView
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        var title = L("米洛")
        /// Set for windows the user can resize: the size they open at.
        var openSize: NSSize?
        switch name {
        case "onboarding":
            // A first run picks up where it left off (a relaunch for Screen
            // Recording); 重新运行首次设置 starts from the agent page.
            let flow = state.onboarded ? OnboardingFlow()
                : OnboardingFlow.resume(saved: state.onboardingResumeStep,
                                        .init(consentCovered: state.disclosureAccepted,
                                              permissionsGranted: PermissionsModel.allGranted))
            view = AnyView(OnboardingView(state: state, flow: flow, finish: onboardingDone))
            style.insert(.fullSizeContentView)
        case "settings":
            view = AnyView(SettingsView(state: state))
            title = L("设置")
            style.formUnion([.fullSizeContentView, .resizable])
            openSize = NSSize(width: 760, height: 740)
        case "history":
            view = AnyView(HistoryView(state: state))
            title = L("历史")
            style.formUnion([.fullSizeContentView, .resizable])
            openSize = NSSize(width: 780, height: 560)
        case "disclosure":
            view = AnyView(DisclosureView(state: state, done: onboardingDone))
            title = L("米洛发送什么")
        default:
            view = AnyView(PopoverView(state: state).background(.regularMaterial))
        }
        let host = NSHostingController(rootView: view)
        let w = NSWindow(contentViewController: host)
        w.styleMask = style
        w.title = title
        if name == "onboarding" {
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
        }
        if name == "settings" || name == "history" {
            // Quiet chrome like the mock: no visible title, content runs under the bar.
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
        }
        if let openSize {
            // Never taller than the screen has room for (menu bar and Dock excluded).
            let room = NSScreen.main?.visibleFrame.size ?? openSize
            w.setContentSize(NSSize(width: min(openSize.width, room.width), height: min(openSize.height, room.height - 20)))
        }
        return w
    }
}

/// 菜单栏图标：标志的 M 和星光，干活时右下角亮一个点。
enum StatusIcon {
    static func image(running: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: 0.19, y: 0.19)
            c.translateBy(x: -2.6, y: -4)
            c.setFillColor(running ? NSColor.labelColor.cgColor : .black)
            c.setStrokeColor(running ? NSColor.labelColor.cgColor : .black)
            c.setLineWidth(12)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            c.addPath(Mark.line.cgPath)
            c.strokePath()
            c.addPath(Mark.spark(27).cgPath)
            c.fillPath()
            if running {
                c.setBlendMode(.clear)
                c.fillEllipse(in: CGRect(x: 63, y: 65, width: 34, height: 34))
                c.setBlendMode(.normal)
                c.setFillColor(NSColor(Theme.Palette.canopy).cgColor)
                c.fillEllipse(in: CGRect(x: 68, y: 70, width: 24, height: 24))
            }
            return true
        }
        img.isTemplate = !running
        return img
    }
}

/// Global hotkey with press and release (push 唤起即听), via Carbon.
final class Hotkey {
    var ref: EventHotKeyRef?
    var handler: EventHandlerRef?
    let id: UInt32
    let down: () -> Void
    let up: () -> Void
    /// False when another app already registered the same shortcut.
    private(set) var registered = false

    init(id: UInt32, keyCode: UInt32, modifiers: UInt32, down: @escaping () -> Void, up: @escaping () -> Void) {
        self.id = id
        self.down = down
        self.up = up
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let data, let event else { return OSStatus(eventNotHandledErr) }
            let hk = Unmanaged<Hotkey>.fromOpaque(data).takeUnretainedValue()
            var hid = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hid)
            // Each shortcut has its own handler: pass the others' events on.
            guard hid.id == hk.id else { return OSStatus(eventNotHandledErr) }
            if GetEventKind(event) == UInt32(kEventHotKeyPressed) { hk.down() } else { hk.up() }
            return noErr
        }, 2, &types, me, &handler)
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x4646_4C4C), id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        registered = status == noErr
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

// MARK: - Entry

let argv = CommandLine.arguments
let app = NSApplication.shared
if let i = argv.firstIndex(of: "--render-onboarding"), i + 1 < argv.count {
    exit(MainActor.assumeIsolated { OnboardingRender.run(to: argv[i + 1]) } ? 0 : 1)
} else if let i = argv.firstIndex(of: "--shot"), i + 1 < argv.count {
    Shots.run(name: argv[i + 1], argv: argv)
} else if let i = argv.firstIndex(of: "--try-voice"), i + 1 < argv.count {
    VoiceTry.run(argv[i + 1], argv: argv)
} else if let i = argv.firstIndex(of: "--self-test"), i + 1 < argv.count {
    SelfTest.run(outDir: argv[i + 1])
} else {
    // 本机定制：滚动条一直显示，能直接用鼠标拖；默认自动隐藏时看不出设置页能往下滚。
    UserDefaults.standard.register(defaults: ["AppleShowScrollBars": "Always"])
    let delegate = AppDelegate()
    app.delegate = delegate
    // 本机定制：程序坞也放图标。macOS 菜单栏右侧图标多了会把 Freefall 的
    // 图标收进“«”里，只在菜单栏就找不到入口；点程序坞图标打开命令面板
    // （applicationShouldHandleReopen）。
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
