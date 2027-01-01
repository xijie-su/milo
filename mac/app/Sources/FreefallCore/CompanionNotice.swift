import Foundation

/// What the companion says when something goes wrong, in two sizes: a plain
/// line that fits the 40-character overlay label, and the full reason for the
/// answer card. Pure, so every message is testable without a window.
public struct CompanionNotice: Equatable, Sendable {
    /// The overlay label's limit, in characters.
    public static let limit = 40

    /// At most `limit` characters, plain words, never cut mid-word.
    public let short: String
    /// Everything we know, for the answer card.
    public let full: String

    public init(short: String, full: String) {
        self.short = Self.fit(short)
        self.full = full
    }

    /// `text` on one line within `limit` characters: whole words, then "…".
    public static func fit(_ text: String, limit: Int = limit) -> String {
        let one = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard one.count > limit else { return one }
        var out = ""
        for word in one.split(separator: " ") {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > limit - 1 { break }
            out = next
        }
        if out.isEmpty { out = String(one.prefix(limit - 1)) }  // one long word
        while let last = out.last, ",;:-".contains(last) { out.removeLast() }
        return out + "…"
    }

    // MARK: - Errors from the brain (`error` events)

    /// A plain line for an `error` event. Short messages pass as they are;
    /// long ones get a plain summary by code, and the card keeps the message.
    public static func error(code: String, message: String) -> CompanionNotice {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if msg.count <= limit, !msg.isEmpty { return CompanionNotice(short: msg, full: withNextStep(msg, code: code)) }
        let lower = msg.lowercased()
        let short: String
        switch code {
        case "timeout":
            short = L("太久了，我先停下")
        case "stuck":
            short = L("卡在同一步，我先停下")
        case "max_turns":
            short = L("步数用完了，还没做完")
        case "unverified":
            short = L("做了，但没能确认做成")
        case "instant":
            short = L("这条命令没有执行")
        case "insert":
            short = L("插入没有执行")
        case "agent_acting":
            short = L("另一个助手正在操作")
        case "acting_lock":
            short = L("建不了操作锁")
        case "audio", "audio_busy", "audio_empty":
            short = L("刚才没听清")
        case "capture_start":
            short = L("屏幕截图停了")
        default:
            short = modelProblem(lower)?.short ?? L("没做成")
        }
        return CompanionNotice(short: short, full: withNextStep(msg.isEmpty ? short : msg, code: code))
    }

    /// The next step for each model failure, in the words the brain uses
    /// (providers/base.py `next_step`).
    static let keyStep = L("请在「设置 > 模型」里重新填密钥。")
    static let quotaStep = L("等一分钟再试，或换一个模型。")
    static let slowStep = L("请重试，或选择更快的模型。")
    static let networkStep = L("检查一下网络或代理，再试一次。")

    static func modelProblem(_ lower: String) -> (short: String, step: String)? {
        if lower.contains("401") || lower.contains("403") || lower.contains("api key") || lower.contains("unauthorized") {
            return (L("模型不认这个密钥"), keyStep)
        } else if lower.contains("429") || lower.contains("quota") || lower.contains("rate limit") {
            return (L("模型正忙，或额度用完了"), quotaStep)
        } else if lower.contains("timed out") || lower.contains("took longer") || lower.contains("timeout") {
            return (L("模型太久没回话"), slowStep)
        } else if lower.contains("connect") || lower.contains("network") || lower.contains("offline") {
            return (L("连不上模型"), networkStep)
        } else if lower.contains("http 50") || lower.contains("generation failed") || lower.contains("cuda") {
            return (L("模型暂时用不了，它那边出错了"), quotaStep)
        }
        return nil
    }

    /// The card says what to do next for a model failure, unless the brain
    /// already did (it leads its message with the step).
    static func withNextStep(_ full: String, code: String) -> String {
        let named = ["timeout", "stuck", "max_turns", "unverified", "instant", "insert", "agent_acting", "acting_lock",
                     "audio", "audio_busy", "audio_empty", "capture_start"]
        guard !named.contains(code), let step = modelProblem(full.lowercased())?.step else { return full }
        let known = [keyStep, quotaStep, slowStep, networkStep, "Re-enter the key", "Wait a minute", "Try again in a minute",
                     L("一分钟后再试"), "Check your connection"]
        if known.contains(where: { full.contains($0) }) { return full }
        return full + (full.hasSuffix(".") || full.hasSuffix("。") ? " " : Words.stop) + step
    }

    // MARK: - The connection to the brain

    /// Lost the connection; Freefall is trying again by itself.
    public static func reconnecting(reason: String, attempt: Int, of total: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: L("和大脑断开了，正在重连"),
            full: L("米洛和大脑断开了") + (why.isEmpty ? "" : "（\(why)）")
                + L("，正在自己重连（第 \(attempt) 次，共 \(total) 次）。连上之前什么都不会执行。"))
    }

    /// Back after a lost connection.
    public static let reconnected = CompanionNotice(
        short: L("又连上了"),
        full: L("米洛又连上大脑了。断开时正在做的事已经停下，要继续请再说一遍。"))

    /// Every try 失败：the user decides what next.
    public static func gaveUp(reason: String, tries: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: L("连不上大脑"),
            full: L("试了 \(tries) 次都没连上大脑") + (why.isEmpty ? "" : "（\(why)）")
                + L("。看看「设置 > 模型 > 大脑」，或者再说一遍让它重试。"))
    }

    // MARK: - Live

    /// Live was refused because the voice stays on this Mac. Names what keeps
    /// Live off: the speech `model` picked, the "语音留在本机"
    /// switch (`whisperServer`), or, with neither set in the app, the
    /// connected brain's own choice. Both settings are named when both are
    /// on: changing only one would leave Live refused. What to do comes
    /// first, because the bubble cuts long text. For a setting it never says
    /// the voice stays here: a brain someone else started can ignore it.
    public static func liveRefused(model: LocalSpeechModel?, whisperServer: Bool) -> CompanionNotice {
        let why = L("实时模式要把你的声音传给它的模型。")
        if let model {
            return CompanionNotice(
                short: L("用着 \(model.name)：实时模式已关闭"),
                full: (whisperServer
                    ? L("要使用实时模式，请在「设置 > 语音」中把语音识别改为云端，并关闭「语音留在本机」。")
                    : L("要使用实时模式，请在「设置 > 语音 > 语音识别」中选择云端，而不是 \(model.name)。")) + why)
        }
        if whisperServer {
            return CompanionNotice(
                short: L("语音留在本机：实时模式已关闭"),
                full: L("要使用实时模式，请在「设置 > 语音」中关闭「语音留在本机」。") + why)
        }
        return CompanionNotice(
            short: L("大脑把语音留在本机：实时模式已关闭"),
            full: L("要用实时模式，启动大脑时用云端 --stt，或在 ~/.config/freefall/config.toml 里设 stt。"
                + "如果刚改过「设置 > 语音」，过一会儿再试。"))
    }
}

/// When to try the brain again after the connection drops: a few quick tries
/// that back off, then stop and say so. Pure, so the schedule is testable.
public struct ReconnectPolicy: Equatable, Sendable {
    public let delays: [Double]

    public init(delays: [Double] = [0.5, 1, 2, 4, 8]) { self.delays = delays }

    public var tries: Int { delays.count }

    /// Seconds before try `attempt` (1-based), or nil when every try is used.
    public func delay(before attempt: Int) -> Double? {
        attempt >= 1 && attempt <= delays.count ? delays[attempt - 1] : nil
    }
}
