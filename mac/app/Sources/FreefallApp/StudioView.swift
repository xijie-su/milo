import AppKit
import FreefallClient
import FreefallCore
import SwiftUI
import UniformTypeIdentifiers

/// “创作”页：图片、视频、音乐。写一句就做，做好的在下面；也可以直接跟它说。
struct StudioView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case image, video, music
        var id: String { rawValue }
        var title: String {
            switch self {
            case .image: return L("图片")
            case .video: return L("视频")
            case .music: return L("音乐")
            }
        }
        var icon: String {
            switch self {
            case .image: return "photo.fill"
            case .video: return "film.fill"
            case .music: return "music.note"
            }
        }
    }

    @ObservedObject var state: AppState
    @ObservedObject var studio = Shots.studio ?? Studio.shared
    @ObservedObject private var songs = SongPlayer.shared
    @ViewState var tab: Tab = Shots.studioTab ?? .image
    @ViewState var words = ""
    @ViewState var shape = "square"
    @ViewState var large = false
    @ViewState var seconds = 5.0
    /// 参考图：电脑上的文件，或者做过的一张。
    @ViewState var file: URL?
    @ViewState var from: Studio.Work?
    @ViewState var song = ""
    @ViewState var place = Helpers.Studio.usual
    @ViewState var on = false
    @ViewState var sings = false
    @ViewState var dropping = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                tabs
                if tab == .music { music } else {
                    makers
                    composer
                    gallery
                }
                if tab != .music { options }
            }
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 24)
        }
        .task {
            let h = state.helpers.load()
            (on, sings, place) = (h.studio != nil, h.singing != nil, h.studio?.url ?? Helpers.Studio.usual)
            if Shots.studio == nil { await studio.refresh(place, needed: maker == .server) }
        }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(Tab.allCases) { t in
                Button { withAnimation(Theme.Motion.snappy) { pick(t) } } label: {
                    Label(t.title, systemImage: t.icon).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tab == t ? P.onCanopy : P.ink)
                        .padding(.horizontal, 16).frame(height: 32)
                        .background(Capsule().fill(tab == t ? P.canopy : P.ink.opacity(0.07)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
            Spacer()
        }
    }

    private func pick(_ t: Tab) {
        guard t != tab else { return }
        tab = t
        shape = t == .video ? "wide" : "square"
    }

    private func card<C: View>(@ViewBuilder _ inside: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { inside() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.dynamic(0xFFFFFF, 0x161B1B)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(P.hairline, lineWidth: 0.8))
    }

    // MARK: - 谁来做

    private var maker: StudioMaker { state.studioMaker(tab.rawValue) }

    private var makers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("谁来做")).font(T.headline)
            HStack(alignment: .top, spacing: 10) {
                ForEach(StudioMaker.allCases.filter { $0.makes(tab.rawValue) }) { m in makerCard(m) }
            }
            Text(about(maker)).font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            if tab == .video {
                HStack(spacing: 4) {
                    Text(L("谷歌会员做视频只能在它自己的网页里点。")).font(T.callout).foregroundStyle(P.ink2)
                    Button(L("复制这句话，打开网页")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(words, forType: .string)
                        NSWorkspace.shared.open(URL(string: "https://flow.google.com/")!)
                    }
                    .buttonStyle(LinkButton(color: P.canopy))
                }
            }
        }
    }

    private func makerCard(_ m: StudioMaker) -> some View {
        let chosen = m == maker, film = tab == .video, t = Int(m.usual(tab.rawValue))
        return Button {
            state.setStudioMaker(m, for: tab.rawValue)
            if m == .server { Task { await studio.refresh(place) } } else { studio.error = nil }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(m.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if chosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(P.canopy) }
                }
                Text(film ? t < 100 ? L("5 秒的约做 \(t) 秒") : L("5 秒的约做 \((t + 59) / 60) 分钟") : L("约 \(t) 秒一张")).font(T.callout).foregroundStyle(P.ink)
                Text(price(m, film: film)).font(T.caption).foregroundStyle(P.ink2).lineLimit(2)
                HStack(spacing: 4) {
                    Circle().fill(studio.ready(m, for: tab.rawValue) ? P.landed : P.ink3).frame(width: 6, height: 6)
                    Text(status(m)).font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(chosen ? P.canopy.opacity(0.10) : Color.dynamic(0xFFFFFF, 0x161B1B)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(chosen ? P.canopy : P.hairline, lineWidth: chosen ? 1.5 : 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func price(_ m: StudioMaker, film: Bool) -> String {
        switch m {
        case .workbuddy: return film ? L("5 秒约扣 73 积分") : L("一张约扣 2 积分")
        case .chatgpt, .google: return L("算在会员用量里")
        case .server: return L("不花钱，不上公网")
        }
    }

    private func status(_ m: StudioMaker) -> String {
        if m == .server { return studio.can.contains(tab.rawValue) ? L("已连接") : L("没连上") }
        switch studio.accounts[m] {
        case .signedIn?: return m == .workbuddy ? L("装好了") : L("登录好了")
        case .missing?: return L("没装")
        case .signedOut?, .apiKeyOnly?: return L("没登录")
        case nil, .checking?: return L("正在看…")
        default: return L("没查出来")
        }
    }

    private func about(_ m: StudioMaker) -> String {
        switch m {
        case .workbuddy:
            return tab == .video ? L("用腾讯 WorkBuddy 里的 MiniMax H3 快速版，自带声音，会说话。说的话和图会发给腾讯。")
                : L("用腾讯 WorkBuddy 的会员，最快，中文字写得对，2048 高清。说的话和图会发给腾讯。")
        case .chatgpt: return L("用 ChatGPT 会员，画得最细。要先装 Codex 并登录。说的话和图会发给 OpenAI。")
        case .google: return L("用 Google 会员。要先装 Antigravity 命令行（agy）并登录，人多时会排不上。说的话和图会发给谷歌。")
        case .server: return L("用你自己的机器，说的话和图只送到那台机器。地址在下面填。")
        }
    }

    // MARK: - 图片、视频

    private var hasSource: Bool { file != nil || from != nil }

    private var composer: some View {
        card {
            TextField("", text: $words, prompt: Text(hint), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(3...7)
                .accessibilityLabel(L("想要什么"))
            HStack(spacing: 10) {
                source
                Picker(L("形状"), selection: $shape) {
                    Text(L("方形")).tag("square")
                    Text(L("横屏")).tag("wide")
                    Text(L("竖屏")).tag("tall")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if tab == .image {
                    if maker == .server { Toggle(L("高清"), isOn: $large).toggleStyle(.checkbox).help(L("四倍大小，要多等一会儿")) }
                } else {
                    Picker(L("多长"), selection: $seconds) {
                        ForEach([5.0, 8, 10, 15], id: \.self) { n in Text(L("\(Int(n)) 秒")).tag(n) }
                    }
                    .labelsHidden().fixedSize()
                }
                Spacer(minLength: 0)
                Button(hasSource && tab == .image ? L("改图") : L("开始做")) { make() }
                    .buttonStyle(PrimaryButton())
                    .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !studio.ready(maker, for: tab.rawValue))
            }
            if let e = studio.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(P.canopy, lineWidth: dropping ? 2 : 0))
        .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
            _ = items.first?.loadObject(ofClass: URL.self) { u, _ in
                guard let u, UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true else { return }
                DispatchQueue.main.async { (file, from) = (u, nil) }
            }
            return true
        }
    }

    private var hint: String {
        if tab == .image { return hasSource ? L("要改哪里？比如：把伞改成红色") : L("想要一张什么图？要写的字放在引号里") }
        return hasSource ? L("让这张图怎么动？比如：她转过头笑了") : L("想要一段什么视频？里面有什么声音也可以说")
    }

    @ViewBuilder private var source: some View {
        if hasSource {
            HStack(spacing: 6) {
                if let i = file.flatMap(NSImage.init(contentsOf:)) ?? from.flatMap({ studio.thumbs[$0.id] }) {
                    Image(nsImage: i).resizable().scaledToFill().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                }
                Button { (file, from) = (nil, nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(P.ink3).accessibilityLabel(L("不用这张图"))
            }
        } else {
            Button(tab == .image ? L("改一张图…") : L("从图开始…")) { choose() }.buttonStyle(SecondaryButton())
        }
    }

    private func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = false
        if p.runModal() == .OK { (file, from) = (p.url, nil) }
    }

    private func make() {
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        state.create(WorkEvent(what: tab.rawValue, title: Studio.name(t), prompt: t, shape: shape, large: large && tab == .image, seconds: seconds, picture: file?.path), from: from?.id)
        words = ""
    }

    private var gallery: some View {
        let shown = studio.works.filter { $0.isFilm == (tab == .video) && $0.stage != "failed" }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(shown) { w in tile(w) }
        }
    }

    private func tile(_ w: Studio.Work) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(P.ink.opacity(0.06))
                if let i = studio.thumbs[w.id] {
                    Color.clear.overlay(Image(nsImage: i).resizable().scaledToFill())
                    if w.isFilm { Image(systemName: "play.circle.fill").font(.system(size: 30)).foregroundStyle(.white.opacity(0.92)).shadow(radius: 4) }
                } else if !w.isOver {
                    VStack(spacing: 8) {
                        ProgressView(value: min(1, w.progress)).frame(width: 90)
                        Text(w.stage == "waiting" ? L("排队中") : L("\(Int(w.seconds_so_far)) 秒")).font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                        Button(L("不要了")) { Task { await studio.remove(w) } }.buttonStyle(LinkButton())
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(w.title).font(T.caption).foregroundStyle(P.ink2).lineLimit(1).truncationMode(.middle)
        }
        .contentShape(Rectangle())
        .onTapGesture { if w.stage == "done" { Task { await studio.show(w) } } }
        .contextMenu {
            if w.stage == "done" {
                Button(L("打开")) { Task { await studio.show(w) } }
                Button(L("在访达里显示")) { Task { if let f = await studio.saved(w) { NSWorkspace.shared.activateFileViewerSelecting([f]) } } }
                if !w.isFilm {
                    Button(L("改这张")) { tab = .image; (file, from) = (nil, w) }
                    Button(L("让它动起来")) { pick(.video); (file, from) = (nil, w) }
                }
                Button(L("再用这句话")) { words = w.prompt }
                Divider()
                Button(L("删掉"), role: .destructive) { Task { await studio.remove(w) } }
            }
        }
        .help(w.prompt)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var options: some View {
        card {
            Toggle(isOn: Binding(get: { on }, set: { v in on = v; save() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("跟它说一句也能做"))
                    Text(L("打开后说“画一张……”“把刚才那张改成……”“做一段视频”就行。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if maker == .server {
                HStack {
                    Text(L("创作服务")).font(T.callout)
                    TextField("", text: $place, prompt: Text(verbatim: Helpers.Studio.usual)).font(T.mono).labelsHidden()
                        .accessibilityLabel(L("创作服务"))
                        .onSubmit {
                            guard let u = ModelLibrary.address(place) else { return }
                            place = VoiceLibraryModel.apiBase(of: u)
                            if on { save() }
                            Task { await studio.refresh(place) }
                        }
                    Button { Task { await studio.refresh(place) } } label: { Image(systemName: "arrow.clockwise") }
                        .help(L("重新看一遍")).accessibilityLabel(L("刷新"))
                }
            }
            Text(L("做好的存在“图片/米洛”。")).font(T.callout).foregroundStyle(P.ink2)
        }
    }

    private func save() {
        var h = state.helpers.load()
        h.studio = on ? .init(url: place) : nil
        do { try state.helpers.save(h) } catch { studio.error = L("没存上，请再试一次。") }
    }

    // MARK: - 音乐

    private var music: some View {
        Group {
            card {
                TextField("", text: $song, prompt: Text(L("写一首关于什么的歌？或者写一首现成的歌名")), axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(2...4)
                    .accessibilityLabel(L("什么歌"))
                HStack(spacing: 10) {
                    Button(L("写一首新歌")) { say(L("写一首歌唱给我听：\(song)")) }.buttonStyle(PrimaryButton()).disabled(song.isEmpty || !sings)
                    Button(L("翻唱这首")) { say(L("翻唱《\(song)》")) }.buttonStyle(SecondaryButton()).disabled(song.isEmpty || !sings)
                    Spacer(minLength: 0)
                    Button(L("翻唱正在放的")) { state.sing(SongEvent(title: "", lyrics: "", style: "", seconds: 90, language: "", cover: "playing")) }.buttonStyle(SecondaryButton()).disabled(!sings)
                    Button(L("翻唱一个文件…")) { pickSong() }.buttonStyle(SecondaryButton()).disabled(!sings)
                }
                if !sings {
                    HStack {
                        Text(L("唱歌还没有打开。")).font(T.callout).foregroundStyle(P.ink2)
                        Button(L("去打开")) { state.wantedModelTab = .singing; state.wantedPane = .models }.buttonStyle(LinkButton(color: P.canopy))
                    }
                }
            }
            card { SongNow(songs: songs) }
            Text(L("翻唱别人的歌只适合自己听，公开发布要先拿到授权。")).font(T.callout).foregroundStyle(P.ink2).padding(.horizontal, 4)
        }
    }

    private func say(_ t: String) {
        state.ask(t)
        song = ""
    }

    private func pickSong() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = false
        p.prompt = L("翻唱")
        guard p.runModal() == .OK, let u = p.url else { return }
        state.sing(SongEvent(title: u.deletingPathExtension().lastPathComponent, lyrics: "", style: "", seconds: 0, language: "", cover: u.path))
    }
}

/// 正在做、正在唱的那首歌。
struct SongNow: View {
    @ObservedObject var songs: SongPlayer
    var body: some View {
        HStack(spacing: 10) {
            switch songs.state {
            case .making(let title, let stage, let since):
                ProgressView().controlSize(.small)
                Text(title).font(T.headline).lineLimit(1)
                Text(SongPlayer.words(stage)).font(T.callout).foregroundStyle(P.ink2)
                TimelineView(.periodic(from: since, by: 1)) { t in
                    Text(L("\(max(0, Int(t.date.timeIntervalSince(since)))) 秒")).font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                }
                Spacer(minLength: 0)
                Button(L("不要了")) { songs.cancel() }.buttonStyle(SecondaryButton())
            case .playing(let title):
                Image(systemName: "music.note").foregroundStyle(P.canopy)
                Text(L("正在唱《\(title)》")).font(T.headline).lineLimit(1)
                Spacer(minLength: 0)
                Button(L("停")) { songs.hush() }.buttonStyle(SecondaryButton())
            case .failed(let why):
                Text(why).font(T.callout).foregroundStyle(.red).textSelection(.enabled)
            case .idle:
                if let last = songs.last {
                    Text(L("刚唱过《\(last.title)》")).font(T.callout).foregroundStyle(P.ink2).lineLimit(1)
                    Spacer(minLength: 0)
                    Button(L("再听一遍")) { songs.again() }.buttonStyle(SecondaryButton())
                } else {
                    Text(L("唱的时候，这里会写着做到哪一步。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
        }
    }
}
