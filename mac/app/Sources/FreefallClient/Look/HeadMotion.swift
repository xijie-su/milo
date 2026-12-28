import Foundation

/// 米洛这会儿的心情，决定表情和神态。
public enum HeadMood: String, CaseIterable, Sendable {
    case idle, listening, thinking, working, asking, done, error, asleep

    public init(_ s: BuddyState) {
        switch s {
        case .idle: self = .idle
        case .listening: self = .listening
        case .thinking: self = .thinking
        case .working: self = .working
        case .waiting: self = .asking
        case .paused: self = .asleep
        case .error: self = .error
        case .done: self = .done
        }
    }
}

/// 让头活起来：心情变成表情，声音变成口型，再加眨眼、点头、眼神。手机版 `HeadMotion.kt` 是同一套。
/// 每个量都是一根弹簧，朝目标去，不会突然跳。
public final class HeadMotion {
    public var mood = HeadMood.idle { didSet { if mood != oldValue { since = nil } } }
    public var speaking = false
    /// 想让它看哪儿：-1…1，右、下为正。
    public var look = SIMD2<Double>(0, 0)
    /// 说的话高兴还是抱歉：-1…1。
    public var tone = 0.0
    public var mouth: (Date) -> MouthShape? = { MouthTrack.shared.at($0) }
    /// 系统设了“减弱动态效果”：只留口型、眨眼和表情。
    public var calm = false

    /// 依次是七种表情、左右转、点头、歪头、眼珠左右、上下。
    private static let speed: [Double] = [30, 30, 30, 7, 9, 7, 60, 5, 6, 4.5, 20, 20]
    private var x = [Double](repeating: 0, count: 12), v = [Double](repeating: 0, count: 12), goal = [Double](repeating: 0, count: 12)
    private var last: Date?, since: Date?
    private var blinkAt = Date.distantPast, blinkFrom: Date?, again = false
    private var glanceAt = Date.distantPast, glanceEnd = Date.distantPast, glance = SIMD2<Double>(0, 0)
    private var dart = SIMD2<Double>(0, 0), dartAt = Date.distantPast
    private var energy = 0.0

    public init() {}

    /// 下一次非动不可的时刻；在那之前没有别的事就不用画。
    public var wake: Date { mood == .asleep ? .distantFuture : min(blinkAt, calm ? .distantFuture : glanceAt) }
    /// 全都停稳了。
    public private(set) var resting = false

    public func step(_ now: Date) -> HeadPose {
        let dt = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 0))
        last = now
        if since == nil { since = now }
        let t = now.timeIntervalSinceReferenceDate, age = now.timeIntervalSince(since ?? now)
        var g = [Double](repeating: 0, count: 12)

        switch mood {
        case .idle: g[3] = 0.1
        case .listening: (g[3], g[4], g[8], g[9]) = (0.16, 0.1, 2, 3.5)
        case .thinking: (g[5], g[7], g[8], g[9], g[10], g[11]) = (0.2, -7, -2, -2.5, -11, -9)
        case .working: (g[5], g[8], g[11]) = (0.06, 2, 3)
        case .asking: (g[3], g[4], g[8], g[9]) = (0.14, 0.34, 1.5, 4)
        case .done: (g[3], g[8]) = (0.8, age < 0.22 ? 9 : age < 0.5 ? -1 : 0)
        case .error: (g[5], g[8], g[9]) = (0.75, 5, -2)
        case .asleep: (g[6], g[8]) = (1, 5)
        }

        // 说话：口型跟声音走；没有声音数据（系统自带的嗓子）就按说话的快慢编一个。
        var m = MouthShape.shut
        if speaking {
            m = mouth(now.addingTimeInterval(0.03)) ?? Self.babble(t)
            energy += ((m.a + 0.6 * m.o + 0.5 * m.e) - energy) * min(1, dt * 8)
            g[3] = g[3] * 0.6 + max(0, 0.16 + 0.45 * tone)
            g[5] = g[5] * 0.6 + max(0, -0.6 * tone)
            g[4] += 0.16 * max(0, energy - 0.3)
            if !calm {
                g[7] += 3.4 * sin(t * 0.9) + 1.6 * sin(t * 2.17 + 1)
                g[8] += 5 * (energy - 0.28) + 1.2 * sin(t * 1.43)
                g[9] += 1.8 * sin(t * 0.71 + 2)
            }
            // 笑着也能把“喔”“鱼”说圆
            g[3] *= 1 - 0.6 * min(1, m.o)
        } else {
            energy = 0
        }
        (g[0], g[1], g[2]) = (m.a, m.o, m.e)

        if mood != .asleep, !calm {
            // 眼睛先看过去，头再跟一点
            g[10] += 15 * look.x
            g[11] += 8 * look.y
            g[7] += 7 * look.x
            g[8] += 4 * look.y
            // 闲着偶尔瞟一眼别处
            if glanceAt == .distantPast { glanceAt = now.addingTimeInterval(.random(in: 3...7)) }
            if now >= glanceAt {
                glance = SIMD2(.random(in: -1...1), .random(in: -0.6...0.5))
                glanceEnd = now.addingTimeInterval(.random(in: 0.9...1.8))
                glanceAt = now.addingTimeInterval(.random(in: 6...12))
            }
            if now < glanceEnd, mood == .idle, !speaking { (g[10], g[7], g[8]) = (g[10] + 9 * glance.x, g[7] + 4 * glance.x, g[8] + 3 * glance.y) }
            // 说话、听话时眼珠有小小的跳动，不会直勾勾的
            if speaking || mood == .listening || mood == .thinking {
                if now >= dartAt {
                    dart = SIMD2(.random(in: -2.6...2.6), .random(in: -1.4...1.4))
                    dartAt = now.addingTimeInterval(.random(in: 0.7...2.2))
                }
                g[10] += dart.x
                g[11] += dart.y
            }
        }

        // 眨眼：合得快、睁得慢，偶尔连眨两下
        if blinkAt == .distantPast { blinkAt = now.addingTimeInterval(.random(in: 1...3)) }
        if mood != .asleep, now >= blinkAt {
            blinkFrom = now
            again.toggle()
            blinkAt = now.addingTimeInterval(again && Double.random(in: 0...1) < 0.2 ? 0.34 : .random(in: 2.4...6))
        }
        if let b = blinkFrom {
            let a = now.timeIntervalSince(b)
            if a < 0.11 { g[6] = 1 } else if a > 0.4 { blinkFrom = nil }
        }

        goal = g
        var still = true
        for i in x.indices {
            // 眼皮抬起来比合上慢
            let w = i == 6 && g[6] < x[6] ? 24 : Self.speed[i]
            var left = dt
            while left > 1e-6 {  // 小步走，弹簧硬也不会抖
                let h = min(left, 0.006)
                v[i] += (w * w * (g[i] - x[i]) - 2 * w * v[i]) * h
                x[i] += v[i] * h
                left -= h
            }
            if abs(v[i]) > (i < 7 ? 0.004 : 0.05) || abs(g[i] - x[i]) > (i < 7 ? 0.003 : 0.04) { still = false }
        }
        resting = still && !speaking && blinkFrom == nil && now >= glanceEnd

        var p = HeadPose()
        (p.a, p.o, p.e, p.smile, p.surprise, p.worry, p.blink) = (x[0], x[1], x[2], x[3], x[4], x[5], x[6])
        (p.yaw, p.pitch, p.roll) = (min(17, max(-17, x[7])), min(12, max(-12, x[8])), x[9])
        (p.gazeX, p.gazeY) = (min(20, max(-20, x[10])), min(11, max(-11, x[11])))
        return p
    }

    /// 没有声音数据时编的口型：一秒四五个字，一字一个样，字间合一合。
    static func babble(_ t: Double) -> MouthShape {
        let beat = t * 4.6, k = Int(beat.rounded(.down)), f = beat - Double(k)
        var h = UInt64(truncatingIfNeeded: k) &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 29
        let r = Double(h % 1000) / 1000, g = sin(.pi * f) * (0.55 + 0.45 * Double((h / 1000) % 100) / 100)
        let s: MouthShape = r < 0.4 ? .init(a: 0.7, e: 0.1) : r < 0.62 ? .init(a: 0.1, o: 0.8) : r < 0.85 ? .init(a: 0.12, e: 0.65) : .init(a: 0.35, o: 0.2, e: 0.2)
        return MouthShape(a: s.a * g, o: s.o * g, e: s.e * g)
    }

    /// 这句话该笑着说还是抱歉地说。
    public static func tone(of text: String) -> Double {
        func has(_ w: [String]) -> Bool { w.contains { text.localizedCaseInsensitiveContains($0) } }
        if has(["抱歉", "对不起", "失败", "没成功", "没找到", "找不到", "打不开", "出错", "不行", "没能", "sorry", "failed", "couldn't", "can't", "ごめん", "申し訳", "すみません", "できません", "失敗", "죄송", "미안", "못했", "실패", "lo siento", "no pude", "no he podido", "falló", "désolé", "je n'ai pas pu", "échec", "tut mir leid", "leider", "konnte nicht", "fehlgeschlagen", "извини", "к сожалению", "не удалось", "не смог"]) { return -0.8 }
        if has(["好了", "完成", "搞定", "成功", "你好", "早上好", "晚上好", "谢谢", "不客气", "恭喜", "太好", "哈哈", "！", "done", "great", "hello", "good morning", "thank", "できました", "完了", "こんにちは", "ありがとう", "おはよう", "됐어요", "했어요", "안녕", "고마", "listo", "hecho", "hola", "gracias", "buenos días", "c'est fait", "bonjour", "merci", "parfait", "fertig", "erledigt", "hallo", "danke", "guten morgen", "готово", "сделано", "привет", "спасибо"]) { return 0.8 }
        return 0.1
    }
}
