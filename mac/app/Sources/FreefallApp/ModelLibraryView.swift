import FreefallCore
import SwiftUI

/// 本机定制：设置 → 模型 → 模型库。列出一处服务上的模型，点一下就加载并换过去。
/// 一次只放一个：先卸掉别的再加载；加载成功以后才换，失败就维持原样。
@MainActor final class ModelLibraryModel: ObservableObject {
    typealias Reply = (status: Int, body: Data)
    /// 替换掉就不联网（测试用）。
    var send: (_ method: String, _ url: String, _ timeout: Double) async throws -> Reply = ModelLibraryModel.http

    @Published var listing: ModelLibrary.Listing?
    @Published var error: String?
    /// 上一次没连上，`error` 说的就是这件事。
    private var unreachable = false
    /// 正在加载或卸载的模型，和从什么时候开始的。
    @Published var working: (id: String, since: Date)?
    private var place = ""

    /// 不走系统代理：地址要么是本机，要么是用户自己的服务。
    static func http(_ method: String, _ url: String, _ timeout: Double) async throws -> Reply {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]
        c.timeoutIntervalForRequest = timeout
        c.timeoutIntervalForResource = timeout
        let s = URLSession(configuration: c)
        defer { s.finishTasksAndInvalidate() }
        var r = URLRequest(url: u)
        r.httpMethod = method
        let (d, resp) = try await s.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    private static func path(_ base: String, _ id: String, _ verb: String) -> String {
        var ok = CharacterSet.urlPathAllowed
        ok.remove("/")
        return "\(base)/models/\(id.addingPercentEncoding(withAllowedCharacters: ok) ?? id)/\(verb)"
    }

    func fetch(_ base: String) async -> ModelLibrary.Listing? {
        if let r = try? await send("GET", base + "/models/status", 5), r.status == 200, let l = ModelLibrary.parseStatus(r.body) { return l }
        if let r = try? await send("GET", base + "/models", 5), r.status == 200 { return ModelLibrary.parseModels(r.body) }
        return nil
    }

    func refresh(_ base: String) async {
        if base != place { listing = nil; error = nil }
        place = base
        let l = await fetch(base)
        guard base == place else { return }  // 中途换了地方，这份作废
        listing = l
        let was = unreachable
        unreachable = l == nil
        if l == nil { error = L("连不上 \(base)。看看那台机器和模型服务开着没有。") } else if working == nil, was { error = nil }
    }

    /// 有别的程序正在让这处引擎干活吗（卸载会打断它）。
    private func busy(_ base: String) async -> Bool {
        let root = base.hasSuffix("/v1") ? String(base.dropLast(3)) : base
        guard let r = try? await send("GET", root + "/api/status", 5), r.status == 200,
              let o = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any] else { return false }
        return (o["active_requests"] as? Int ?? 0) + (o["waiting_requests"] as? Int ?? 0) > 0
    }

    private func unloadAndWait(_ base: String, _ id: String) async throws {
        let r = try await send("POST", Self.path(base, id, "unload"), 60)
        guard [200, 202, 400].contains(r.status) else { throw Failure(ModelLibrary.failure(status: r.status, body: r.body)) }  // 400 = 本来就没加载
        for _ in 0..<60 {
            if await fetch(base)?.items.first(where: { $0.id == id })?.loaded != true { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw Failure(L("\(id) 一直没卸下来"))
    }

    struct Failure: Error { let why: String; init(_ why: String) { self.why = why } }

    /// 加载 `item`；`true` = 可以换过去了。
    func load(_ item: ModelLibrary.Item, at base: String) async -> Bool {
        guard working == nil else { return false }
        error = nil
        guard let now = await fetch(base) else { await refresh(base); return false }
        guard now.canLoad else { return true }  // 这处服务自己管加载
        working = (item.id, Date())
        defer { working = nil }
        do {
            let others = ModelLibrary.toUnload(for: item.id, in: now)
            if !others.isEmpty, await busy(base) { throw Failure(L("\(others.joined(separator: "、")) 正在给别的程序干活，等它忙完再换")) }
            for id in others { try await unloadAndWait(base, id) }
            let r = try await send("POST", Self.path(base, item.id, "load"), 900)
            guard r.status == 200 else { throw Failure(ModelLibrary.failure(status: r.status, body: r.body)) }
            listing = await fetch(base) ?? listing
            return true
        } catch {
            let why = (error as? Failure)?.why ?? error.localizedDescription
            await refresh(base)
            self.error = L("没换成：\(why)。还是用原来的模型。")
            return false
        }
    }

    func unload(_ item: ModelLibrary.Item, at base: String) async {
        guard working == nil else { return }
        error = nil
        working = (item.id, Date())
        defer { working = nil }
        do {
            if await busy(base) { throw Failure(L("它正在干活，等忙完再卸")) }
            try await unloadAndWait(base, item.id)
        } catch { self.error = L("没卸下来：\((error as? Failure)?.why ?? "\(error.localizedDescription)")") }
        if let l = await fetch(base) { listing = l }
    }
}

struct ModelLibrarySection: View {
    @ObservedObject var state: AppState
    @StateObject var library = ModelLibraryModel()
    @ViewState var place = ""
    @ViewState var adding = false
    @ViewState var newName = ""
    @ViewState var newURL = ""
    @ViewState var found: [ModelLibrary.Place] = []

    var places: [ModelLibrary.Place] {
        var out = state.modelPlaces
        for p in found where !out.contains(where: { $0.url == p.url }) { out.append(p) }
        if let now = state.localBaseURL, !out.contains(where: { $0.url == now }) { out.insert(.init(name: L("现在用的"), url: now), at: 0) }
        return out
    }

    func inUse(_ item: ModelLibrary.Item) -> Bool {
        state.provider == "本地" && state.model == item.id && state.localBaseURL == place
    }

    var body: some View {
        Section(header: FormHeader(L("模型库"))) {
            HStack {
                Picker(L("模型放在哪"), selection: $place) {
                    ForEach(places, id: \.url) { Text($0.name).tag($0.url) }
                }
                Button { Task { await library.refresh(place) } } label: { Image(systemName: "arrow.clockwise") }
                    .help(L("重新看一遍")).accessibilityLabel(L("刷新"))
                Button { adding.toggle() } label: { Image(systemName: "plus") }.help(L("添加一处")).accessibilityLabel(L("添加一处"))
                if state.modelPlaces.contains(where: { $0.url == place }), state.localBaseURL != place {
                    Button {
                        state.modelPlaces.removeAll { $0.url == place }
                        place = state.localBaseURL ?? places.first?.url ?? ""
                    } label: { Image(systemName: "minus") }.help(L("移除这一处（不会删模型）")).accessibilityLabel(L("移除这一处"))
                }
            }
            if adding { addRow }
            if let l = library.listing {
                if l.items.isEmpty { Text(L("这里还没有模型。")).foregroundStyle(P.ink2) }
                ForEach(l.items) { row($0, l) }
                if l.canLoad {
                    Text(l.note ?? L("一次只放一个模型：换的时候先把别的卸掉，再加载新的。加载成功才会换过去。"))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            } else if library.error == nil {
                HStack { ProgressView().controlSize(.small); Text(L("正在看有哪些模型…")).foregroundStyle(P.ink2) }
            }
            if let e = library.error { Text(e).font(T.callout).foregroundStyle(.red).textSelection(.enabled) }
        }
        .task { await start() }
        .onChange(of: place) { _, p in Task { await library.refresh(p) } }
    }

    var addRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("", text: $newName, prompt: Text(L("名字，比如：家里的显卡机"))).textFieldStyle(.roundedBorder)
                TextField("", text: $newURL, prompt: Text("127.0.0.1:8000")).font(T.mono).textFieldStyle(.roundedBorder)
                Button(L("添加")) {
                    guard let u = ModelLibrary.address(newURL) else { return }
                    state.modelPlaces.removeAll { $0.url == u }
                    state.modelPlaces.append(.init(name: newName.isEmpty ? u : newName, url: u))
                    (newName, newURL, adding, place) = ("", "", false, u)
                }.disabled(ModelLibrary.address(newURL) == nil)
            }.labelsHidden()
            Text(L("支持 oMLX、Ollama、LM Studio 这类服务。别的机器要用 https 地址，或者先转到本机端口：没加密的外部地址会把屏幕画面明文传出去，所以不让加。"))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    func row(_ item: ModelLibrary.Item, _ l: ModelLibrary.Listing) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.id).font(T.mono).lineLimit(1).truncationMode(.middle).help(item.id)
                Text(ModelLibrary.line(item, in: l)).font(T.callout).foregroundStyle(P.ink2)
            }
            Spacer()
            if let w = library.working, w.id == item.id {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: w.since, by: 1)) { t in
                    Text(L("\(max(0, Int(t.date.timeIntervalSince(w.since)))) 秒") + (ModelLibrary.estimate(item, in: l).map { L("，约需 \($0) 秒") } ?? ""))
                        .font(T.caption).foregroundStyle(P.ink2).monospacedDigit()
                }
            } else {
                if l.canLoad, !l.swaps, item.loaded {
                    Button(L("卸载")) { Task { await library.unload(item, at: place) } }.disabled(library.working != nil)
                }
                if inUse(item), item.loaded || !l.canLoad {
                    Label(L("正在用"), systemImage: "checkmark.circle.fill").foregroundStyle(P.landed).font(T.callout)
                } else {
                    Button(l.canLoad && !item.loaded ? L("加载并使用") : L("使用")) { use(item) }
                        .disabled(library.working != nil || !item.sees || !ModelLibrary.fits(item, in: l))
                }
            }
        }
    }

    func use(_ item: ModelLibrary.Item) {
        let at = place
        Task {
            guard await library.load(item, at: at) else { return }
            state.useModel(item.id, at: at)
        }
    }

    func start() async {
        if place.isEmpty { place = state.localBaseURL ?? places.first?.url ?? ModelLibrary.localEngines[0].url }
        // 顺手找找这台 Mac 上开着的引擎。
        for p in ModelLibrary.localEngines where !places.contains(where: { $0.url == p.url }) {
            if let r = try? await library.send("GET", p.url + "/models", 1), r.status == 200, ModelLibrary.parseModels(r.body) != nil { found.append(p) }
        }
    }
}

extension AppState {
    /// 换成 `place` 那处的 `id`，并重启自己的大脑。
    func useModel(_ id: String, at place: String) {
        modelBaseURL = place
        provider = "本地"
        model = id
        applyBrainSettings()
    }
}
