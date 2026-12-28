import PhotosUI
import SwiftUI

struct RootView: View {
    enum Page: String, Identifiable { case history, usage, settings; var id: String { rawValue } }

    @Environment(Milo.self) private var milo
    @State private var draft = ""
    @State private var pictures: [Data] = []
    @State private var page: Page?
    @FocusState private var typing: Bool

    private var home: Bool { milo.chat.messages.isEmpty }

    var body: some View {
        @Bindable var milo = milo
        ZStack {
            StageLight(milo.settings.secretary, strength: home ? 1 : 0.4)
            VStack(spacing: 0) {
                bar
                if home { HomeView(draft: $draft, typing: typing) { typing = true } } else { TalkList() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if let q = milo.question { QuestionCard(q: q).transition(.move(edge: .bottom).combined(with: .opacity)) }
                Composer(draft: $draft, pictures: $pictures, typing: $typing)
            }
            .padding(.horizontal, 14).padding(.bottom, 8).padding(.top, 6)
            .animation(.snappy, value: milo.question)
        }
        .sheet(item: $page) { p in
            Group {
                switch p {
                case .history: HistoryView()
                case .usage: UsageView()
                case .settings: SettingsView()
                }
            }
            .presentationCornerRadius(34)
        }
        .fullScreenCover(isPresented: Binding(get: { milo.talking }, set: { if !$0 { milo.stopTalking() } })) { VoiceView() }
        .task { await milo.look() }
        .onAppear { page = Rehearsal.page.flatMap(Page.init) }
        .sensoryFeedback(.selection, trigger: milo.settings.secretary)
        .sensoryFeedback(.warning, trigger: milo.question) { $1 != nil }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            RoundButton("clock.arrow.circlepath", L("聊天记录")) { page = .history }
            if home { Spacer() } else {
                Button { milo.startTalking() } label: {
                    HStack(spacing: 9) {
                        LiveHead(milo.settings.secretary, side: 50, face: 40, ring: P.gold, cue: HeadCue(mood: milo.mood, speaking: milo.mouth.speaking)).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(milo.settings.name).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(P.ink)
                            Text(milo.status).font(.system(size: 12)).foregroundStyle(P.ink2).lineLimit(1).contentTransition(.opacity)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("\(milo.settings.name)，\(milo.status)。点一下开始说话"))
                RoundButton("square.and.pencil", L("新对话")) { withAnimation(.snappy) { milo.fresh() } }
            }
            RoundButton("chart.bar.fill", L("用量")) { page = .usage }
            RoundButton("slider.horizontal.3", L("设置")) { page = .settings }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }
}

/// 空着的时候：秘书站在正中间，下面是手边的几台设备。
struct HomeView: View {
    @Environment(Milo.self) private var milo
    @Binding var draft: String
    let typing: Bool
    let focus: () -> Void

    var body: some View {
        GeometryReader { g in
            let face = typing ? min(120, g.size.height * 0.3) : min(g.size.width * 0.64, g.size.height * 0.42, 340)
            VStack(spacing: 0) {
                Spacer(minLength: 8)
                ZStack {
                    if milo.ears.listening { Ripples(level: milo.ears.level, side: face) }
                    LiveHead(milo.settings.secretary, side: face * 1.24, face: face, ring: .white.opacity(0.9), cue: HeadCue(mood: milo.mood, speaking: milo.mouth.speaking))
                        .shadow(color: .black.opacity(0.14), radius: 26, y: 14)
                }
                .frame(width: face, height: face)
                .onTapGesture { milo.startTalking() }
                .accessibilityElement().accessibilityLabel(L("\(milo.settings.name)。点一下开始说话")).accessibilityAddTraits(.isButton)
                Text("\(milo.settings.name)  ·  \(milo.status)").font(.system(size: 14, weight: .medium)).foregroundStyle(P.ink2).padding(.top, 20)
                Text(milo.hello).font(.system(size: 28, weight: .bold)).foregroundStyle(P.ink).multilineTextAlignment(.center).padding(.top, 6).padding(.horizontal, 24)
                Spacer(minLength: 16)
                if !typing { devices.transition(.opacity) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.snappy, value: typing)
        }
    }

    @ViewBuilder private var devices: some View {
        if milo.settings.server == nil {
            Text(L("先到右上角的设置里连上你的 AI 服务器")).font(.system(size: 15)).foregroundStyle(P.ink2).padding(.bottom, 20)
        } else if !milo.devices.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("派给别的设备")).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.ink2).padding(.leading, 4)
                HStack(spacing: 10) {
                    ForEach(milo.devices) { d in
                        Button {
                            draft = L("让\(d.name)")
                            focus()
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    Image(systemName: d.icon).font(.system(size: 20)).frame(height: 24).foregroundStyle(d.ready ? P.canopy : P.ink3)
                                    Spacer()
                                    Circle().fill(d.ready ? P.landed : P.ink3.opacity(0.6)).frame(width: 7, height: 7)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(d.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(P.ink)
                                    Text(d.ready ? L("在线") : L("没连上")).font(.system(size: 12)).foregroundStyle(P.ink2)
                                }
                            }
                            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                            .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("派给\(d.name)，\(d.ready ? L("在线") : L("没连上"))"))
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 10)
        }
    }
}

/// 打字、拍照、说话。没写字的时候右边是说话，写了就是发送，忙着就是停。
struct Composer: View {
    @Environment(Milo.self) private var milo
    @Binding var draft: String
    @Binding var pictures: [Data]
    var typing: FocusState<Bool>.Binding
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !pictures.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(pictures.enumerated()), id: \.offset) { i, d in
                            if let u = UIImage(data: d) {
                                Image(uiImage: u).resizable().scaledToFill().frame(width: 66, height: 66).clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(alignment: .topTrailing) {
                                        Button { pictures.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55)).font(.system(size: 18)).padding(3) }
                                            .accessibilityLabel(L("去掉这张照片"))
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.top, 12)
                }
            }
            if let t = milo.ears.trouble { Text(t).font(.system(size: 13)).foregroundStyle(P.cutaway).padding(.horizontal, 16).padding(.top, 10) }
            HStack(alignment: .bottom, spacing: 4) {
                PhotosPicker(selection: $picked, maxSelectionCount: 4, matching: .images) { icon("plus") }
                    .accessibilityLabel(L("加照片"))
                TextField(milo.ears.listening ? (milo.ears.partial.isEmpty ? L("在听…") : milo.ears.partial) : L("交代一件事"), text: $draft, axis: .vertical)
                    .lineLimit(1...6).font(.system(size: 17)).foregroundStyle(P.ink).focused(typing).padding(.vertical, 11)
                Button { milo.ears.listening ? milo.ears.stop() : listen() } label: { icon(milo.ears.listening ? "checkmark" : "mic", milo.ears.listening ? P.canopy : P.ink2) }
                    .accessibilityLabel(milo.ears.listening ? L("说完了") : L("说话转文字"))
                main
            }
            .padding(5)
        }
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .buttonStyle(.plain)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for i in items { if let d = try? await i.loadTransferable(type: Data.self), let j = Self.small(d) { pictures.append(j) } }
                picked = []
            }
        }
    }

    private func icon(_ n: String, _ c: Color = P.ink2) -> some View {
        Image(systemName: n).font(.system(size: 18, weight: .medium)).foregroundStyle(c).frame(width: 40, height: 44).contentShape(Rectangle())
    }

    private var ready: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pictures.isEmpty }

    private var main: some View {
        Button {
            if milo.busy { milo.halt() } else if ready {
                let (t, p) = (draft, pictures)
                (draft, pictures) = ("", [])
                typing.wrappedValue = false
                withAnimation(.snappy) { milo.send(t, pictures: p) }
            } else { milo.startTalking() }
        } label: {
            Image(systemName: milo.busy ? "stop.fill" : ready ? "arrow.up" : "waveform").font(.system(size: 17, weight: .bold)).foregroundStyle(milo.busy ? .white : P.onCanopy)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .background(Circle().fill(milo.busy ? AnyShapeStyle(P.cutaway) : AnyShapeStyle(LinearGradient(colors: [P.canopyHi, P.canopy], startPoint: .top, endPoint: .bottom))))
        }
        .accessibilityLabel(milo.busy ? L("停下") : ready ? L("发送") : L("开始说话"))
    }

    private func listen() {
        Task { if let t = await milo.dictate() { draft += draft.isEmpty ? t : "，" + t } }
    }

    /// 长边不超过 1600，转成 JPEG。
    static func small(_ d: Data) -> Data? {
        guard let u = UIImage(data: d) else { return nil }
        let k = min(1, 1_600 / max(u.size.width * u.scale, u.size.height * u.scale)), s = CGSize(width: u.size.width * u.scale * k, height: u.size.height * u.scale * k)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in u.draw(in: CGRect(origin: .zero, size: s)) }.jpegData(compressionQuality: 0.85)
    }
}

/// 那边的设备要你点头。
struct QuestionCard: View {
    @Environment(Milo.self) private var milo
    let q: Question
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill").foregroundStyle(P.hold).font(.system(size: 19))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("\(q.device)要做这一步")).font(.system(size: 16, weight: .semibold)).foregroundStyle(P.ink)
                    Text(q.what).font(.system(size: 15)).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button(L("不允许")) { milo.reply(false) }.buttonStyle(BigButton(quiet: true))
                Button(L("允许")) { milo.reply(true) }.buttonStyle(BigButton())
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(P.surface).shadow(color: .black.opacity(0.14), radius: 24, y: 8))
    }
}
