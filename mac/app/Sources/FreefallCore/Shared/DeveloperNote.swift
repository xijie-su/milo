import Foundation
import Observation

/// Milo's own two servers: people in mainland China reach the one in Beijing, everybody else the one in Tokyo.
/// Which one is told by the time zone of the device, so nothing has to be looked up. Both run server/ in the repository.
enum MiloServer {
    static func used(_ zone: String = TimeZone.current.identifier) -> URL { URL(string: china(zone) ? "https://81.70.243.47/milo/v1/used" : "https://milo.43-165-166-145.sslip.io/v1/used")! }
    static func note(_ zone: String = TimeZone.current.identifier) -> URL { URL(string: china(zone) ? "https://81.70.243.47/milo/v1/note" : "https://milo-note.43-165-166-145.sslip.io/v1/note")! }

    static func china(_ zone: String) -> Bool { ["Asia/Shanghai", "Asia/Urumqi", "Asia/Chongqing", "Asia/Chungking", "Asia/Harbin", "Asia/Kashgar", "PRC"].contains(zone) }

    #if os(iOS)
    static let platform = "ios"
    #else
    static let platform = "mac"
    #endif
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// The answer's status, nil when there was none.
    static func post(_ url: URL, _ body: Data) async -> Int? {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.httpBody = body
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Milo", forHTTPHeaderField: "User-Agent")  // not the system's own, which names the system version
        r.setValue(Words.code, forHTTPHeaderField: "Accept-Language")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return ((try? await session.data(for: r))?.1 as? HTTPURLResponse)?.statusCode
    }
}

/// A note to the developer, written in Settings. It goes straight to the project's server with the three words of
/// `DailyCount` and, if the writer wants an answer, a way to reach them. One a day.
@MainActor @Observable public final class DeveloperNote {
    public enum State: Equatable { case writing, sending, sent, tooMany, failed }
    public static let longest = 500, longestContact = 100

    public var text = "" { didSet { if let short = Self.cut(text, Self.longest) { text = short }; if state != .sending { state = .writing } } }
    public var contact = "" { didSet { if let short = Self.cut(contact, Self.longestContact) { contact = short } } }
    public private(set) var state = State.writing
    @ObservationIgnored private let kept: UserDefaults
    @ObservationIgnored private let post: (Data) async -> Int?
    static let dayKey = "developerNoteDay"

    public convenience init() { self.init(.standard) { await MiloServer.post(MiloServer.note(), $0) } }
    init(_ kept: UserDefaults, post: @escaping (Data) async -> Int?) { (self.kept, self.post) = (kept, post) }

    public var length: Int { text.unicodeScalars.count }
    public var ready: Bool { state != .sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The letters allowed, or nil when it is short enough.
    static func cut(_ s: String, _ most: Int) -> String? { s.unicodeScalars.count > most ? String(String.UnicodeScalarView(s.unicodeScalars.prefix(most))) : nil }

    static func day(_ now: Date) -> String {
        let d = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        return "\(d.year!)-\(d.month!)-\(d.day!)"
    }

    static func body(_ text: String, _ contact: String, platform: String = MiloServer.platform, version: String = MiloServer.version, language: String = Words.code) -> Data {
        let all = ["p": platform, "v": DailyCount.plain(version), "l": language, "t": text.trimmingCharacters(in: .whitespacesAndNewlines), "c": contact.trimmingCharacters(in: .whitespacesAndNewlines)]
        return (try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    public func send(now: Date = Date()) async {
        guard ready else { return }
        guard kept.string(forKey: Self.dayKey) != Self.day(now) else { state = .tooMany; return }
        state = .sending
        let answer = await post(Self.body(text, contact))
        switch answer ?? 0 {
        case 200..<300:
            kept.set(Self.day(now), forKey: Self.dayKey)
            text = ""
            state = .sent
        case 429: state = .tooMany
        default: state = .failed
        }
    }

    /// What to say under the box.
    public var said: String {
        switch state {
        case .sent: L("收到了，谢谢你。明天可以再写一条。")
        case .tooMany: L("今天已经写过了，明天再来。")
        case .failed: L("没发出去。检查一下网络，再点一次“发送”。")
        case .writing, .sending: L("直接送到开发者的服务器，一起带上的只有设备种类、版本号和界面语言。每天一条，最多 500 字。别写密码和病情。")
        }
    }
}
