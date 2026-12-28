import SwiftUI

/// 排练：带着启动参数开，自动说一句或停在某一页，好截图检查。正式版里什么都不做。
@MainActor enum Rehearsal {
    static var page: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "show")
        #else
        nil
        #endif
    }

    /// 不出声。
    static var silent: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "silent")
        #else
        false
        #endif
    }

    #if DEBUG
    private static var used = 0
    /// 拿录好的声音当话筒（16k 单声道 wav，逗号隔开几段）；说完了就一直安静。
    static func sound() -> [Int16]? {
        guard let list = UserDefaults.standard.string(forKey: "hear")?.split(separator: ",") else { return nil }
        used += 1
        guard used <= list.count, let d = try? Data(contentsOf: URL(fileURLWithPath: String(list[used - 1]))) else { return Array(repeating: 0, count: 16_000 * 600) }
        let x = d.dropFirst(44)
        return x.withUnsafeBytes { p in (0..<p.count / 2).map { p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self) } } + Array(repeating: 0, count: 16_000 * 20)
    }
    #endif

    static func start(_ m: Milo) {
        #if DEBUG
        let d = UserDefaults.standard
        if let who = d.string(forKey: "who").flatMap(Secretary.init) { m.settings.secretary = who }
        if let l = d.string(forKey: "light").flatMap(Settings.Look.init) { m.settings.look = l }
        if let t = d.string(forKey: "say") { m.send(t) }
        if d.bool(forKey: "talk") { m.startTalking() }
        #endif
    }
}
