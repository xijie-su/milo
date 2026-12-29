import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: sidebar + grouped forms. Opens at 760 x 740 and can be resized.
struct SettingsView: View {
    @AppStorage(DailyCount.offKey) private var countOff = false
    @State private var letter = DeveloperNote()
    enum Pane: String, CaseIterable, Identifiable {
        case general, models, studio, voice, usage, safety, shortcuts, privacy, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return L("通用")
            case .voice: return L("语音")
            case .models: return L("模型")
            case .studio: return L("创作")
            case .usage: return L("用量")
            case .safety: return L("安全")
            case .shortcuts: return L("快捷键")
            case .privacy: return L("隐私")
            case .about: return L("关于")
            }
        }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .voice: return "waveform"
            case .models: return "cpu"
            case .studio: return "paintpalette.fill"
            case .usage: return "chart.bar.fill"
            case .safety: return "shield.fill"
            case .shortcuts: return "command"
            case .privacy: return "lock.fill"
            case .about: return "info"
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var reportNote: String?
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes 移除is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 3) {
                VStack(spacing: 7) {
                    PortraitView(state.secretary, side: 76, ring: .white.opacity(0.9)).shadow(color: .black.opacity(0.12), radius: 9, y: 4)
                    Text(state.secretary.name).font(.system(size: 16, weight: .bold)).foregroundStyle(P.ink)
                    statusDot
                }
                .padding(.top, 8).padding(.bottom, 16)
                ForEach(Pane.allCases) { p in sideRow(p) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(StageLight(state.secretary))
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: general
                case .models: models
                case .studio: StudioView(state: state)
                case .usage: usage
                case .safety: safety
                case .privacy: privacy
                case .shortcuts: shortcuts
                case .voice: voice
                case .about: about
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                Text((pane ?? .general).title).font(.system(size: 24, weight: .bold)).foregroundStyle(P.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
                    .background(page.opacity(0.94))  // scrolled rows pass under the title, not through it
            }
            .background(page.ignoresSafeArea())
        }
        .tint(P.canopy)
        .frame(minWidth: 640, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .onReceive(state.$wantedPane) { p in
            guard let p else { return }
            pane = p
            DispatchQueue.main.async { state.wantedPane = nil }
        }
    }

    /// 表单的卡片是系统的浅灰，底用纯白；用量页的卡片是白的，底用淡色。
    private var page: Color { pane == .usage || pane == .studio ? P.ground : Color.dynamic(0xFFFFFF, 0x0C1010) }

    private func sideRow(_ p: Pane) -> some View {
        let on = (pane ?? .general) == p
        return Button { pane = p } label: {
            HStack(spacing: 10) {
                Image(systemName: p.icon).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(on ? P.onCanopy : P.canopy).frame(width: 20)
                Text(p.title).font(.system(size: 13.5, weight: on ? .semibold : .regular)).foregroundStyle(on ? P.onCanopy : P.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? P.canopy : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    var usage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in TokenPanel(state.tokens) }
                Text(L("只算这台电脑问模型用掉的，记在本机的 ~/.freefall/usage.json，只有数字，没有说过的话。")).font(T.callout).foregroundStyle(P.ink2).padding(.horizontal, 4)
            }
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 24)
        }
    }

    var general: some View {
        Form {
            AutomationSection(state: state)
            Section(header: FormHeader(L("行为"))) {
                LanguageRow()
                LabeledContent(L("输入模式")) {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 356)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(L("速度")).accessibilityHidden(true)
                        Spacer()
                        Text(L("仔细")).font(T.caption).foregroundStyle(P.ink3)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                            .accessibilityLabel(L("速度"))
                        Text(L("快")).font(T.caption).foregroundStyle(P.ink3)
                    }
                    Text(L("「仔细」会在每一步后等待屏幕稳定。")).font(T.callout).foregroundStyle(P.ink2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("你的秘书"))
                    SecretaryPicker(who: $state.secretary)
                    Text(L("选谁就用谁的模样和声音；声音之后还能在「语音」里单独换。")).font(T.callout).foregroundStyle(P.ink2)
                    NameField(state: state).padding(.top, 6)
                }
                Toggle(isOn: $state.showPet) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("桌面头像"))
                        Text(L("会说话、有表情。点一下打开输入框，按住说话，右键有菜单。拖到屏幕左右边上，闲着时会缩进去半张脸。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(L("头像大小"), selection: $state.petFace) {
                    ForEach(DesktopPet.sizes, id: \.face) { Text($0.name).tag($0.face) }
                }
                .disabled(!state.showPet)
                Toggle(L("显示小助手"), isOn: $state.showBuddy)
                Toggle(L("空闲时跟随我的光标"), isOn: $state.followCursor)
            }
            Section(header: FormHeader(L("在屏幕上标注"))) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("允许米洛在我的屏幕上标注"))
                        Text(L("方框、箭头、编号步骤、备注和文字回答。按 Esc 清除；点击可关闭单个标注。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("让模型看到它的标注"))
                        Text(L("开启：标注会出现在截图中，模型可以核对自己画在哪里。隐私模式从不包含标注。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(L("指针速度"), selection: $state.cursorSpeed) {
                    Text(L("慢")).tag(Theme.Buddy.Speed.slow)
                    Text(L("正常")).tag(Theme.Buddy.Speed.normal)
                    Text(L("快")).tag(Theme.Buddy.Speed.fast)
                }
                .pickerStyle(.segmented)
            }
            startupSection
            Section(header: FormHeader(L("设置"))) {
                LabeledContent(L("首次设置")) {
                    Button(L("重新运行首次设置")) { state.runOnboarding() }
                        .accessibilityHint(L("从头开始运行首次设置。你的设置和同意记录会保留。"))
                }
            }
        }
    }

    @ViewState var askHandsOff = false

    var safetySection: some View {
        Section(header: FormHeader(L("安全"))) {
            Toggle(isOn: Binding(get: { !state.confirmRisky }, set: { on in
                if on { askHandsOff = true } else { state.confirmRisky = true }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("完全放手"))
                    Text(L("除了花真钱，别的都直接做，不再一个个问你。游戏里的金币、元宝、点券不算花钱")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            .alert(L("以后都不问你了？"), isPresented: $askHandsOff) {
                Button(L("打开")) { state.confirmRisky = false }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("打开以后，发消息、删东西、改设置、退出应用，米洛都直接做，用声音说的和别的设备派来的也一样。它听错或看错时，没有人替你拦一下。") + "\n\n"
                     + L("还会停下来等你的只有花真钱（付款、转账、充值）。随时能在这里关掉，连按两次 Esc 能马上停住它。"))
            }
            Stepper(value: $state.countdown, in: 1...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(L("确认倒计时")); Spacer(); Text(L("\(state.countdown) 秒")).font(T.mono.monospacedDigit()).foregroundStyle(P.ink2) }
                    Text(L("确认等待多久。如果不点「现在」，米洛就不会执行。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("允许接管模式"))
                    Text(L("「接管」会使用你真实的鼠标和键盘。连按两次 Esc 停止。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent(L("停止")) { Text(L("连按两次 Esc，始终开启")).foregroundStyle(P.ink2) }
            VStack(alignment: .leading, spacing: 4) {
                Picker(L("指针灵敏度"), selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(state.pointerTolerance.note + L(" 用于「接管」和「预演」模式。")).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var brainSection: some View {
        Section(header: FormHeader(L("大脑"))) {
            LabeledContent(L("大脑")) {
                HStack(spacing: 8) {
                    statusDot
                    TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 230)
                    if case .unreachable = state.status { Button(L("重试")) { state.connect() } }
                }
            }
            if let note = state.brainNote {
                Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            }
            Toggle(isOn: $state.autoStartBrain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("自动启动大脑"))
                    Text(L("当本机的大脑地址没有响应时，米洛会用你的模型和密钥启动一个。"))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent(L("服务商和模型")) {
                HStack {
                    Picker("", selection: Binding(get: { state.provider }, set: { name in
                        state.provider = name
                        state.model = ModelChoice.preselectedModel(provider: name)
                        state.brainSettingsChanged()
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { Text(Words.shown($0.name)).tag($0.name) }
                    }.labelsHidden().frame(width: 150)
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 130)
                        .onSubmit { state.brainSettingsChanged() }
                }
            }
            PlanNote(state: state)
            ModelPicksNote(provider: state.provider, model: state.model)
            ChatGPTPlanRow(state: state)
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return (L("已连接"), P.landed)
            case .connecting: return (L("连接中"), P.hold)
            case .unreachable: return (L("无法连接"), P.cutaway)
            case .off: return (L("未连接"), P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount = "OPENAI_API_KEY"

    var models: some View {
        ThreeModelsView(state: state)
    }

    var safety: some View { Form { safetySection } }

    var privacy: some View {
        Form {
            Section(header: FormHeader(L("什么会离开你的 Mac"))) {
                Picker(L("共享"), selection: $state.captureMode) {
                    Text(L("整个屏幕")).tag(CaptureMode.screen)
                    Text(L("仅一个应用")).tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker(L("共享应用"), selection: $state.privateApp) {
                        Text(L("选择应用")).tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(state.sendingText + Words.stop).font(T.callout).foregroundStyle(P.ink2)
                Text(state.captureMode == .screen
                     ? L("米洛运行时，你正在用的显示器上的所有窗口都会发送给模型，连同你的声音和你正在用的应用的文字。")
                     : L("只发送该应用的窗口，其余全部遮黑；米洛也只在该应用里读取和操作。"))
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.memoryEnabled {
                    Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                if let who = state.helpers.load().expertName {
                    Text(L("请教 \(Words.shown(who)) 时，会把问题和当时屏幕上的文字发给它，不发画面。")).font(T.callout).foregroundStyle(P.ink2)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Section(header: FormHeader(L("使用人数"))) {
                Toggle(L("把我算进今天的使用人数"), isOn: Binding(get: { !countOff }, set: { countOff = !$0 }))
                Text(L("用到米洛的那天，向开发者报一次数，只有三样：是 Mac 还是手机、版本号、界面语言。不带任何编号，看不出是谁，也不含你说的话和屏幕内容。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader(L("模型看到什么"))) {
                Toggle(L("让模型看到米洛"), isOn: $state.letModelSeeFreefall)
                Text(L("关闭：小助手、提示条和弹出框不会出现在屏幕录制中。")).font(T.callout).foregroundStyle(P.ink2)
                Toggle(L("打开的软件切到最前面"), isOn: $state.raiseOpenedApps)
                Text(L("只在看整个屏幕时有效。打开：它打开的软件会切到最前，你和模型都能看到。关闭：后台模式下，软件留在你的窗口后面。鼠标不会移动。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            lessonsSection
            memorySection
            appNotesSection
            Section(header: FormHeader(L("权限"))) {
                let granted = state.currentPermissions()
                permissionRow(L("屏幕录制"), granted.screenRecordingWorks) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow(ControlPermission.name(), granted.accessibility) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                if let note = ControlPermission.note() {
                    Text(note).font(T.callout).foregroundStyle(P.ink2)
                }
                if let stale = InputReadiness.staleGrantNote(granted) {
                    Text(stale).font(T.callout).foregroundStyle(P.ink2)
                }
                permissionRow(L("麦克风"), mic.status == .authorized,
                              button: mic.status == .notDetermined ? L("允许") : L("打开")) {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = L("打开"), action: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                Button(button, action: action)
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader(L("按键"))) {
                LabeledContent(L("按住说话")) {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent(L("打开指令框")) {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                LabeledContent(L("停止一切")) { Keycap(text: "Esc Esc") }
                LabeledContent(L("另一组停止快捷键")) {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent(L("确认 / 取消")) { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
                if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                Text(L("连按两次 Esc 永远可以停止一切，不可更改。macOS 已占用的快捷键（聚焦、截屏、切换应用等）会被拒绝。"))
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.talk != .defaultTalk {
                    Button(L("恢复为 ⌃Space")) { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var voice: some View {
        Form {
            Section(header: FormHeader(L("语音"))) {
                Picker(L("麦克风"), selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text(L("系统默认")).tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text(L("未连接（系统默认）")).tag(uid)
                    }
                }
                LabeledContent(L("格式")) { Text(L("24 kHz 单声道，40 毫秒一块")).font(T.mono).foregroundStyle(P.ink2) }
                Text(L("按住说话键时麦克风会打开，实时模式开启期间保持打开。所选的麦克风被拔掉后会回退到系统默认。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader(L("实时模式"))) {
                Picker(L("喊一次名字之后"), selection: $state.ears.stay) {
                    ForEach(EarsFile.choices, id: \.self) { n in
                        Text(n == 0 ? L("每句话都要先喊名字") : L("接着听 \(n) 秒")).tag(n)
                    }
                }
                Toggle(isOn: $state.ears.same_voice) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("只听刚才喊它的那个人"))
                        Text(L("喊一次名字就能一直聊：它答完，在这段时间里接着说就行。说“没事了”就结束。旁边别人说的话它不接；声音只在本机比对，不存下来。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                .disabled(state.ears.stay == 0)
            }
            Section(header: FormHeader(L("语音转文字"))) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("语音留在本机"))
                        Text(L("你的语音由本机的 Whisper 服务器转成文字（\(BrainLaunch.Voice.localURL)），绝不发送到云端。请求的文字仍会发给你选的模型。开启期间实时模式会关闭，因为它会把语音发给模型。服务器设置一次即可：见 README 的「Voice that stays on your Mac」一节。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                        if let m = LocalSpeechModel.named(state.speechModel) {
                            // The model wins over this switch, so off here does not mean Live can start.
                            Text(L("\(m.name) 已在下方语音识别中选中。它在使用时实时模式会关闭，即使这个开关是关的。"))
                                .font(T.callout).foregroundStyle(P.ink2)
                        }
                    }
                }
                Picker(L("语言"), selection: Binding(get: { state.voiceLanguage }, set: { code in
                    state.voiceLanguage = code
                    state.brainSettingsChanged()
                })) {
                    ForEach(BrainLaunch.Voice.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                Text(L("你说的语言。会用于语音转文字，并告诉模型如何理解你的请求。适用于米洛启动的大脑。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader(L("朗读回复"))) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("朗读回复"))
                        Text(L("默认关闭。回答始终显示在屏幕上；打开后会同时朗读。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(L("朗读语音"), selection: $state.voiceEngine) {
                    Text(L("自己的语音服务（更自然）")).tag(SpeechSettings.Engine.local)
                    Text(L("苹果自带")).tag(SpeechSettings.Engine.system)
                    Text(L("ChatGPT 会员（不用密钥）")).tag(SpeechSettings.Engine.member)
                    Text(L("OpenAI（云端）")).tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker(L("语音"), selection: $state.voiceName) {
                    if ![.local, .member].contains(state.voiceEngine) { Text(L("默认")).tag("") }
                    if state.voiceEngine == .local {
                        ForEach(SpeechSettings.localVoices, id: \.id) { v in
                            Text(v.name).tag(v.id == SpeechSettings.localVoices[0].id ? "" : v.id)
                        }
                    } else if state.voiceEngine == .member {
                        ForEach(SpeechSettings.memberVoices, id: \.id) { v in
                            Text(v.name).tag(v.id == SpeechSettings.memberVoices[0].id ? "" : v.id)
                        }
                    } else if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                if state.voiceEngine == .local {
                    TextField(L("服务地址"), text: $state.voiceServer.url, prompt: Text(verbatim: "http://127.0.0.1:8179/v1"))
                        .autocorrectionDisabled().disabled(!state.voiceOn)
                    if !state.voiceServer.url.isEmpty {
                        TextField(L("模型名"), text: $state.voiceServer.model, prompt: Text(verbatim: "zonos3-small")).autocorrectionDisabled().disabled(!state.voiceOn)
                        Picker(L("采样率"), selection: $state.voiceServer.rate) { ForEach([24_000, 44_100, 48_000], id: \.self) { Text(verbatim: "\($0) Hz").tag($0) } }
                            .disabled(!state.voiceOn)
                    }
                }
                HStack {
                    Text(L("语速")).accessibilityHidden(true)
                    Spacer()
                    Text(L("慢")).font(T.caption).foregroundStyle(P.ink3)
                    Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                        .accessibilityLabel(L("语速"))
                    Text(L("快")).font(T.caption).foregroundStyle(P.ink3)
                }
                .disabled(!state.voiceOn || [.local, .member].contains(state.voiceEngine))  // 这两种只有正常语速
                LabeledContent(L("语音模型设置")) {
                    Button(L("去「模型 › 语音」选择与加载")) {
                        state.wantedModelTab = .voice
                        state.wantedPane = .models
                    }
                }
                LabeledContent(L("测试")) {
                    Button(L("播放测试回复")) { state.playTestReply() }
                        .accessibilityHint(L("用所选声音朗读一句示例。无需麦克风。"))
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .local
                     ? L("由你自己的语音服务器生成，文字不上公网。连不上时自动改用苹果自带的声音。说话键或 Esc 立即停止。")
                     : state.voiceEngine == .member
                     ? L("回复的文字会发给 OpenAI，用你在 Codex 里登录的 ChatGPT 会员来念。第一句要等几秒接通。这是 OpenAI 还在试验的功能，不通时自动改用苹果自带的声音。")
                     : state.voiceEngine == .system
                     ? L("在本机朗读：无需密钥，什么都不会离开你的电脑。说话键或 Esc 立即停止。")
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? L("每条回复的文字都会用你的 OpenAI 密钥发送给 OpenAI，并边生成边播放。说话键或 Esc 立即停止。")
                        : L("需要 OpenAI 密钥（设置 > 模型）。在那之前回复会在本机朗读。")))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            // Last: its list of models to download is long, and pushed 朗读回复 out of sight.
            SpeechRecognitionSection(state: state)
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader(L("启动"))) {
            Toggle(L("登录时打开米洛"), isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            }))
            if let launchNote { Text(launchNote).font(T.callout).foregroundStyle(P.ink2) }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var lessons: [Lesson] = []
    @ViewState var openLesson: String?

    /// 本机定制：学习模式里教会它的做法。
    var lessonsSection: some View {
        Section(header: FormHeader(L("学会的做法"))) {
            Text(L("说“\(state.secretary.name)，学习模式，我教你发日报”，或点下面的按钮，然后自己做一遍，边做边说，做完说“教完了”。它看着你点了什么、听你说的，写成做法；以后让它做同一件事就照着做。学的时候，画面和你说的话只发给你选的模型，学完就丢；密码框不看。做法保存在本机的 ~/.freefall/lessons.json。"))
                .font(T.callout).foregroundStyle(P.ink2)
            if lessons.isEmpty {
                Text(L("还没有教过它。")).font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(lessons) { x in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(x.title)
                        Spacer()
                        Button(openLesson == x.id ? L("收起") : L("看步骤")) { openLesson = openLesson == x.id ? nil : x.id }
                        Button(L("删除")) {
                            try? state.lessons.remove(x.id)
                            lessons = state.lessons.load()
                        }
                    }
                    if openLesson == x.id {
                        Text(x.details).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button(state.learning == "watching" ? L("教完了") : L("现在教它一件事")) { state.teach() }
                .disabled(state.status != .connected || state.learning == "writing")
        }
        .onAppear { lessons = state.lessons.load() }
        .onChange(of: state.learning) { _, _ in lessons = state.lessons.load() }
    }

    @ViewState var memoryContents = MemoryStore.Contents()
    @ViewState var facts: [LongMemoryFile.Fact] = []
    @ViewState var past = 0

    func readMemory() {
        memoryContents = state.memory.load()
        (facts, past) = (state.longMemory.facts(), state.longMemory.past)
    }

    var memorySection: some View {
        Section(header: FormHeader(L("记忆"))) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("记住我最近的任务和偏好（说“记住……”“以后……”就会存成偏好）"))
                    Text(L("只保存在本机的 ~/.freefall/memory.json 中（只有你能读取）。每次请求会把简短摘要发给所选模型，让它结合你的情况规划。除此之外不会离开本机。"))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: Binding(get: { state.longMemoryOn }, set: { state.longMemoryOn = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("长记忆：一直记得你说过的事，和以前让它做过的事"))
                    Text(L("姓名、习惯、日期这类你说过的事，和每次让它做了什么、结果怎样，都只记在本机的 ~/.freefall/long-memory.json 中（只有你能读取）。每次只挑有关的几条发给所选模型。密码、验证码、卡号不记。"))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            ForEach(facts) { f in
                LabeledContent(L("记得")) {
                    HStack {
                        Text(f.text).font(T.callout).lineLimit(2).textSelection(.enabled)
                        Button(L("删除")) {
                            try? state.longMemory.remove(f.id)
                            readMemory()
                        }
                    }
                }
            }
            if past > 0 {
                Text(L("做过的事记着 \(past) 件，占 \(Int64(state.longMemory.bytes).formatted(.byteCount(style: .file)))。")).font(T.callout).foregroundStyle(P.ink2)
            }
            if memoryContents.isEmpty && facts.isEmpty && past == 0 {
                Text(L("还没有保存的记忆。")).font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent(L("偏好")) {
                        HStack {
                            Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled)
                            Button(L("删除")) {
                                state.forget(e)
                                readMemory()
                            }
                        }
                    }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent(L("任务")) { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button(L("清空记忆")) {
                state.clearMemory()
                readMemory()
            }
            .disabled(memoryContents.isEmpty && facts.isEmpty && past == 0)
        }
        .onAppear { readMemory() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Freefall works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader(L("单个应用的备注"))) {
            Text(L("只在一个应用里让模型遵循的说明，比如在邮件应用里怎么署名。某个应用的备注只会在该应用是米洛正在操作或位于前台的应用时随请求发送，绝不发给其他应用，也不会关闭确认。"))
                .font(T.callout).foregroundStyle(P.ink2)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text(L("大脑配置中已关闭备注（app_notes = false），因此不会发送备注。"))
                    .font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button(L("移除")) { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker(L("应用"), selection: $noteApp) {
                Text(L("选择正在运行的应用")).tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField(L("备注"), text: $noteText, prompt: Text(L("单行备注，最多 200 字")))
            Button(L("添加")) {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            L("删除 \(removeNotesApp ?? L("此应用"))?"),
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("删除所有备注"), role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button(L("取消"), role: .cancel) { removeNotesApp = nil }
        } message: {
            Text(L("这个应用的所有备注都会被删除，且无法撤销。"))
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var about: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SecretaryMark(size: 56)
                    VStack(alignment: .leading) {
                        Text(L("米洛")).font(T.title)
                        Text(L("版本 \(Freefall.version)。模型随你换。")).font(T.callout).foregroundStyle(P.ink2)
                        Text(L("纯开源免费（个人及年营收 100 万美元以下团队）；年营收超 100 万美元需商业授权（通过下方留言或 GitHub 联系获取授权邮箱协商）。上游 Freefall 保留 MIT 许可。")).font(T.caption).foregroundStyle(P.ink2)
                    }
                }
            }
            Section(header: FormHeader(L("留言给开发者"))) {
                TextField(L("留言"), text: $letter.text, prompt: Text(L("哪里好用，哪里不好用，还想要什么")), axis: .vertical).lineLimit(4...10).labelsHidden()
                TextField(L("联系方式"), text: $letter.contact, prompt: Text(L("想要回复就留一个，微信、邮箱都行，可以不填")))
                HStack {
                    Text(verbatim: "\(letter.length) / \(DeveloperNote.longest)").font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                    Spacer()
                    Button(letter.state == .sending ? L("正在发…") : L("发送")) { Task { await letter.send() } }.disabled(!letter.ready)
                }
                Text(letter.said).font(T.callout).foregroundStyle(letter.state == .failed ? P.cutaway : letter.state == .sent ? P.landed : P.ink2)
            }
            Section(header: FormHeader(L("出问题了？"))) {
                HStack {
                    Button(L("复制诊断报告")) { reportNote = state.pasteboard.write(state.diagnosticReport()) ? L("已复制") : L("复制失败") }
                    if let reportNote { Text(reportNote).font(T.caption).foregroundStyle(P.ink2) }
                }
                Text(DiagnosticReport.contents).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }
}

/// The language of the app itself. What it is read from is read once, so a change shows after a restart.
private struct LanguageRow: View {
    @AppStorage(Words.choiceKey) private var chosen = ""
    @State private var shown = UserDefaults.standard.string(forKey: Words.choiceKey) ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(L("界面语言"), selection: $chosen) {
                Text(L("跟随系统")).tag("")
                ForEach(Words.codes, id: \.self) { Text(Words.names[$0] ?? $0).tag($0) }
            }
            if chosen != shown {
                HStack {
                    Text(L("重新打开米洛后生效。")).font(T.callout).foregroundStyle(P.ink2)
                    Spacer()
                    Button(L("现在重新打开")) { UpdateController.reopen() }
                }
            }
        }
    }
}
