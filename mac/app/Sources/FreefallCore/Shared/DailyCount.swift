import Foundation

/// How many people use Milo each day. On a day the app is used it says so once, with three things and nothing else:
/// the kind of device ("mac" or "ios"), the app's version and its language. There is no id of any kind, so two days
/// cannot be linked to one person, and the server (server/ in the repository) only adds one to that day's number.
/// It can be turned off in Settings > 隐私, and debug builds never send it.
public enum DailyCount {
    public static let offKey = "dailyCountOff"
    static let dayKey = "dailyCountDay"

    static func body(platform: String, version: String, language: String) -> Data {
        Data(#"{"p":"\#(platform)","v":"\#(plain(version))","l":"\#(language)"}"#.utf8)
    }

    static func plain(_ version: String) -> String { String(version.prefix { $0.isNumber || $0 == "." }) }

    static func day(_ now: Date) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let d = c.dateComponents([.year, .month, .day], from: now)
        return "\(d.year!)-\(d.month!)-\(d.day!)"
    }

    /// The day to remember as told; nil when nothing was sent, so that the next use tries again.
    static func tell(today: String, told: String?, off: Bool, send: () async -> Bool) async -> String? {
        guard !off, told != today, await send() else { return nil }
        return today
    }

    /// The app is in use. Does nothing after the first time each day.
    public static func used(_ d: UserDefaults = .standard) {
        #if !DEBUG
        Task { @MainActor in
            guard !asking else { return }
            asking = true
            if let day = await tell(today: day(Date()), told: d.string(forKey: dayKey), off: d.bool(forKey: offKey), send: send) { d.set(day, forKey: dayKey) }
            asking = false
        }
        #endif
    }

    @MainActor private static var asking = false

    private static func send() async -> Bool {
        (200..<300).contains(await MiloServer.post(MiloServer.used(), body(platform: MiloServer.platform, version: MiloServer.version, language: Words.code)) ?? 0)
    }
}
