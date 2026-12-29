import FreefallClient
import FreefallCore
import SwiftUI
import UniformTypeIdentifiers

/// 设置 › 模型 里的四类模型：操作（看屏幕动手）、军师（难题拆步）、语音（开口念话）、唱歌。
enum ModelRoleTab: String, CaseIterable, Identifiable {
    case hands, expert, voice, singing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hands: return L("操作模型")
        case .expert: return L("军师模型")
        case .voice: return L("语音模型")
        case .singing: return L("唱歌模型")
        }
    }
    var subtitle: String {
        switch self {
        case .hands: return L("看屏幕、动手")
        case .expert: return L("难题、拆步骤")
        case .voice: return L("开口念话")
        case .singing: return L("作曲、翻唱")
        }
    }
    var icon: String {
        switch self {
        case .hands: return "cursorarrow.click.2"
        case .expert: return "lightbulb.fill"
        case .voice: return "waveform"
        case .singing: return "music.note"
        }
    }
    var tint: Color {
        switch self {
        case .hands: return P.canopy
        case .expert: return Color.dynamic(0xA6741E, 0xE6B55C)
        case .voice: return Color.dynamic(0x2F6B9E, 0x73B2E8)
        case .singing: return Color.dynamic(0x9A4B6B, 0xE394B4)
        }
    }
}

/// 语音模型的独立探测、预热加载与卸载控制器（支持 ZONOS3-Small / VoxCPM2 等 OpenAI 兼容语音服务）。
@MainActor final class VoiceLibraryModel: ObservableObject {
    typealias Reply = ModelLibraryModel.Reply
    var send: (_ method: String, _ url: String, _ body: Data?, _ timeout: Double) async throws -> Reply = VoiceLibraryModel.http

    @Published var status: ModelLibrary.VoiceStatus?
    @Published var error: String?
    @Published var working: (action: String, since: Date)?
    private var place = ""

    static func http(_ method: String, _ url: String, _ body: Data?, _ timeout: Double) async throws -> Reply {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.timeoutIntervalForRequest = timeout
        c.timeoutIntervalForResource = timeout
        let s = URLSession(configuration: c)
        defer { s.finishTasksAndInvalidate() }
        var r = URLRequest(url: u)
        r.httpMethod = method
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (d, resp) = try await s.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    static func root(of base: String) -> String {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        if b.hasSuffix("/audio/speech") { b = String(b.dropLast("/audio/speech".count)) }
        if b.hasSuffix("/v1") { b = String(b.dropLast(3)) }
        return b
    }

    static func apiBase(of base: String) -> String {
        root(of: base) + "/v1"
    }

    func probe(_ base: String) async -> ModelLibrary.VoiceStatus? {
        let r = Self.root(of: base), api = r + "/v1"
        let h = try? await send("GET", r + "/health", nil, 4)
        let m = try? await send("GET", api + "/models", nil, 4)
        let hData = (h?.status == 200) ? h?.body : nil
        let mData = (m?.status == 200) ? m?.body : nil
        return ModelLibrary.parseVoice(health: hData, modelsData: mData)
    }

    func refresh(_ base: String) async {
        if base != place { status = nil; error = nil }
        place = base
        let s = await probe(base)
        guard base == place else { return }
        status = s
        if s == nil {
            error = L("连不上 \(base)。看看语音服务开着没有。")
        } else if working == nil {
            error = nil
        }
    }

    /// 预热加载：发一句最短的静默请求把按需语音模型拉进内存（不外放）。
    func warm(model: String, at base: String) async -> Bool {
        guard working == nil else { return false }
        error = nil
        working = (model, Date())
        defer { working = nil }
        let api = Self.apiBase(of: base)
        let payload = try? JSONSerialization.data(withJSONObject: [
            "model": model, "input": "。", "voice": "calm", "response_format": "pcm",
        ])
        do {
            let resp = try await send("POST", api + "/audio/speech", payload, 120)
            guard resp.status == 200 else {
                error = L("加载失败：\(ModelLibrary.failure(status: resp.status, body: resp.body))")
                await refresh(base)
                return false
            }
            await refresh(base)
            return true
        } catch {
            self.error = L("加载失败：\(error.localizedDescription)")
            await refresh(base)
            return false
        }
    }

    /// 让服务把模型装进内存（唱歌服务的 POST /v1/load）。
    func load(at base: String) async {
        guard working == nil else { return }
        error = nil
        working = ("load", Date())
        defer { working = nil }
        do {
            let r = try await send("POST", Self.apiBase(of: base) + "/load", nil, 180)
            if r.status != 200 { error = L("加载失败：\(ModelLibrary.failure(status: r.status, body: r.body))") }
        } catch { self.error = L("加载失败：\(error.localizedDescription)") }
        await refresh(base)
    }

    /// 唱歌服务攒下的歌（GET /v1/cache）。旧的服务没有这一项，就不显示。
    struct Kept: Decodable, Equatable { var count: Int, bytes: Int64, days: Double }
    @Published var kept: Kept?

    /// 看一眼（GET）、改留几天（POST ?days=）、现在清掉翻唱（DELETE）。
    func cache(_ method: String = "GET", _ query: String = "", at base: String) async {
        guard let r = try? await send(method, Self.apiBase(of: base) + "/cache" + query, nil, 20) else { return kept = nil }
        if r.status == 200 { kept = try? JSONDecoder().decode(Kept.self, from: r.body) } else if method == "GET" { kept = nil } else {
            error = ModelLibrary.failure(status: r.status, body: r.body)
        }
    }

    /// 立刻卸载语音模型释放内存（如 ZONOS3-Small 的 POST /v1/unload）。
    func unload(at base: String) async {
        guard working == nil else { return }
        error = nil
        working = ("unload", Date())
        defer { working = nil }
        let r = Self.root(of: base)
        do {
            let resp = try await send("POST", r + "/v1/unload", nil, 20)
            guard (200...204).contains(resp.status) else {
                error = L("没卸下来：\(ModelLibrary.failure(status: resp.status, body: resp.body))")
                await refresh(base)
                return
            }
        } catch {
            self.error = L("没卸下来：\(error.localizedDescription)")
        }
        await refresh(base)
    }
}

/// 重新设计的「设置 › 模型」页面：操作、军师、语音、唱歌四类模型各自独立选择与加载。
struct ThreeModelsView: View {
    @ObservedObject var state: AppState
    @ViewState var tab: ModelRoleTab = .hands
    @StateObject private var handsLib = ModelLibraryModel()
    @StateObject private var expertLib = ModelLibraryModel()
    @StateObject private var voiceLib = VoiceLibraryModel()
    @StateObject private var singLib = VoiceLibraryModel()
    @ObservedObject private var songs = SongPlayer.shared

    // 操作模型本地状态
    @ViewState var handsSource: HandsSource = .local
    @ViewState var handsPlace = ""
    @ViewState var handsAdding = false
    @ViewState var handsNewName = ""
    @ViewState var handsNewURL = ""
    @ViewState var handsFound: [ModelLibrary.Place] = []
    @ViewState var handsKey = KeychainDraft()
    @ViewState var showBrainAdvanced = false

    // 军师模型独立状态
    @ViewState var helpers = Helpers()
    @ViewState var expertOn = false
    @ViewState var expertSource: ExpertSource = .local
    @ViewState var expertPlace = ""
    @ViewState var expertVendor = "deepseek"
    @ViewState var expertModel = ""
    @ViewState var expertAdding = false
    @ViewState var expertNewName = ""
    @ViewState var expertNewURL = ""
    @ViewState var expertFound: [ModelLibrary.Place] = []
    @ViewState var expertKey = KeychainDraft()
    @ViewState var helpersSaveFailed = false

    // 语音模型独立状态
    @ViewState var voicePlace = ""
    @ViewState var voiceAdding = false
    @ViewState var voiceNewName = ""
    @ViewState var voiceNewURL = ""
    @ViewState var voiceFound: [ModelLibrary.Place] = []

    // 唱歌
    @ViewState var singPlace = Helpers.Singing.usual

    // MCP 外接工具 & 全部密钥
    @ViewState var addingTool = false
    @ViewState var newToolName = ""
    @ViewState var newToolLine = ""
    @ViewState var showAllKeys = false
    @ViewState var keyAccount = "OPENAI_API_KEY"
    @ViewState var keyDraft = KeychainDraft()

    enum HandsSource: String, CaseIterable { case local, plan, api }
    enum ExpertSource: String, CaseIterable { case local, cloud }

    static let planProviders = [ChatGPTPlan.providerName, "Google 会员", "WorkBuddy", "WorkBuddy 国际版"]
    static var apiProviders: [BrainLaunch.Provider] {
        BrainLaunch.providers.filter { $0.name != "本地" && !$0.scripted && !planProviders.contains($0.name) }
    }
    static var cloudExpertChoices: [BrainLaunch.Provider] {
        HelpersSections.choices.filter { $0.vendor != "ollama" }
    }

    var body: some View {
        Form {
            overviewCards
            switch tab {
            case .hands: handsSections
            case .expert: expertSections
            case .voice: voiceSections
            case .singing: singingSections
            }
            toolsSection
            allKeysSection
        }
        .onAppear {
            syncInitialState()
            if let wanted = state.wantedModelTab {
                tab = wanted
                DispatchQueue.main.async { state.wantedModelTab = nil }
            }
        }
        .onReceive(state.$wantedModelTab) { wanted in
            guard let wanted else { return }
            tab = wanted
            DispatchQueue.main.async { state.wantedModelTab = nil }
        }
        .task { await discoverAll() }
        .onChange(of: handsPlace) { _, p in if !p.isEmpty { Task { await handsLib.refresh(p) } } }
        .onChange(of: expertPlace) { _, p in if !p.isEmpty { Task { await expertLib.refresh(p) } } }
        .onChange(of: voicePlace) { _, p in if !p.isEmpty { Task { await voiceLib.refresh(p) } } }
    }

    // MARK: - 顶部三模型总览切换卡

    var overviewCards: some View {
        Section {
            HStack(spacing: 10) {
                roleCard(.hands, model: handsSummaryModel, detail: handsSummaryDetail, ok: state.status == .connected)
                roleCard(.expert, model: expertSummaryModel, detail: expertSummaryDetail, ok: expertOn && !expertSummaryModel.isEmpty)
                roleCard(.voice, model: voiceSummaryModel, detail: voiceSummaryDetail, ok: state.voiceOn)
                roleCard(.singing, model: singSummaryModel, detail: singSummaryDetail, ok: helpers.singing != nil && singLib.status?.ok == true)
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
    }

    func roleCard(_ role: ModelRoleTab, model: String, detail: String, ok: Bool) -> some View {
        let active = tab == role
        return Button { withAnimation(.easeInOut(duration: 0.16)) { tab = role } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: role.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? .white : role.tint)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(active ? role.tint : role.tint.opacity(0.14)))
                    Spacer(minLength: 0)
                    Circle().fill(ok ? P.landed : P.ink3.opacity(0.45)).frame(width: 7, height: 7)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(role.title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(P.ink)
                    Text(role.subtitle).font(.system(size: 11)).foregroundStyle(P.ink2)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                Text(model)
                    .font(T.mono.weight(.semibold))
                    .foregroundStyle(P.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.top, 2)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(active ? role.tint : P.ink2)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? role.tint.opacity(0.09) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(active ? role.tint : P.hairline, lineWidth: active ? 1.8 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    var handsSummaryModel: String { state.model.isEmpty ? L("未选择") : state.model }
    var handsSummaryDetail: String {
        if state.provider == "本地" {
            let host = URL(string: state.localBaseURL ?? "")?.port.map { ":\($0)" } ?? ""
            return L("本地\(host)")
        }
        return Words.shown(state.provider)
    }

    var expertSummaryModel: String {
        guard expertOn else { return L("未开启") }
        let m = expertModel.trimmingCharacters(in: .whitespaces)
        return m.isEmpty ? L("未选择") : m
    }
    var expertSummaryDetail: String {
        guard expertOn else { return L("不请教") }
        if expertSource == .local {
            let port = URL(string: expertPlace)?.port.map { ":\($0)" } ?? ""
            return L("本地\(port)")
        }
        let name = Self.cloudExpertChoices.first { $0.vendor == expertVendor }?.name ?? expertVendor
        return Words.shown(name)
    }

    var voiceSummaryModel: String {
        guard state.voiceOn else { return L("已关闭") }
        switch state.voiceEngine {
        case .local: return state.voiceServer.model.isEmpty ? L("本机默认") : state.voiceServer.model
        case .member: return L("ChatGPT 语音")
        case .system: return L("苹果自带")
        case .openai: return "OpenAI TTS"
        }
    }
    var voiceSummaryDetail: String {
        guard state.voiceOn else { return L("仅显示文字") }
        switch state.voiceEngine {
        case .local:
            let khz = String(format: "%.1f kHz", Double(state.voiceServer.rate) / 1000.0)
            if let s = voiceLib.status, s.canUnload { return (s.loaded ? L("在内存里") : L("休眠待命")) + " · \(khz)" }
            return L("本地 · \(khz)")
        case .member: return L("ChatGPT 会员")
        case .system: return L("本机系统")
        case .openai: return L("OpenAI 云端")
        }
    }

    // MARK: - 1. 操作模型面板（看屏幕、动手）

    var handsPlaces: [ModelLibrary.Place] {
        var out = state.modelPlaces
        for p in handsFound where !out.contains(where: { $0.url == p.url }) { out.append(p) }
        if let now = state.localBaseURL, !out.contains(where: { $0.url == now }) {
            out.insert(.init(name: L("现在用的"), url: now), at: 0)
        }
        return out
    }

    func handsInUse(_ item: ModelLibrary.Item) -> Bool {
        state.provider == "本地" && state.model == item.id && (state.localBaseURL == handsPlace || state.localBaseURL == nil)
    }

    @ViewBuilder var handsSections: some View {
        Section(header: FormHeader(L("操作模型（看屏幕、动手）"))) {
            Picker(L("模型来源"), selection: $handsSource) {
                Text(L("本地 / 自建")).tag(HandsSource.local)
                Text(L("会员订阅")).tag(HandsSource.plan)
                Text(L("云端 API")).tag(HandsSource.api)
            }
            .pickerStyle(.segmented)
            .onChange(of: handsSource) { _, s in switchHandsSource(s) }

            switch handsSource {
            case .local:
                placeBar(
                    label: L("操作服务"),
                    selection: $handsPlace,
                    places: handsPlaces,
                    adding: $handsAdding,
                    canRemove: state.modelPlaces.contains(where: { $0.url == handsPlace }) && state.localBaseURL != handsPlace,
                    onRefresh: { Task { await handsLib.refresh(handsPlace) } },
                    onRemove: {
                        state.modelPlaces.removeAll { $0.url == handsPlace }
                        handsPlace = state.localBaseURL ?? handsPlaces.first?.url ?? ""
                    }
                )
                if handsAdding {
                    addPlaceRow(
                        name: $handsNewName, url: $handsNewURL,
                        placeholderName: L("名字，比如：4090 显卡机"),
                        placeholderURL: "127.0.0.1:18309",
                        hint: L("支持 Seppia、oMLX、Ollama、LM Studio 等。外部机器请用 https 或转到本机端口。")
                    ) { u, n in
                        state.modelPlaces.removeAll { $0.url == u }
                        state.modelPlaces.append(.init(name: n, url: u))
                        (handsNewName, handsNewURL, handsAdding, handsPlace) = ("", "", false, u)
                    }
                }
                if let l = handsLib.listing {
                    if l.items.isEmpty { Text(L("这里还没有模型。")).foregroundStyle(P.ink2) }
                    ForEach(l.items) { item in
                        modelRow(
                            item: item, listing: l, lib: handsLib, needsVision: true,
                            isCurrent: handsInUse(item) && (item.loaded || !l.canLoad),
                            useLabel: l.canLoad && !item.loaded ? L("加载并使用") : L("使用"),
                            onUnload: { Task { await handsLib.unload(item, at: handsPlace) } },
                            onUse: {
                                let at = handsPlace
                                Task {
                                    guard await handsLib.load(item, at: at) else { return }
                                    state.useModel(item.id, at: at)
                                }
                            }
                        )
                    }
                    if l.canLoad {
                        Text(l.note ?? L("一次只放一个模型：换的时候先把别的卸掉，再加载新的。加载成功才会换过去。"))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                } else if handsLib.error == nil, !handsPlace.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text(L("正在看有哪些模型…")).foregroundStyle(P.ink2) }
                }
                if let e = handsLib.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
                LabeledContent(L("当前模型名")) {
                    HStack(spacing: 8) {
                        TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                            .onSubmit {
                                if state.provider != "本地" { state.provider = "本地" }
                                if !handsPlace.isEmpty { state.modelBaseURL = handsPlace }
                                state.brainSettingsChanged()
                            }
                        Button(L("保存")) {
                            state.useModel(state.model, at: handsPlace.isEmpty ? (state.localBaseURL ?? "") : handsPlace)
                        }.disabled(state.model.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

            case .plan:
                Picker(L("订阅方式"), selection: Binding(get: {
                    Self.planProviders.contains(state.provider) ? state.provider : ChatGPTPlan.providerName
                }, set: { name in
                    state.provider = name
                    state.model = ModelChoice.preselectedModel(provider: name)
                    state.brainSettingsChanged()
                })) {
                    ForEach(Self.planProviders, id: \.self) { Text(Words.shown($0)).tag($0) }
                }
                LabeledContent(L("模型名")) {
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 240)
                        .onSubmit { state.brainSettingsChanged() }
                }
                PlanNote(state: state)
                ChatGPTPlanRow(state: state)

            case .api:
                Picker(L("服务商"), selection: Binding(get: {
                    Self.apiProviders.contains(where: { $0.name == state.provider }) ? state.provider : (Self.apiProviders.first?.name ?? "OpenAI")
                }, set: { name in
                    state.provider = name
                    state.model = ModelChoice.preselectedModel(provider: name)
                    handsKey = KeychainDraft()
                    state.brainSettingsChanged()
                })) {
                    ForEach(Self.apiProviders, id: \.name) { Text(Words.shown($0.name)).tag($0.name) }
                }
                LabeledContent(L("模型名")) {
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 240)
                        .onSubmit { state.brainSettingsChanged() }
                }
                PlanNote(state: state)
                ModelPicksNote(provider: state.provider, model: state.model)
                if let account = BrainLaunch.provider(named: state.provider).keyAccount {
                    inlineKeyRow(account: account, draft: $handsKey) { state.keySaved(account: account) }
                }
            }
        }

        Section {
            DisclosureGroup(L("大脑连接与高级选项"), isExpanded: $showBrainAdvanced) {
                LabeledContent(L("大脑地址")) {
                    HStack(spacing: 8) {
                        brainStatusDot
                        TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                        if case .unreachable = state.status { Button(L("重试")) { state.connect() } }
                    }
                }
                if let note = state.brainNote {
                    Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
                }
                Toggle(isOn: $state.autoStartBrain) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("自动启动大脑"))
                        Text(L("当本机大脑地址没有响应时，用你选的操作模型和密钥自动启动。")).font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
        }
    }

    // MARK: - 2. 军师模型面板（难题、拆步骤）

    var expertPlacesList: [ModelLibrary.Place] {
        var out = state.expertPlaces
        for p in expertFound where !out.contains(where: { $0.url == p.url }) { out.append(p) }
        if let cur = helpers.expert?.url, !cur.isEmpty, !out.contains(where: { $0.url == cur }) {
            out.insert(.init(name: L("现在用的军师"), url: cur), at: 0)
        }
        return out
    }

    func expertInUse(_ item: ModelLibrary.Item) -> Bool {
        expertOn && expertSource == .local && helpers.expert?.url == expertPlace && helpers.expert?.model == item.id
    }

    @ViewBuilder var expertSections: some View {
        Section(header: FormHeader(L("军师模型（难题、拆步骤）"))) {
            Toggle(isOn: Binding(get: { expertOn }, set: { on in
                expertOn = on
                if !on {
                    helpers.expert = nil
                    writeHelpers()
                } else {
                    saveExpert()
                }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("启用军师模型"))
                    Text(L("平时由操作模型干活；遇到难题、拆长任务或卡住时才请教军师。只发文字，不发屏幕画面。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }

            if expertOn {
                Picker(L("军师来源"), selection: $expertSource) {
                    Text(L("本地 / 自建")).tag(ExpertSource.local)
                    Text(L("云端服务商")).tag(ExpertSource.cloud)
                }
                .pickerStyle(.segmented)
                .onChange(of: expertSource) { _, s in
                    if s == .local, expertPlace.isEmpty {
                        expertPlace = helpers.expert?.url ?? expertPlacesList.first?.url ?? ModelLibrary.expertEngines[0].url
                    }
                    saveExpert()
                }

                switch expertSource {
                case .local:
                    placeBar(
                        label: L("军师服务"),
                        selection: $expertPlace,
                        places: expertPlacesList,
                        adding: $expertAdding,
                        canRemove: state.expertPlaces.contains(where: { $0.url == expertPlace }) && helpers.expert?.url != expertPlace,
                        onRefresh: { Task { await expertLib.refresh(expertPlace) } },
                        onRemove: {
                            state.expertPlaces.removeAll { $0.url == expertPlace }
                            expertPlace = helpers.expert?.url ?? expertPlacesList.first?.url ?? ""
                        }
                    )
                    if expertAdding {
                        addPlaceRow(
                            name: $expertNewName, url: $expertNewURL,
                            placeholderName: L("名字，比如：M3 Ultra DeepSeek"),
                            placeholderURL: "127.0.0.1:18180",
                            hint: L("支持纯文本大模型（如 DeepSeek），无需视觉能力。支持本机端口或 https 地址。")
                        ) { u, n in
                            state.expertPlaces.removeAll { $0.url == u }
                            state.expertPlaces.append(.init(name: n, url: u))
                            (expertNewName, expertNewURL, expertAdding, expertPlace) = ("", "", false, u)
                        }
                    }
                    if let l = expertLib.listing {
                        if l.items.isEmpty { Text(L("这里还没有模型。")).foregroundStyle(P.ink2) }
                        ForEach(l.items) { item in
                            modelRow(
                                item: item, listing: l, lib: expertLib, needsVision: false,
                                isCurrent: expertInUse(item) && (item.loaded || !l.canLoad),
                                useLabel: l.canLoad && !item.loaded ? L("加载并设为军师") : L("设为军师"),
                                onUnload: { Task { await expertLib.unload(item, at: expertPlace) } },
                                onUse: {
                                    let at = expertPlace
                                    Task {
                                        guard await expertLib.load(item, at: at) else { return }
                                        expertModel = item.id
                                        expertPlace = at
                                        saveExpert()
                                    }
                                }
                            )
                        }
                    } else if expertLib.error == nil, !expertPlace.isEmpty {
                        HStack { ProgressView().controlSize(.small); Text(L("正在看军师服务上有哪些模型…")).foregroundStyle(P.ink2) }
                    }
                    if let e = expertLib.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
                    LabeledContent(L("军师模型名")) {
                        HStack(spacing: 8) {
                            TextField("", text: $expertModel, prompt: Text("expert")).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                                .onSubmit(saveExpert)
                            Button(L("保存"), action: saveExpert)
                                .disabled(expertModel.trimmingCharacters(in: .whitespaces).isEmpty || !Helpers.allowed(expertPlace))
                        }
                    }
                    if expertPlace.hasPrefix("https://") {
                        inlineKeyRow(account: Helpers.ownServerKey, draft: $expertKey) { state.brainSettingsChanged() }
                    }

                case .cloud:
                    Picker(L("军师服务商"), selection: Binding(get: { expertVendor }, set: { v in
                        expertVendor = v
                        expertModel = HelpersSections.advisers[v] ?? Self.cloudExpertChoices.first { $0.vendor == v }?.defaultModel ?? ""
                        expertKey = KeychainDraft()
                        saveExpert()
                    })) {
                        ForEach(Self.cloudExpertChoices, id: \.vendor) { Text(Words.shown($0.name)).tag($0.vendor) }
                    }
                    LabeledContent(L("军师模型名")) {
                        HStack(spacing: 8) {
                            TextField("", text: $expertModel).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                                .onSubmit(saveExpert)
                            Button(L("保存"), action: saveExpert)
                        }
                    }
                    if expertVendor == "workbuddy" {
                        WorkBuddyRow(signIn: state.workBuddySignIn, model: expertModel) { expertModel = $0; saveExpert() }
                    }
                    if let account = helpers.expertKeyAccount {
                        inlineKeyRow(account: account, draft: $expertKey) { state.brainSettingsChanged() }
                    }
                }
                if helpersSaveFailed { Text(L("没存上，请再试一次。")).font(T.callout).foregroundStyle(.red) }
            }
        }
    }

    // MARK: - 3. 语音模型面板（开口念话）

    var voicePlacesList: [ModelLibrary.Place] {
        var out = state.voicePlaces
        for p in voiceFound where !out.contains(where: { $0.url == p.url }) { out.append(p) }
        for p in ModelLibrary.voiceEngines where !out.contains(where: { $0.url == p.url }) { out.append(p) }
        let cur = state.voiceServer.url.trimmingCharacters(in: .whitespaces)
        if !cur.isEmpty, !out.contains(where: { $0.url == cur }) {
            out.insert(.init(name: L("现在用的语音"), url: cur), at: 0)
        }
        return out
    }

    func voiceModelInUse(_ modelId: String) -> Bool {
        let curAPI = state.voiceServer.url.isEmpty ? "http://127.0.0.1:8179/v1" : VoiceLibraryModel.apiBase(of: state.voiceServer.url)
        let samePlace = curAPI == VoiceLibraryModel.apiBase(of: voicePlace)
        let curModel = state.voiceServer.model.isEmpty ? "voxcpm2" : state.voiceServer.model
        return state.voiceEngine == .local && samePlace && curModel == modelId
    }

    @ViewBuilder var voiceSections: some View {
        Section(header: FormHeader(L("语音模型（开口念话）"))) {
            Toggle(isOn: $state.voiceOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("朗读回复"))
                    Text(L("打开后米洛会边显示文字边开口回复；语音模型独立选择与加载，不影响操作和军师。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L("音量"))
                VolumeRow()
                Text(L("只管米洛说话、唱歌和试听，不动电脑的总音量。")).font(T.callout).foregroundStyle(P.ink2)
            }

            if state.voiceOn {
                Picker(L("语音来源"), selection: $state.voiceEngine) {
                    Text(L("本地服务")).tag(SpeechSettings.Engine.local)
                    Text("ChatGPT").tag(SpeechSettings.Engine.member)
                    Text(L("系统语音")).tag(SpeechSettings.Engine.system)
                    Text("OpenAI").tag(SpeechSettings.Engine.openai)
                }
                .pickerStyle(.segmented)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }

                if state.voiceEngine == .local {
                    placeBar(
                        label: L("语音服务"),
                        selection: $voicePlace,
                        places: voicePlacesList,
                        adding: $voiceAdding,
                        canRemove: state.voicePlaces.contains(where: { $0.url == voicePlace }) && state.voiceServer.url != voicePlace,
                        onRefresh: { Task { await voiceLib.refresh(voicePlace) } },
                        onRemove: {
                            state.voicePlaces.removeAll { $0.url == voicePlace }
                            voicePlace = state.voiceServer.url.isEmpty ? (voicePlacesList.first?.url ?? "") : state.voiceServer.url
                        }
                    )
                    if voiceAdding {
                        addPlaceRow(
                            name: $voiceNewName, url: $voiceNewURL,
                            placeholderName: L("名字，比如：ZONOS3 语音机"),
                            placeholderURL: "127.0.0.1:19129",
                            hint: L("兼容 OpenAI /v1/audio/speech，支持 SSE 流式念话与 token 统计。仅允许本机或 https。")
                        ) { u, n in
                            state.voicePlaces.removeAll { $0.url == u }
                            state.voicePlaces.append(.init(name: n, url: u))
                            (voiceNewName, voiceNewURL, voiceAdding, voicePlace) = ("", "", false, u)
                        }
                    }

                    if let s = voiceLib.status {
                        ForEach(s.models, id: \.self) { mid in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mid).font(T.mono).lineLimit(1).truncationMode(.middle)
                                    Text(ModelLibrary.voiceLine(s)).font(T.callout).foregroundStyle(P.ink2)
                                }
                                Spacer()
                                if let w = voiceLib.working {
                                    ProgressView().controlSize(.small)
                                    TimelineView(.periodic(from: w.since, by: 1)) { t in
                                        Text(L("\(max(0, Int(t.date.timeIntervalSince(w.since)))) 秒"))
                                            .font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                                    }
                                } else {
                                    if s.canUnload {
                                        if s.loaded {
                                            Button(L("卸载")) { Task { await voiceLib.unload(at: voicePlace) } }
                                        } else {
                                            Button(L("预热加载")) { Task { _ = await voiceLib.warm(model: mid, at: voicePlace) } }
                                        }
                                    }
                                    if voiceModelInUse(mid) {
                                        Label(L("正在用"), systemImage: "checkmark.circle.fill").foregroundStyle(P.landed).font(T.callout)
                                    } else {
                                        Button(L("使用")) {
                                            let api = VoiceLibraryModel.apiBase(of: voicePlace)
                                            let rate = s.sampleRate ?? (mid.lowercased().contains("zonos") ? 44_100 : 48_000)
                                            state.voiceEngine = .local
                                            state.voiceServer = VoiceServer(url: api, model: mid, rate: rate)
                                        }
                                    }
                                }
                            }
                        }
                    } else if voiceLib.error == nil, !voicePlace.isEmpty {
                        HStack { ProgressView().controlSize(.small); Text(L("正在检查语音服务状态…")).foregroundStyle(P.ink2) }
                    }
                    if let e = voiceLib.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }

                    LabeledContent(L("模型名与采样率")) {
                        HStack(spacing: 8) {
                            TextField("", text: $state.voiceServer.model, prompt: Text("zonos3-small"))
                                .font(T.mono).textFieldStyle(.roundedBorder).frame(width: 170)
                            Picker("", selection: $state.voiceServer.rate) {
                                ForEach([24_000, 44_100, 48_000], id: \.self) { Text(verbatim: "\($0) Hz").tag($0) }
                            }.labelsHidden().frame(width: 105)
                        }
                    }
                }

                Picker(L("音色"), selection: $state.voiceName) {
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
                if ![.local, .member].contains(state.voiceEngine) {
                    HStack {
                        Text(L("语速")).accessibilityHidden(true)
                        Spacer()
                        Text(L("慢")).font(T.caption).foregroundStyle(P.ink3)
                        Slider(value: $state.voiceRate, in: 0...1).frame(width: 150).accessibilityLabel(L("语速"))
                        Text(L("快")).font(T.caption).foregroundStyle(P.ink3)
                    }
                }
                LabeledContent(L("试听")) {
                    Button(L("播放测试回复")) { state.playTestReply() }
                }
                Text(state.voiceEngine == .local
                     ? L("由你自己的语音服务器生成，文字不上公网。休眠时首次出声可先点「预热加载」，连不上时自动退回苹果自带声音。")
                     : state.voiceEngine == .member
                     ? L("通过你登录过的 Codex CLI 走 ChatGPT 会员语音，不用密钥，连不上时自动退回苹果自带声音。")
                     : state.voiceEngine == .system
                     ? L("在本机朗读：无需密钥，什么都不会离开你的电脑。")
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? L("用你的 OpenAI 密钥在云端边生成边播放。")
                        : L("需要保存 OPENAI_API_KEY（见下方「全部 API 密钥」）。")))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    // MARK: - 4. 唱歌面板（作曲、翻唱）

    var singSummaryModel: String {
        guard helpers.singing != nil else { return L("未开启") }
        return singLib.status?.models.first ?? L("连不上")
    }
    var singSummaryDetail: String {
        guard let s = singLib.status else { return L("本地服务") }
        return s.loaded ? L("在内存里") : L("休眠待命")
    }

    func saveSinging(_ s: Helpers.Singing?) {
        helpers.singing = s
        writeHelpers()
    }

    /// 服务上有的嗓子才列出来；没连上就全列。
    var singVoices: [(id: String, name: String)] {
        let has = Set(singLib.status?.voices ?? [])
        return SpeechSettings.localVoices.filter { has.isEmpty || has.contains($0.id) }
    }

    @ViewBuilder var singingSections: some View {
        Section(header: FormHeader(L("唱歌模型（作曲、翻唱）")).task { await singLib.cache(at: singPlace) }) {
            Toggle(isOn: Binding(get: { helpers.singing != nil }, set: { on in saveSinging(on ? .init(url: singPlace) : nil) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("让它会唱歌"))
                    Text(L("打开后说“唱首歌给我听”就行：它写词，唱歌服务作曲，再换成它自己的嗓子唱出来。")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            HStack {
                Text(L("唱歌服务"))
                TextField("", text: $singPlace, prompt: Text(verbatim: Helpers.Singing.usual)).font(T.mono).labelsHidden()
                    .multilineTextAlignment(.trailing).accessibilityLabel(L("唱歌服务"))
                    .onSubmit {
                        guard let u = ModelLibrary.address(singPlace) else { return }
                        singPlace = VoiceLibraryModel.apiBase(of: u)
                        if var s = helpers.singing { s.url = singPlace; saveSinging(s) }
                        Task { await singLib.refresh(singPlace) }
                    }
                Button { Task { await singLib.refresh(singPlace) } } label: { Image(systemName: "arrow.clockwise") }
                    .help(L("重新看一遍")).accessibilityLabel(L("刷新"))
            }
            if let s = singLib.status {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.models.joined(separator: " + ")).font(T.mono).lineLimit(1).truncationMode(.middle)
                        Text(ModelLibrary.voiceLine(s)).font(T.callout).foregroundStyle(P.ink2)
                    }
                    Spacer()
                    if let w = singLib.working {
                        ProgressView().controlSize(.small)
                        seconds(since: w.since)
                    } else if s.loaded {
                        Button(L("卸载")) { Task { await singLib.unload(at: singPlace) } }
                    } else {
                        Button(L("加载")) { Task { await singLib.load(at: singPlace) } }
                    }
                }
            }
            if let e = singLib.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
            if helpers.singing != nil {
                Picker(L("谁来唱"), selection: Binding(get: { helpers.singing?.voice ?? "" }, set: { v in
                    guard var s = helpers.singing else { return }
                    s.voice = v.isEmpty ? nil : v
                    saveSinging(s)
                })) {
                    Text(L("跟着人物")).tag("")
                    ForEach(singVoices, id: \.id) { Text($0.name).tag($0.id) }
                    Text(L("模型自己的歌手")).tag(Helpers.Singing.original)
                }
                LabeledContent(L("试一试")) {
                    HStack {
                        songNow
                        Button(L("唱一段")) { state.sing(Self.trySong) }.disabled(singing)
                        Button(L("翻唱一首…")) { pickSong() }.disabled(singing)
                    }
                }
                if case .failed(let why) = songs.state { Text(why).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
            }
            if let kept = singLib.kept {
                LabeledContent(L("留着的歌")) {
                    HStack {
                        Text(L("\(kept.count) 首，\(kept.bytes.formatted(.byteCount(style: .file)))")).foregroundStyle(P.ink2)
                        Button(L("现在清掉翻唱")) { Task { await singLib.cache("DELETE", at: singPlace) } }.disabled(singing || kept.count == 0)
                    }
                }
                Picker(L("翻唱多久没听就自动删"), selection: Binding(get: { Int(kept.days) }, set: { d in Task { await singLib.cache("POST", "?days=\(d)", at: singPlace) } })) {
                    ForEach(Array(Set([7, 30, 90, 365, Int(kept.days)])).sorted(), id: \.self) { Text(L("\($0) 天")).tag($0) }
                }
                Text(L("它自己写的歌不按天数删，只在攒得太多时从最久没听的删起。")).font(T.callout).foregroundStyle(P.ink2)
            }
            if helpersSaveFailed { Text(L("没存上，请再试一次。")).font(T.callout).foregroundStyle(.red) }
            Text(L("歌词和歌只送到你填的这台机器，不上公网。翻唱别人的歌只适合自己听，公开发布要先拿到授权。"))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    var singing: Bool { if case .making = songs.state { return true } else { return false } }

    @ViewBuilder var songNow: some View {
        switch songs.state {
        case .making(_, let stage, let since):
            ProgressView().controlSize(.small)
            Text(SongPlayer.words(stage)).font(T.caption).foregroundStyle(P.ink2)
            seconds(since: since)
            Button(L("不要了")) { songs.cancel() }
        case .playing(let title):
            Text(L("正在唱《\(title)》")).font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            Button(L("停")) { songs.hush() }
        case .idle, .failed:
            if songs.last != nil { Button(L("再听一遍")) { songs.again() } }
        }
    }

    func seconds(since: Date) -> some View {
        TimelineView(.periodic(from: since, by: 1)) { t in
            Text(L("\(max(0, Int(t.date.timeIntervalSince(since)))) 秒")).font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
        }
    }

    static let trySong = SongEvent(title: "慢慢走", lyrics: """
        [Verse]
        清晨的窗台落了一层光
        你把昨夜的梦轻轻放
        [Chorus]
        慢慢走 慢慢走
        风会替你开路口
        慢慢走 慢慢走
        灯火还在等你回头
        """, style: "warm mandarin pop ballad, clear lead vocal, piano, acoustic guitar, 80 bpm", seconds: 40, language: "zh")

    /// 选一个声音文件翻唱。文件只在你点了“打开”之后才读。
    func pickSong() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = false
        p.prompt = L("翻唱")
        guard p.runModal() == .OK, let u = p.url else { return }
        state.sing(SongEvent(title: u.deletingPathExtension().lastPathComponent, lyrics: "", style: "", seconds: 0, language: "", cover: u.path))
    }

    // MARK: - 外接工具（MCP）& 全部密钥

    var toolsSection: some View {
        Section(header: FormHeader(L("外接工具（MCP）"))) {
            ForEach(helpers.tools ?? []) { t in
                HStack {
                    Toggle(isOn: Binding(get: { t.on ?? true }, set: { on in
                        guard let i = helpers.tools?.firstIndex(where: { $0.id == t.id }) else { return }
                        helpers.tools![i].on = on
                        writeHelpers()
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name)
                            Text(t.id).font(T.mono).foregroundStyle(P.ink2).lineLimit(1).truncationMode(.middle).help(t.id)
                        }
                    }
                    Button(L("删除")) {
                        helpers.tools?.removeAll { $0.id == t.id }
                        writeHelpers()
                    }
                }
            }
            if addingTool {
                HStack {
                    TextField("", text: $newToolName, prompt: Text(L("名字"))).textFieldStyle(.roundedBorder).frame(width: 110)
                    TextField("", text: $newToolLine, prompt: Text(L("命令，或者 https 地址"))).font(T.mono).textFieldStyle(.roundedBorder)
                    Button(L("添加")) {
                        guard let t = Helpers.Tools(name: newToolName, line: newToolLine) else { return }
                        helpers.tools = (helpers.tools ?? []).filter { $0.id != t.id } + [t]
                        (newToolName, newToolLine, addingTool) = ("", "", false)
                        writeHelpers()
                    }.disabled(Helpers.Tools(name: newToolName, line: newToolLine) == nil)
                }.labelsHidden()
            } else {
                Button(L("添加工具")) { addingTool = true }
            }
            Text(L("接上以后，有合适的工具它会直接用，不用去屏幕上点。会改东西的工具先问你一声。"))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    var allKeysSection: some View {
        Section {
            DisclosureGroup(L("全部 API 密钥"), isExpanded: $showAllKeys) {
                Picker(L("密钥"), selection: $keyAccount) {
                    ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
                }
                .onChange(of: keyAccount) { _, _ in keyDraft = KeychainDraft() }
                inlineKeyRow(account: keyAccount, draft: $keyDraft) { state.keySaved(account: keyAccount) }
                Text(L("密钥保存在系统钥匙串中，仅在启动本机大脑时作为环境变量传入，不写入日志也不上传。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    // MARK: - 共用小控件

    func placeBar(label: String, selection: Binding<String>, places: [ModelLibrary.Place], adding: Binding<Bool>,
                  canRemove: Bool, onRefresh: @escaping () -> Void, onRemove: @escaping () -> Void) -> some View {
        HStack {
            Picker(label, selection: selection) {
                ForEach(places, id: \.url) { Text($0.name).tag($0.url) }
            }
            Button(action: onRefresh) { Image(systemName: "arrow.clockwise") }
                .help(L("重新看一遍")).accessibilityLabel(L("刷新"))
            Button { adding.wrappedValue.toggle() } label: { Image(systemName: "plus") }
                .help(L("添加一处")).accessibilityLabel(L("添加一处"))
            if canRemove {
                Button(action: onRemove) { Image(systemName: "minus") }
                    .help(L("移除这一处（不会删模型）")).accessibilityLabel(L("移除这一处"))
            }
        }
    }

    func addPlaceRow(name: Binding<String>, url: Binding<String>, placeholderName: String, placeholderURL: String,
                     hint: String, onAdd: @escaping (String, String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("", text: name, prompt: Text(placeholderName)).textFieldStyle(.roundedBorder)
                TextField("", text: url, prompt: Text(placeholderURL)).font(T.mono).textFieldStyle(.roundedBorder)
                Button(L("添加")) {
                    guard let u = ModelLibrary.address(url.wrappedValue) else { return }
                    let n = name.wrappedValue.trimmingCharacters(in: .whitespaces)
                    onAdd(u, n.isEmpty ? u : n)
                }.disabled(ModelLibrary.address(url.wrappedValue) == nil)
            }.labelsHidden()
            Text(hint).font(T.callout).foregroundStyle(P.ink2)
        }
    }

    func modelRow(item: ModelLibrary.Item, listing: ModelLibrary.Listing, lib: ModelLibraryModel,
                  needsVision: Bool, isCurrent: Bool, useLabel: String,
                  onUnload: @escaping () -> Void, onUse: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.id).font(T.mono).lineLimit(1).truncationMode(.middle).help(item.id)
                Text(ModelLibrary.line(item, in: listing, needsVision: needsVision)).font(T.callout).foregroundStyle(P.ink2)
            }
            Spacer()
            if let w = lib.working, w.id == item.id {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: w.since, by: 1)) { t in
                    Text(L("\(max(0, Int(t.date.timeIntervalSince(w.since)))) 秒")
                         + (ModelLibrary.estimate(item, in: listing).map { L("，约需 \($0) 秒") } ?? ""))
                        .font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                }
            } else {
                if listing.canLoad, !listing.swaps, item.loaded {
                    Button(L("卸载"), action: onUnload).disabled(lib.working != nil)
                }
                if isCurrent {
                    Label(L("正在用"), systemImage: "checkmark.circle.fill").foregroundStyle(P.landed).font(T.callout)
                } else {
                    let blocked = lib.working != nil || (needsVision && !item.sees) || !ModelLibrary.fits(item, in: listing)
                    Button(useLabel, action: onUse).disabled(blocked)
                }
            }
        }
    }

    @ViewBuilder func inlineKeyRow(account: String, draft: Binding<KeychainDraft>, onSaved: @escaping () -> Void) -> some View {
        if KeychainStore.has(account: account) && !draft.wrappedValue.replacing {
            LabeledContent(account) {
                HStack(spacing: 8) {
                    Label(L("已保存"), systemImage: "checkmark.circle.fill").foregroundStyle(P.landed).font(T.callout)
                    Button(L("替换")) { draft.wrappedValue.beginReplacement() }
                }
            }
        } else {
            HStack {
                SecureField(L("粘贴密钥（\(account)）"), text: draft.value)
                Button(L("保存")) {
                    if draft.wrappedValue.save(using: { KeychainStore.save($0, account: account) }) { onSaved() }
                }.disabled(!draft.wrappedValue.canSave)
            }
            if draft.wrappedValue.saveFailed { Text(L("未能写入钥匙串，请重试。")).foregroundStyle(.red) }
        }
    }

    var brainStatusDot: some View {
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

    // MARK: - 状态同步与自动发现

    func syncInitialState() {
        // 操作来源
        if state.provider == "本地" { handsSource = .local }
        else if Self.planProviders.contains(state.provider) { handsSource = .plan }
        else { handsSource = .api }

        if handsPlace.isEmpty {
            handsPlace = state.localBaseURL ?? handsPlaces.first?.url ?? ModelLibrary.localEngines[0].url
        }

        // 军师状态
        helpers = state.helpers.load()
        if let e = helpers.expert {
            expertOn = true
            if let u = e.url, !u.isEmpty {
                expertSource = .local
                expertPlace = u
                expertModel = e.model ?? ""
            } else {
                expertSource = .cloud
                let parts = (e.spec ?? "").split(separator: ":", maxSplits: 1).map(String.init)
                expertVendor = parts.first ?? "deepseek"
                expertModel = e.model ?? (parts.count > 1 ? parts[1] : "")
            }
        } else {
            expertOn = false
        }
        if let s = helpers.singing { singPlace = s.url }
        if expertPlace.isEmpty {
            expertPlace = helpers.expert?.url ?? expertPlacesList.first?.url ?? ModelLibrary.expertEngines[0].url
        }

        // 语音地址
        if voicePlace.isEmpty {
            let cur = state.voiceServer.url.trimmingCharacters(in: .whitespaces)
            voicePlace = cur.isEmpty ? ModelLibrary.voiceEngines[0].url : VoiceLibraryModel.apiBase(of: cur)
        }
    }

    func switchHandsSource(_ source: HandsSource) {
        switch source {
        case .local:
            if state.provider != "本地" {
                state.provider = "本地"
                if !handsPlace.isEmpty { state.modelBaseURL = handsPlace }
                state.brainSettingsChanged()
            }
        case .plan:
            if !Self.planProviders.contains(state.provider) {
                state.provider = ChatGPTPlan.providerName
                state.model = ModelChoice.preselectedModel(provider: state.provider)
                state.brainSettingsChanged()
            }
        case .api:
            if state.provider == "本地" || Self.planProviders.contains(state.provider) || state.provider == "演示" {
                state.provider = Self.apiProviders.first?.name ?? "OpenAI"
                state.model = ModelChoice.preselectedModel(provider: state.provider)
                state.brainSettingsChanged()
            }
        }
    }

    func saveExpert() {
        guard expertOn else {
            helpers.expert = nil
            writeHelpers()
            return
        }
        let m = expertModel.trimmingCharacters(in: .whitespaces)
        if expertSource == .local {
            let a = expertPlace.trimmingCharacters(in: .whitespaces)
            guard Helpers.allowed(a), !m.isEmpty else { return }
            helpers.expert = .init(url: a, model: m)
        } else {
            helpers.expert = .init(spec: m.isEmpty ? expertVendor : "\(expertVendor):\(m)")
        }
        writeHelpers()
        if let account = helpers.expertKeyAccount, KeychainStore.has(account: account) { state.brainSettingsChanged() }
    }

    func writeHelpers() { helpersSaveFailed = (try? state.helpers.save(helpers)) == nil }

    func discoverAll() async {
        let hp = handsPlace, ep = expertPlace, vp = voicePlace
        // 四处一起看，一处连不上不耽误别处。
        async let h: Void = hp.isEmpty ? () : handsLib.refresh(hp)
        async let e: Void = ep.isEmpty ? () : expertLib.refresh(ep)
        async let v: Void = vp.isEmpty ? () : voiceLib.refresh(vp)
        async let s: Void = singLib.refresh(singPlace)
        _ = await (h, e, v, s)

        // 顺手探测本机常见引擎端口
        for p in ModelLibrary.localEngines where !handsPlaces.contains(where: { $0.url == p.url }) {
            if let r = try? await handsLib.send("GET", p.url + "/models", 1), r.status == 200, ModelLibrary.parseModels(r.body) != nil {
                handsFound.append(p)
            }
        }
        for p in ModelLibrary.expertEngines where !expertPlacesList.contains(where: { $0.url == p.url }) {
            if let r = try? await expertLib.send("GET", p.url + "/models", 1), r.status == 200, ModelLibrary.parseModels(r.body) != nil {
                expertFound.append(p)
            }
        }
        for p in ModelLibrary.voiceEngines where !voicePlacesList.contains(where: { $0.url == p.url }) {
            if await voiceLib.probe(p.url) != nil { voiceFound.append(p) }
        }
    }
}
