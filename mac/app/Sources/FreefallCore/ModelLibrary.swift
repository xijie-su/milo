import Foundation

/// 本机定制：模型库。看一处模型服务上有哪些模型、多大、在不在内存里、放不放得下。
/// oMLX 有 `/v1/models/status`、`/load`、`/unload`，能加载和卸载；别的服务只有
/// `/v1/models`，选了就用，由它自己管内存。这里只有纯逻辑，联网在 ModelLibraryView。
public enum ModelLibrary {
    /// 一处模型服务：这台 Mac 上的引擎，或经隧道连过来的别的机器。
    public struct Place: Codable, Equatable, Hashable, Sendable {
        public var name: String
        public var url: String  // 以 /v1 结尾
        public init(name: String, url: String) { self.name = name; self.url = url }
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public var id: String
        /// 服务附带的友好名字（如 DeepSeek V4.1 Flash 1214），没有就是 nil。
        public var label: String?
        public var bytes: Int64?
        public var loaded: Bool
        public var loading: Bool
        /// 能不能看图。操作模型每一步都要看屏幕，军师模型不需要看图。
        public var sees: Bool
        public init(id: String, label: String? = nil, bytes: Int64? = nil, loaded: Bool = false, loading: Bool = false, sees: Bool = true) {
            self.id = id; self.label = label; self.bytes = bytes; self.loaded = loaded; self.loading = loading; self.sees = sees
        }
    }

    public struct Listing: Equatable, Sendable {
        public var items: [Item]
        /// 这处服务最多给模型用多少内存；nil = 它没说。
        public var ceiling: Int64?
        /// 有加载、卸载接口。
        public var canLoad: Bool
        public var secondsPerGB: Double?
        /// 换挡式的服务（4090 的换挡台）：叫它加载新的，它自己把旧的换下来，失败自己退回去。
        /// 不先卸、也不给卸载按钮：卸了别的机器就没模型用了。
        public var swaps: Bool
        /// 服务自己要对用户说的话。
        public var note: String?
        public init(items: [Item], ceiling: Int64? = nil, canLoad: Bool = false, secondsPerGB: Double? = nil, swaps: Bool = false, note: String? = nil) {
            self.items = items; self.ceiling = ceiling; self.canLoad = canLoad; self.secondsPerGB = secondsPerGB
            self.swaps = swaps; self.note = note
        }
    }

    /// 起步就试的本机引擎端口：oMLX、Ollama、LM Studio。
    public static let localEngines: [Place] = [
        Place(name: L("这台 Mac（oMLX）"), url: "http://127.0.0.1:8000/v1"),
        Place(name: L("这台 Mac（Ollama）"), url: "http://127.0.0.1:11434/v1"),
        Place(name: L("这台 Mac（LM Studio）"), url: "http://127.0.0.1:1234/v1"),
    ]

    /// 语音服务的常见本机端口：ZONOS3-Small (19129) 与默认本机语音 (8179)。
    public static let voiceEngines: [Place] = [
        Place(name: L("本机语音（19129）"), url: "http://127.0.0.1:19129/v1"),
        Place(name: L("本机语音（8179）"), url: "http://127.0.0.1:8179/v1"),
    ]

    /// 军师服务的常见本机端口。
    public static let expertEngines: [Place] = [
        Place(name: L("本机军师（18180）"), url: "http://127.0.0.1:18180/v1"),
    ] + localEngines

    /// 语音服务的健康与模型状态（支持 ZONOS3-Small supervisor 的 `/health` + `/v1/models` + `/v1/unload`，以及 8179 等 OpenAI 兼容语音服务）。
    public struct VoiceStatus: Equatable, Sendable {
        public var ok: Bool
        public var loaded: Bool
        public var canUnload: Bool
        public var idleTimeoutSec: Int?
        public var vramGB: Double?
        public var sampleRate: Int?
        public var models: [String]
        public var voices: [String]
        public init(ok: Bool = false, loaded: Bool = false, canUnload: Bool = false, idleTimeoutSec: Int? = nil,
                    vramGB: Double? = nil, sampleRate: Int? = nil, models: [String] = [], voices: [String] = []) {
            self.ok = ok; self.loaded = loaded; self.canUnload = canUnload; self.idleTimeoutSec = idleTimeoutSec
            self.vramGB = vramGB; self.sampleRate = sampleRate; self.models = models; self.voices = voices
        }
    }

    /// 合并 `/health` 与 `/v1/models` 的回应，判断语音模型是否已加载、能否手动卸载、有哪些模型和推荐采样率。
    public static func parseVoice(health: Data?, modelsData: Data?) -> VoiceStatus? {
        let h = health.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let mObj = modelsData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let rows = mObj?["data"] as? [[String: Any]] ?? []
        var modelIds = rows.compactMap { $0["id"] as? String }
        guard h != nil || !modelIds.isEmpty else { return nil }
        let ok = (h?["ok"] as? Bool) ?? !modelIds.isEmpty
        let hasWorkerField = h?["worker_loaded"] != nil
        let loaded = (h?["worker_loaded"] as? Bool) ?? ok
        let idle = h?["idle_timeout_seconds"] as? Int
        let vram = (h?["vram_gb"] as? NSNumber)?.doubleValue
        let voices = (h?["available_voices"] as? [String]) ?? (h?["voices"] as? [String]) ?? []
        var rate = h?["rate"] as? Int
        if modelIds.isEmpty, ok {
            modelIds = [rate == 48_000 ? "voxcpm2" : "tts"]
        }
        if rate == nil, modelIds.contains(where: { $0.lowercased().contains("zonos") }) {
            rate = 44_100
        }
        return VoiceStatus(ok: ok, loaded: loaded, canUnload: hasWorkerField, idleTimeoutSec: idle,
                           vramGB: vram, sampleRate: rate, models: modelIds, voices: voices)
    }

    /// 语音服务的简要状态描述，例如 `"在内存里 · 闲 120 秒自动释放"` 或 `"6.0 GB · 常驻"`。
    public static func voiceLine(_ s: VoiceStatus) -> String {
        var parts: [String] = []
        if let v = s.vramGB, v > 0 { parts.append(String(format: "%.1f GB", v)) }
        if let r = s.sampleRate { parts.append("\(r) Hz") }
        if s.canUnload {
            parts.append(s.loaded ? L("在内存里") : L("休眠待命"))
            if let idle = s.idleTimeoutSec, idle > 0 { parts.append(L("闲 \(idle) 秒自动释放")) }
        } else if s.ok {
            parts.append(L("已就绪"))
        }
        return parts.joined(separator: " · ")
    }

    /// 用户填的地址 → 大脑能用的地址；填错或大脑不肯用的（没加密的外部地址）返回 nil。
    public static func address(_ typed: String) -> String? {
        var t = typed.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "http://" + t }
        if URLComponents(string: t)?.path.isEmpty == true { t += "/v1" }
        return KeyCheck.brainAllows(baseURL: t) ? t : nil
    }

    /// oMLX 的 `/v1/models/status`。
    public static func parseStatus(_ data: Data) -> Listing? {
        struct Row: Decodable {
            var id: String; var loaded: Bool?; var is_loading: Bool?; var estimated_size: Int64?
            var engine_type: String?; var is_helper: Bool?; var is_hidden: Bool?
        }
        struct File: Decodable { var models: [Row]; var final_ceiling: Int64?; var load_seconds_per_gb_estimate: Double?; var swaps: Bool?; var note: String? }
        guard let f = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        let items = f.models.filter { $0.is_helper != true && $0.is_hidden != true }.map {
            Item(id: $0.id, bytes: $0.estimated_size, loaded: $0.loaded == true, loading: $0.is_loading == true,
                 sees: $0.engine_type == nil || $0.engine_type == "vlm")
        }
        return Listing(items: sorted(items), ceiling: f.final_ceiling.flatMap { $0 > 0 ? $0 : nil }, canLoad: true,
                       secondsPerGB: f.load_seconds_per_gb_estimate, swaps: f.swaps == true, note: f.note)
    }

    /// 通用的 `/v1/models`。没说支持什么输入的当能看图。
    public static func parseModels(_ data: Data) -> Listing? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["data"] as? [[String: Any]] else { return nil }
        let items = rows.compactMap { r -> Item? in
            guard let id = r["id"] as? String else { return nil }
            let kinds = r["input_modalities"] as? [String] ?? (r["modalities"] as? [String: Any])?["input"] as? [String]
            let label = (r["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Item(id: id, label: (label?.isEmpty == false && label != id) ? label : nil, loaded: false, sees: kinds?.contains("image") ?? true)
        }
        return Listing(items: sorted(items))
    }

    /// 能看屏幕的在前，其余按名字。
    static func sorted(_ items: [Item]) -> [Item] {
        items.sorted { ($0.sees ? 0 : 1, $0.id.lowercased()) < ($1.sees ? 0 : 1, $1.id.lowercased()) }
    }

    /// 单独放得下吗（换模型时先把别的卸掉，所以只和总上限比）。
    public static func fits(_ item: Item, in listing: Listing) -> Bool {
        guard let b = item.bytes, let c = listing.ceiling else { return true }
        return b <= c
    }

    /// 加载 `id` 之前要先卸掉的：一次只放一个。
    public static func toUnload(for id: String, in listing: Listing) -> [String] {
        listing.swaps ? [] : listing.items.filter { $0.loaded && $0.id != id }.map(\.id)
    }

    /// "20.0 GB · 在内存里"
    public static func line(_ item: Item, in listing: Listing, needsVision: Bool = true) -> String {
        var parts: [String] = []
        if let label = item.label { parts.append(label) }
        if let b = item.bytes, b > 0 { parts.append(String(format: "%.1f GB", Double(b) / 1e9)) }
        if needsVision && !item.sees { parts.append(L("看不了屏幕，不能用")) }
        else if !listing.canLoad { parts.append(L("由服务自己加载")) }
        else if item.loading { parts.append(L("正在加载")) }
        else if item.loaded { parts.append(L("在内存里")) }
        else if !fits(item, in: listing) { parts.append(L("内存放不下")) }
        else { parts.append(L("没加载")) }
        return parts.joined(separator: " · ")
    }

    /// 加载大概要几秒；不知道就是 nil。
    public static func estimate(_ item: Item, in listing: Listing) -> Int? {
        guard let b = item.bytes, let s = listing.secondsPerGB, s > 0 else { return nil }
        return max(1, Int((Double(b) / 1e9 * s).rounded(.up)))
    }

    /// 加载失败时引擎回的话 → 人话。
    public static func failure(status: Int, body: Data?) -> String {
        let obj = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let err = obj?["error"] as? [String: Any]
        let detail = (obj?["detail"] as? String ?? err?["message"] as? String ?? "").prefix(200)
        let why: String
        switch status {
        case 401, 403: why = L("这处服务要密钥，现在还不支持")
        case 404: why = L("引擎里没有这个模型")
        case 409: why = L("引擎正忙，等一会儿再试")
        case 507: why = L("内存放不下")
        default: why = L("引擎报错 \(status)")
        }
        return detail.isEmpty ? why : why + Words.remark(detail)
    }
}
