import SwiftUI

/// 面对面说话：只有一张大脸、你说的话和它说的话。
struct VoiceView: View {
    @Environment(Milo.self) private var milo

    private var caption: String {
        if milo.ears.listening { return milo.ears.partial }
        if let m = milo.chat.messages.last, m.role == .assistant { return milo.busy ? milo.writing : m.trouble ?? m.text }
        return ""
    }

    var body: some View {
        GeometryReader { g in
            let face = min(g.size.width * 0.78, g.size.height * 0.46, 420)
            ZStack {
                StageLight(milo.settings.secretary)
                VStack(spacing: 0) {
                    HStack {
                        Text(milo.settings.name).font(.system(size: 20, weight: .bold)).foregroundStyle(P.ink)
                        Spacer()
                        Menu {
                            Picker(L("秘书"), selection: Bindable(milo.settings).secretary) { ForEach(Secretary.allCases) { Text(milo.settings.name(of: $0)).tag($0) } }
                        } label: { Image(systemName: "person.2.fill").font(.system(size: 17)).foregroundStyle(P.ink).frame(width: 46, height: 46).glass(Circle()) }
                            .accessibilityLabel(L("换一位秘书"))
                    }
                    .padding(.horizontal, 20).padding(.top, 6)
                    Spacer(minLength: 10)
                    ZStack {
                        if milo.ears.listening { Ripples(level: milo.ears.level, side: face) }
                        LiveHead(milo.settings.secretary, side: face * 1.24, face: face, ring: .white.opacity(0.9), cue: HeadCue(mood: milo.mood, speaking: milo.mouth.speaking))
                            .shadow(color: .black.opacity(0.16), radius: 30, y: 16)
                    }
                    .frame(width: face, height: face)
                    Text(milo.status).font(.system(size: 15, weight: .medium)).foregroundStyle(P.ink2).padding(.top, 26)
                    ScrollView {
                        Text(caption.isEmpty ? (milo.ears.listening ? L("说吧，我听着") : " ") : Mouth.plain(caption))
                            .font(.system(size: 22, weight: .semibold)).lineSpacing(5).foregroundStyle(caption.isEmpty ? P.ink3 : P.ink)
                            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 26)
                    }
                    .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment).frame(maxHeight: 170).padding(.top, 10)
                    if let q = milo.question { QuestionCard(q: q).padding(.horizontal, 14) }
                    if let t = milo.ears.trouble { Text(t).font(.system(size: 14)).foregroundStyle(P.cutaway).padding(.horizontal, 24) }
                    Spacer(minLength: 10)
                    HStack(spacing: 44) {
                        key("keyboard", L("改成打字")) { milo.stopTalking() }
                        Button { milo.ears.listening ? milo.ears.stop() : milo.interrupt() } label: {
                            Image(systemName: milo.ears.listening ? "waveform" : milo.busy || milo.mouth.speaking ? "hand.raised.fill" : "mic.fill")
                                .symbolEffect(.variableColor.iterative, isActive: milo.ears.listening)
                                .font(.system(size: 30, weight: .semibold)).foregroundStyle(P.onCanopy).frame(width: 84, height: 84)
                                .background(Circle().fill(LinearGradient(colors: [P.canopyHi, P.canopy], startPoint: .top, endPoint: .bottom)))
                                .shadow(color: P.canopy.opacity(0.35), radius: 18, y: 8)
                        }
                        .accessibilityLabel(milo.ears.listening ? L("说完了") : L("打断它"))
                        key("xmark", L("结束")) { milo.stopTalking() }
                    }
                    .buttonStyle(.plain).padding(.bottom, 26)
                }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func key(_ icon: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(P.ink).frame(width: 58, height: 58).glass(Circle()) }.accessibilityLabel(label)
    }
}
