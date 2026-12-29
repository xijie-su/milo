import FreefallClient
import FreefallCore
import SwiftUI

/// Menu-bar popover: ask, pick a mode, watch the steps. Width 360.
struct PopoverView: View {
    @ObservedObject var state: AppState
    var openSettings: () -> Void = {}
    var openHistory: () -> Void = {}
    /// The tallest the box may be on the screen it opens on
    /// (`CommandBox.maxHeight`); nil for previews and `--shot` renders.
    var maximumHeight: CGFloat?
    /// 本机定制：在可以拉大拉小的窗口里（CommandPanel），内容铺满窗口。
    var resizable = false
    var onNaturalHeight: (CGFloat) -> Void = { _ in }
    @ViewState private var boxHeight: CGFloat = 0
    @ViewState private var scrollHeight: CGFloat = 0
    @ViewState private var activityHeight: CGFloat = 0
    @ViewState private var expertLabel: String?
    @ViewState private var volumeOpen = CommandLine.arguments.contains("--volume")
    @ObservedObject private var volume = OwnVolume.shared
    @FocusState var askFocused: Bool

    /// The controller for the popover or the floating window. AppKit places
    /// the popover from the view's size when the controller is attached, so
    /// the measured size is set first: a size that changed after placing
    /// pushed the box past the screen edge or under the menu bar (#854, #1007).
    func makeController() -> NSHostingController<PopoverView> {
        let host = NSHostingController(rootView: self)
        host.sizingOptions = [.preferredContentSize]
        host.view.setFrameSize(host.preferredContentSize)
        return host
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                header
                if volumeOpen { VolumeRow().card(10, radius: 18) }
                if let note = state.brainNote, state.status != .connected { brainProblem(note).card(12, radius: 18) }
                if let offer = state.modelOffer { modelOffer(offer) }
                askField
                talkHint
                if let note = state.talkMovedNote ?? state.shortcutNote { shortcutNotice(note, dismissable: state.talkMovedNote != nil) }
                if let note = state.updateNote { updateNotice(note) }
                mode.card(12, radius: 20)
                threeModelsBar.card(10, radius: 18)
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
            if maximumHeight != nil {
                // Its natural height until the screen runs out; then only the
                // answer, the steps and Recent scroll, and the controls stay.
                ScrollView {
                    activity.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { activityHeight = $0 }
                }
                .frame(idealHeight: activityHeight, maxHeight: resizable ? .infinity : activityHeight)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { scrollHeight = $0 }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                activity
            }
            footer.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 12)
        }
        .modifier(BoxSize(maximumHeight: maximumHeight, resizable: resizable))
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { boxHeight = $0 }
        .onChange(of: boxHeight - scrollHeight + activityHeight) { _, h in if resizable { onNaturalHeight(h) } }
        .background(StageLight(state.secretary, strength: 0.85))
        .onAppear {
            expertLabel = state.helpers.load().expert.flatMap { $0.model ?? $0.spec }
        }
    }

    private var activity: some View {
        VStack(spacing: 10) {
            if let a = state.answer { answerCard(a) }
            if let t = state.current { now(t) }
            recent
        }
        .padding(.horizontal, 14).padding(.bottom, 4)
    }

    /// 头像旁边的大字：闲着时打招呼，忙的时候说在干什么。
    private var headline: String {
        let s = state.menuBarActivity.displayLabel
        guard state.status == .connected, s == .idle else { return statusText.0 }
        let h = Calendar.current.component(.hour, from: Date())
        return (h < 5 ? L("夜深了") : h < 11 ? L("早上好") : h < 13 ? L("中午好") : h < 18 ? L("下午好") : L("晚上好")) + L("，要我做什么？")
    }

    var statusText: (String, Color) {
        switch state.status {
        case .off: return (L("未连接"), P.ink3)
        case .connecting: return (L("连接中"), P.hold)
        case .unreachable: return (L("无法连接"), P.cutaway)
        case .connected:
            let s = state.menuBarActivity.displayLabel
            return s == .idle ? (L("就绪"), P.landed) : (BuddyState.shown(s.word), s.dot)
        }
    }

    /// Why the brain is not there, in plain words, with a retry.
    func brainProblem(_ note: String) -> some View {
        let failed: Bool = { if case .unreachable = state.status { return true }; return false }()
        return HStack(alignment: .top, spacing: 8) {
            if failed {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(P.cutaway)
            } else {
                ProgressView().controlSize(.mini)
            }
            Text(note).font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            if failed { Button(L("重试")) { state.connect() }.buttonStyle(LinkButton()) }
        }
        .accessibilityElement(children: .combine)
    }

    /// The selected model cannot do real work (the 演示模型, or no key):
    /// say so plainly and offer one click to a model that can.
    func modelOffer(_ offer: ModelChoice.Offer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(P.hold)
                Text(offer.note).font(T.callout).foregroundStyle(P.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                Button(offer.title) { if !state.acceptModelOffer() { openSettings() } }.buttonStyle(PrimaryButton())
                if offer.provider != nil {
                    Button(L("其他模型")) { openSettings() }.buttonStyle(LinkButton())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(12, radius: 18)
        .onAppear { if state.chatgptSignIn == .unchecked { state.checkChatGPTPlan() } }
    }

    /// What streams, and to whom, while connected.
    var sending: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(P.ink3)
            Text(state.sendingText).font(T.caption).foregroundStyle(P.ink2).lineLimit(2)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    var header: some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 0.2)) { t in
                LiveHead(state.secretary, side: 76, face: 60, ring: .white.opacity(0.9),
                         cue: HeadCue(mood: HeadMood(state.menuBarActivity.displayLabel), speaking: SelfTalk.shared.isOn(now: t.date)))
            }
            .frame(width: 60, height: 60)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(headline).font(.system(size: 17, weight: .bold)).foregroundStyle(P.ink).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 5) {
                    Circle().fill(statusText.1).frame(width: 7, height: 7)
                    Text(state.menuBarActivity.displayLabel == .idle || state.status != .connected ? "\(state.secretary.name) · \(statusText.0)" : state.secretary.name).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button { withAnimation(Theme.Motion.snappy) { volumeOpen.toggle() } } label: {
                Image(systemName: volume.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(volume.level == 0 ? P.cutaway : volumeOpen ? P.canopy : P.ink)
                    .frame(width: 32, height: 32).glass(Circle())
            }
            .buttonStyle(.plain)
            .help(L("音量：只管我自己的声音"))
            .accessibilityLabel(L("音量"))
            Button(action: openSettings) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 13, weight: .medium)).foregroundStyle(P.ink)
                    .frame(width: 32, height: 32).glass(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("设置"))
        }
        .padding(.bottom, 2)
    }

    var askField: some View {
        HStack(spacing: 6) {
            Button { state.listening ? state.stopListening() : state.startListening() } label: {
                Image(systemName: state.listening ? "waveform" : "mic.fill").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(state.listening ? P.onCanopy : P.canopy)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(state.listening ? P.canopy : P.canopySoft))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.listening ? L("停止聆听") : L("说话"))
            .help(L("说话：按住 \(state.companion.talk.display)"))
            TextField(L("交代一件事"), text: $state.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(P.ink)
                .focused($askFocused)
                .onSubmit { state.ask(state.draft) }
            if !state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { state.ask(state.draft) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(P.onCanopy)
                        .frame(width: 32, height: 32).background(Circle().fill(P.canopy))
                }
                .buttonStyle(.plain).accessibilityLabel(L("发送")).transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 5)
        .frame(height: 46)
        .background(Capsule().fill(P.surface).shadow(color: .black.opacity(0.07), radius: 10, y: 4))
        .overlay(Capsule().stroke(P.canopy.opacity(askFocused ? 0.55 : 0), lineWidth: 1.5))
        .animation(Theme.Motion.snappy, value: state.draft.isEmpty)
    }

    /// The talk shortcut, in words, right under the field (users asked for a
    /// shortcut that already existed), plus the instant commands.
    var talkHint: some View {
        HStack(spacing: 5) {
            Text(L("按住")).font(T.caption).foregroundStyle(P.ink2).lineLimit(1).minimumScaleFactor(0.8)
            Keycap(text: state.companion.talk.display)
            Text(L("在任何应用中说话")).font(T.caption).foregroundStyle(P.ink2).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(L("即时：“向下滚动”")).font(T.caption).foregroundStyle(P.ink2).lineLimit(1).minimumScaleFactor(0.8)
                .help(L("即时命令无需模型：") + Freefall.instantExamples.joined(separator: ", "))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("说话快捷键：在任何应用中按住 \(state.companion.talk.words)"))
    }

    /// Under the talk hint: the shortcut was changed for this Mac, or the
    /// chosen one is held by macOS or another app (also in Settings > Shortcuts).
    func shortcutNotice(_ note: String, dismissable: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "keyboard").font(.system(size: 10)).foregroundStyle(P.hold)
            Text(note).font(T.caption).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if dismissable {
                Button(L("好")) { state.talkMovedNote = nil }.buttonStyle(LinkButton())
            } else {
                Button(L("更改")) { openSettings() }.buttonStyle(LinkButton())
            }
        }
    }

    /// The opt-in daily check found a newer release: it only tells, the user downloads.
    func updateNotice(_ note: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "arrow.down.circle").font(.system(size: 10)).foregroundStyle(P.sky)
            Text(note).font(T.caption).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(L("下载…")) { state.openUpdate() }.buttonStyle(LinkButton())
            Button(L("稍后")) { state.updateNote = nil }.buttonStyle(LinkButton())
        }
        .accessibilityElement(children: .contain)
    }

    /// Live: always-on voice + screen session (README: 实时模式).
    var liveToggle: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(state.live ? P.onCanopy : P.canopy)
                .frame(width: 30, height: 30).background(Circle().fill(state.live ? P.canopy : P.canopySoft))
            VStack(alignment: .leading, spacing: 1) {
                Text(L("实时")).font(T.headline).foregroundStyle(P.ink)
                Text(state.live ? (state.liveDetail ?? L("正在倾听并观看")) : (state.voiceStaysLocal ? L("不用按键：说“\(state.secretary.name)，打开计算器”") : L("一边看一边操作，同时听你说话")))
                    .font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { state.live }, set: { state.setLive($0) }))
                .toggleStyle(CanopySwitch()).fixedSize()
                .accessibilityLabel(L("实时模式"))
        }
    }

    var mode: some View {
        VStack(alignment: .leading, spacing: 9) {
            liveToggle
            ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent)
            Text(BrainLaunch.provider(named: state.provider).scripted && state.mode != .guide
                 ? L("演示模型始终以预演（或指导）模式运行：只规划，不点击。")
                 : state.mode.note).font(T.callout).foregroundStyle(P.ink2)
                .animation(Theme.Motion.snappy, value: state.mode)
        }
    }

    /// 三个模型快捷入口：一眼看到操作 / 军师 / 语音当前用的是谁，点一下直达对应选择与加载页。
    var threeModelsBar: some View {
        let voiceText: String = {
            guard state.voiceOn else { return L("关闭") }
            switch state.voiceEngine {
            case .local: return state.voiceServer.model.isEmpty ? "8179" : state.voiceServer.model
            case .member: return "ChatGPT"
            case .system: return L("系统")
            case .openai: return "OpenAI"
            }
        }()
        return HStack(spacing: 6) {
            modelQuickPill(.hands, name: state.model.isEmpty ? L("未选") : state.model, on: state.status == .connected)
            modelQuickPill(.expert, name: (expertLabel?.isEmpty == false ? expertLabel! : L("未开")), on: expertLabel?.isEmpty == false)
            modelQuickPill(.voice, name: voiceText, on: state.voiceOn)
        }
    }

    func modelQuickPill(_ role: ModelRoleTab, name: String, on: Bool) -> some View {
        Button {
            state.wantedModelTab = role
            state.wantedPane = .models
            openSettings()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Circle().fill(on ? role.tint : P.ink3.opacity(0.4)).frame(width: 6, height: 6)
                    Text(role.title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(P.ink2).lineLimit(1).minimumScaleFactor(0.82)
                }
                Text(name).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(P.ink).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(role.tint.opacity(on ? 0.08 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(on ? role.tint.opacity(0.28) : P.hairline, lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("选择或加载\(role.title)"))
    }

    /// The latest answer in words: copy it, or type it into the field you were in.
    func answerCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: state.answerIsProblem ? L("发生了什么") : L("回答"),
                          trailing: AnyView(Button(L("关闭")) { state.answer = nil }.buttonStyle(LinkButton())))
            Text(text).font(T.body).foregroundStyle(P.ink).lineLimit(6).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button(L("复制")) { state.copyAnswer() }.buttonStyle(SecondaryButton())
                if !state.answerIsProblem {  // an error is for reading, never for typing into an app
                    Button(L("插入")) { state.insertAnswer() }.buttonStyle(SecondaryButton())
                        .help(L("通过安全检查，在当前模式下把答案输入到你刚才所在的输入框。"))
                } else {
                    Button(L("复制诊断报告")) { state.copyReport() }.buttonStyle(SecondaryButton())
                        .help(DiagnosticReport.contents)
                }
                Spacer()
                if let note = state.answerNote { Text(note).font(T.caption).foregroundStyle(P.ink2) }
            }
        }
        .card(14, radius: 20)
    }

    func now(_ t: TaskRecord) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(text: L("现在"))
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(t.title).font(T.headline).foregroundStyle(P.ink).lineLimit(1)
                        Spacer()
                        Text(elapsed(t.duration)).font(T.mono.monospacedDigit()).foregroundStyle(P.ink2)
                        Button { state.stop() } label: {
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 1.5).fill(P.cutaway).frame(width: 7, height: 7)
                                Text(L("停止")).font(T.label).foregroundStyle(P.ink)
                            }
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(Capsule().fill(P.cutaway.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("停止任务"))
                    }
                    .padding(.bottom, 8)
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(P.hairlineStrong).frame(width: 1).padding(.leading, 7.5).padding(.vertical, 8)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(t.steps) { s in
                                stepRow(s, time: ctx.date.timeIntervalSinceReferenceDate)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                    }
                }
                .animation(Theme.Motion.soft, value: t.steps)
            }
            .card(14, radius: 20)
        }
    }

    func stepRow(_ s: Step, time: Double) -> some View {
        HStack(spacing: 8) {
            StepGlyph(status: s.status, time: time).background(Circle().fill(P.surface))
            Text(s.text).font(s.status == .active || s.status == .waiting ? T.headline : T.body)
                .foregroundStyle(s.status == .todo ? P.ink3 : P.ink).lineLimit(1)
            Spacer()
            if s.status == .waiting {
                Text(L("\(state.countdown) 秒后")).font(T.mono).foregroundStyle(P.hold)
            } else if s.totalMs > 0 {
                Text(String(format: L("%.1f 秒"), s.totalMs / 1000)).font(T.mono.monospacedDigit()).foregroundStyle(P.ink3)
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
        .accessibilityValue(L("\(s.status.rawValue), \(String(format: "%.1f", s.totalMs / 1000)) 秒"))
    }

    var recent: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(text: L("最近"), trailing: AnyView(Button(L("查看全部"), action: openHistory).buttonStyle(LinkButton())))
            if state.recent.isEmpty {
                Text(L("还没有。在上面说点什么吧。")).font(T.callout).foregroundStyle(P.ink2).frame(height: 26)
            }
            ForEach(state.recent) { t in
                HStack(spacing: 8) {
                    StepGlyph(status: t.landed ? .done : .failed)
                    Text(t.title).font(T.body).foregroundStyle(P.ink).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(formatDuration(t.duration)).font(T.mono.monospacedDigit()).foregroundStyle(P.ink3)
                    Text(ago(t.started)).font(T.caption).foregroundStyle(P.ink3).lineLimit(1).fixedSize().frame(minWidth: 40, alignment: .trailing)
                }
                .frame(height: 26)
                .accessibilityElement(children: .combine)
            }
        }
        .card(14, radius: 20)
    }

    var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.status == .connected { sending }
            links
        }
    }

    private var links: some View {
        HStack(spacing: 14) {
            Button { state.wantedPane = .usage; openSettings() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chart.bar.fill").font(.system(size: 10)).foregroundStyle(P.canopy)
                    // 大脑随时在记账，念话的也算：开着就每秒看一次，不等别的东西变。
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let n = state.tokens.last(1).last?.total ?? 0
                        Text(L("今天 \(TokenText.full(n)) token")).monospacedDigit().contentTransition(.numericText()).animation(.default, value: n)
                    }
                }
            }
            .buttonStyle(LinkButton()).help(L("看用量"))
            Spacer()
            Button(L("历史"), action: openHistory).buttonStyle(LinkButton())
            Button(L("设置"), action: openSettings).buttonStyle(LinkButton())
            Button(L("退出")) { NSApp.terminate(nil) }.buttonStyle(LinkButton())
        }
    }

    func elapsed(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    func ago(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 3600 { return L("\(max(1, Int(s / 60))) 分钟") }
        if s < 86400 { return L("\(Int(s / 3600)) 小时") }
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: d)
    }
}

/// 菜单栏弹出框固定 360 宽、高度随内容；窗口里铺满。
private struct BoxSize: ViewModifier {
    var maximumHeight: CGFloat?
    var resizable: Bool

    func body(content: Content) -> some View {
        if resizable {
            content.frame(minWidth: 340, idealWidth: 360, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            content.frame(width: 360).frame(maxHeight: maximumHeight).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 米洛自己的音量。小喇叭点一下静音，再点一下回到原来那么响。
struct VolumeRow: View {
    @ObservedObject private var volume = OwnVolume.shared

    var body: some View {
        HStack(spacing: 8) {
            Button { volume.toggle() } label: {
                Image(systemName: volume.icon).font(.system(size: 13)).foregroundStyle(volume.level == 0 ? Theme.Palette.cutaway : Theme.Palette.canopy)
                    .frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(volume.level == 0 ? L("取消静音") : L("静音"))
            .accessibilityLabel(volume.level == 0 ? L("取消静音") : L("静音"))
            Slider(value: $volume.level, in: 0...1).controlSize(.small).tint(Theme.Palette.canopy).accessibilityLabel(L("音量"))
            Text(verbatim: "\(Int((volume.level * 100).rounded()))%").font(T.callout).monospacedDigit().foregroundStyle(Theme.Palette.ink2)
                .frame(width: 40, alignment: .trailing)
        }
    }
}
