import FreefallClient
import FreefallCore
import SwiftUI

/// Step 3, Voice: the talk shortcut, then speech to text. The on-device
/// models are the installer from Settings > Voice (`SpeechModels`): size,
/// installed state, the recommended default, download progress and Cancel.
/// Nothing downloads until the user picks a model, and nothing is bundled in
/// the DMG; every file is checked against its SHA-256 by the brain before it
/// counts. Continuing with no model is fine: speech then goes to the cloud,
/// or the user types instead.
extension OnboardingView {
    @ViewBuilder var voiceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(L("按住")).font(.system(.title3, weight: .semibold)).foregroundStyle(OB.ink)
                if state.companion.talk == .defaultTalk {
                    OBKeycap(text: "⌃ control")
                    Text("+").font(.title3).foregroundStyle(OB.ink2)
                    OBKeycap(text: "space")
                } else {
                    OBKeycap(text: state.companion.talk.display)
                }
                Text(L("在任何应用中说话。")).font(.system(.title3, weight: .semibold)).foregroundStyle(OB.ink)
            }
            .accessibilityElement(children: .ignore)
            .obLabel(L("在任何应用中按住 \(state.companion.talk.words) 即可说话。可在「设置 > 快捷键」中更改。"))

            speechModelList

            OBSwitch(title: L("同时朗读回复"), detail: L("默认关闭。回答始终显示在屏幕上；打开后会同时朗读。"),
                     isOn: $state.voiceOn, hint: L("打开或关闭朗读回复。无论怎样，回答都会以文字显示在屏幕上。"))
            if state.voiceOn {
                HStack(spacing: 12) {
                    OBSegments(label: L("回复语音"), options: [(SpeechSettings.Engine.local, L("自己的服务")), (.system, L("苹果自带")), (.openai, "OpenAI")],
                               selection: Binding(get: { state.voiceEngine }, set: { e in
                                   state.voiceEngine = e
                                   state.voiceName = ""
                               }))
                    Button { state.playTestReply() } label: {
                        Label(L("播放测试回复"), systemImage: "speaker.wave.2.fill").labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(L("播放测试回复"), hint: L("用所选声音朗读一句示例。无需麦克风。"))
                }
                Text(voiceNote).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if !isStatic { speech.refresh() } }
    }

    var voiceNote: String {
        if state.voiceEngine == .local { return L("由你自己的语音服务生成（127.0.0.1:8179），文字不上公网。") }
        if state.voiceEngine == .member { return L("每条回复的文字都会发送给 OpenAI。") }
        if state.voiceEngine == .system { return L("在本机朗读。什么都不会离开这里。") }
        return state.keyIsSaved("OPENAI_API_KEY")
            ? L("每条回复的文字都会发送给 OpenAI。") : L("需要 OpenAI 密钥。在那之前会在本机朗读。")
    }

    // MARK: 语音转文字

    @ViewBuilder var speechModelList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("语音转文字")).font(.system(.headline)).foregroundStyle(OB.ink)
                .obLabel(L("语音转文字")).accessibilityAddTraits(.isHeader)
            if !speech.available {
                Text(L("本机语音识别需要大脑使用 Python 3.12 或 3.13。你仍可使用云端，或稍后在「设置 > 语音」中设置。"))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            } else if speech.needsRuntime {
                Text(L("这个大脑不包含本机语音识别。安装包版自带该功能。你仍可使用云端。"))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(Array(LocalSpeechModel.all.enumerated()), id: \.element.id) { i, m in
                    if i > 0 { Rectangle().fill(OB.line).frame(height: 1).padding(.leading, 14) }
                    speechRow(m)
                }
                Rectangle().fill(OB.line).frame(height: 1).padding(.leading, 14)
                cloudRow
            }
            .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(OB.line, lineWidth: 1))
            Text(speechNote).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    var speechNote: String {
        state.speechModel.isEmpty
            ? L("选择模型后才会下载。也可以先跳过，稍后在「设置 > 语音」中选择。")
            : L("语音留在本机，连续语音关闭，转写的文字仍会发送给所选模型。")
    }

    func speechRow(_ m: LocalSpeechModel) -> some View {
        let s = speech.state(m.id)
        let inUse = state.speechModel == m.id && s == .ready
        return HStack(spacing: 12) {
            Image(systemName: inUse ? "checkmark.circle.fill" : "waveform")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(inUse ? OB.accentText : OB.ink2)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(m.name).font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
                    Text(m.isDefault ? L("推荐 · \(m.size)") : m.size).font(.callout).foregroundStyle(OB.ink2)
                }
                if case .downloading(let p) = s {
                    HStack(spacing: 8) {
                        OBProgressBar(value: p).frame(width: 180)
                        Text(L("正在下载 \(Int(p * 100))%")).font(.callout.monospacedDigit()).foregroundStyle(OB.ink2)
                    }
                } else if case .failed(let why) = s {
                    Text(why).font(.callout).foregroundStyle(OB.ink).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(m.note).font(.callout).foregroundStyle(OB.ink2).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            speechAction(m, s, inUse: inUse)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder func speechAction(_ m: LocalSpeechModel, _ s: SpeechModelState, inUse: Bool) -> some View {
        switch s {
        case .checking, .unavailable:
            if speech.available && !speech.needsRuntime && !isStatic { ProgressView().controlSize(.small) }
        case .missing, .failed:
            Button(s == .missing ? L("下载") : L("重试")) { download(m) }
                .buttonStyle(OBSecondaryButton())
                .disabled(speech.working != nil || speech.needsRuntime || !speech.available)
                .obControl(L("下载 \(m.name)"), hint: L("从 Hugging Face 下载一次 \(m.size)，逐个校验文件，之后你的语音就留在本机"))
        case .downloading:
            Button(L("取消")) { speech.cancel() }
                .buttonStyle(OBSecondaryButton())
                .obControl(L("取消下载"), hint: L("停止 \(m.name) 的下载。下载到一半的文件不会保留。"))
        case .ready:
            if inUse {
                OBStatusTag(on: true, onText: L("使用中")).obLabel(L("\(m.name)：使用中"))
            } else {
                Button(L("使用")) { state.speechModel = m.id }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(L("使用 \(m.name)"), hint: L("已在本机。在本机把语音转成文字。"))
            }
        }
    }

    func download(_ m: LocalSpeechModel) {
        speech.install(m.id) { [state] in state.speechModel = m.id }
    }

    var cloudRow: some View {
        let on = state.speechModel.isEmpty
        return HStack(spacing: 12) {
            Image(systemName: on ? "checkmark.circle.fill" : "cloud")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? OB.accentText : OB.ink2)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("云端")).font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
                Text(L("无需下载。你的声音会随请求发送给你已同意的公司。"))
                    .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if on {
                OBStatusTag(on: true, onText: L("使用中")).obLabel(L("云端语音识别：使用中"))
            } else {
                Button(L("使用")) { state.speechModel = "" }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(L("使用云端语音识别"), hint: L("把你的声音随请求一起发送，而不是留在本机"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

/// A thin progress bar drawn in SwiftUI (so it also renders to PNG).
struct OBProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(OB.line)
                Capsule().fill(OB.action).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("下载进度"))
        .accessibilityValue("\(Int(value * 100))%")
    }
}
