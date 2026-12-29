#if canImport(FreefallCore)
import FreefallCore
#endif
import SwiftUI

/// 一个模型一天用掉的。
public struct Use: Codable, Equatable, Sendable {
    public var input = 0, output = 0, requests = 0
    /// 干什么用的：没写就是看屏幕、动手的那个，"expert" 是军师，"voice" 是声音。
    public var role: String?
    /// 毫秒的总和：等到第一个字（第一声）、等到全部完成；`timed` 是计过时的次数。旧账本里没有。
    public var first: Int?, took: Int?, timed: Int?
    public var total: Int { input + output }
    public init() {}
    static func + (a: Use, b: Use) -> Use {
        func sum(_ x: Int?, _ y: Int?) -> Int? { x == nil && y == nil ? nil : (x ?? 0) + (y ?? 0) }
        var c = a
        (c.input, c.output, c.requests) = (a.input + b.input, a.output + b.output, a.requests + b.requests)
        c.role = a.role ?? b.role
        (c.first, c.took, c.timed) = (sum(a.first, b.first), sum(a.took, b.took), sum(a.timed, b.timed))
        return c
    }

    /// 平均多少秒：声音算到第一声，其他算到做完一次。
    var seconds: Double? {
        guard let n = timed, n > 0, let ms = role == "voice" ? first : took else { return nil }
        return Double(ms) / Double(n) / 1000
    }
}

/// 一个助手，几个模型：各管什么。
enum ModelRole: String, CaseIterable {
    case hands, expert, voice
    static func of(_ name: String, _ u: Use) -> ModelRole { ModelRole(rawValue: u.role ?? "") ?? (name == "expert" ? .expert : .hands) }
    var name: String { [.hands: L("看屏幕、动手"), .expert: L("军师"), .voice: L("声音")][self]! }
    var icon: String { [.hands: "cursorarrow.rays", .expert: "lightbulb.fill", .voice: "waveform"][self]! }
    var color: Color { [.hands: Theme.Palette.canopy, .expert: Theme.Palette.gold, .voice: Color.dynamic(0x5B7FB8, 0x86A7DA)][self]! }
}

/// token 账本：日期（yyyy-MM-dd）→ 模型 → 用量。电脑上由大脑写在 `~/.freefall/usage.json`，手机自己记，格式一样。
public struct TokenBook: Codable, Equatable, Sendable {
    public var days: [String: [String: Use]] = [:]
    public init() {}
    public init(from d: Decoder) throws { days = try d.singleValueContainer().decode([String: [String: Use]].self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(days) }

    public static func read(_ url: URL) -> TokenBook { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(TokenBook.self, from: $0) } ?? TokenBook() }

    static func stamp(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func back(_ n: Int, from now: Date) -> Date { Calendar.current.date(byAdding: .day, value: -n, to: now) ?? now }

    public mutating func add(_ model: String, input: Int, output: Int, role: String? = nil, first: TimeInterval = 0, took: TimeInterval = 0, at now: Date = Date()) {
        var u = Use()
        (u.input, u.output, u.requests, u.role) = (input, output, 1, role)
        if took > 0 { (u.first, u.took, u.timed) = (Int((first * 1000).rounded()), Int((took * 1000).rounded()), 1) }
        days[Self.stamp(now), default: [:]][model, default: Use()] = (days[Self.stamp(now)]?[model] ?? Use()) + u
        let old = Self.stamp(Self.back(400, from: now))
        days = days.filter { $0.key >= old }
    }

    /// 最近 n 天，今天在最后。
    public func last(_ n: Int, now: Date = Date()) -> [TokenDay] {
        (0..<n).reversed().map { b in
            let d = Self.back(b, from: now), u = (days[Self.stamp(d)] ?? [:]).values.reduce(Use(), +)
            return TokenDay(day: d, input: u.input, output: u.output, requests: u.requests)
        }
    }

    /// 声音是界面自己念的，不经过大脑，由这里记进同一本账；和大脑用同一把锁（usage.json.lock）。
    public static func write(in folder: URL, _ change: (inout TokenBook) -> Void) {
        let file = folder.appendingPathComponent("usage.json"), fd = open(file.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { return }
        var book = read(file)
        change(&book)
        guard let d = try? JSONEncoder().encode(book) else { return }
        try? d.write(to: file, options: .atomic)
        chmod(file.path, 0o600)
    }

    /// 账本放哪；界面启动时说一声，没说就不记（测试、出图）。
    nonisolated(unsafe) public static var folder: URL?
    public static func countVoice(_ model: String, _ input: Int, _ output: Int, _ first: TimeInterval, _ took: TimeInterval) {
        guard let folder, input + output > 0 else { return }
        write(in: folder) { $0.add(model, input: input, output: output, role: "voice", first: first, took: took) }
    }

    /// 最近 n 天按用处合起来。
    func roles(_ n: Int, now: Date = Date()) -> [(role: ModelRole, use: Use)] {
        var sum: [ModelRole: Use] = [:]
        for m in models(n, now: now) { let r = ModelRole.of(m.name, m.use); sum[r] = (sum[r] ?? Use()) + m.use }
        return ModelRole.allCases.compactMap { r in sum[r].map { (r, $0) } }
    }

    /// 最近 n 天各个模型用了多少，多的在前。
    public func models(_ n: Int, now: Date = Date()) -> [(name: String, use: Use)] {
        let from = Self.stamp(Self.back(n - 1, from: now))
        var sum: [String: Use] = [:]
        for (day, m) in days where day >= from { for (k, u) in m { sum[k] = (sum[k] ?? Use()) + u } }
        return sum.map { ($0.key, $0.value) }.sorted { ($0.use.total, $1.name) > ($1.use.total, $0.name) }
    }
}

/// 一天用了多少 token。
public struct TokenDay: Identifiable, Equatable, Sendable {
    public let day: Date
    public var input: Int, output: Int, requests: Int
    public var id: Date { day }
    public var total: Int { input + output }
    public init(day: Date, input: Int = 0, output: Int = 0, requests: Int = 0) { (self.day, self.input, self.output, self.requests) = (day, input, output, requests) }
}

public enum TokenText {
    /// 812、3.4 万、1.2 亿。
    public static func short(_ n: Int) -> String {
        func cut(_ v: Double) -> String { v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "") }
        if n < 10_000 { return "\(n)" }
        guard ["zh", "ja", "ko"].contains(Words.code) else {  // 34K, 1.2M
            return n < 1_000_000 ? cut(Double(n) / 1e3) + "K" : n < 1_000_000_000 ? cut(Double(n) / 1e6) + "M" : cut(Double(n) / 1e9) + "B"
        }
        if n < 99_995_000 { return cut(Double(n) / 1e4) + L(" 万") }
        return cut(Double(n) / 1e8) + L(" 亿")
    }

    /// 1,234,567：一个一个跳得出来。
    public static func full(_ n: Int) -> String { n.formatted(.number.grouping(.automatic).locale(Words.locale)) }

    public static func day(_ d: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(d, inSameDayAs: now) { return L("今天") }
        var c = Calendar(identifier: .gregorian)
        c.locale = Words.locale
        let names = Words.chinese ? c.veryShortStandaloneWeekdaySymbols : c.shortStandaloneWeekdaySymbols
        return names[Calendar.current.component(.weekday, from: d) - 1]
    }
}

/// 最近七天的 token：下半截读进去的，上半截写出来的。
public struct TokenBars: View {
    let days: [TokenDay]
    var height: CGFloat
    public init(_ days: [TokenDay], height: CGFloat = 120) { (self.days, self.height) = (days, height) }

    public var body: some View {
        let most = max(1, days.map(\.total).max() ?? 1)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(days) { d in
                let today = Calendar.current.isDateInToday(d.day)
                VStack(spacing: 6) {
                    Text(d.total > 0 ? TokenText.short(d.total) : " ").font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(today ? Theme.Palette.ink : Theme.Palette.ink3).lineLimit(1).minimumScaleFactor(0.6)
                    VStack(spacing: 2) {
                        let inH = height * CGFloat(d.input) / CGFloat(most), outH = height * CGFloat(d.output) / CGFloat(most)
                        if d.output > 0 { UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 6).fill(Theme.Palette.gold).frame(height: max(3, outH)) }
                        if d.input > 0 { UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 2).fill(today ? Theme.Palette.canopy : Theme.Palette.canopy.opacity(0.45)).frame(height: max(3, inH)) }
                        if d.total == 0 { Capsule().fill(Theme.Palette.hairlineStrong).frame(height: 3) }
                    }
                    .frame(maxWidth: 34)
                    Text(TokenText.day(d.day)).font(.system(size: 11, weight: today ? .semibold : .regular)).foregroundStyle(today ? Theme.Palette.ink : Theme.Palette.ink2)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(TokenText.day(d.day))，读入 \(d.input)，写出 \(d.output)"))
            }
        }
        .frame(height: height + 40, alignment: .bottom)
    }
}

/// 各司其职的几个模型，用掉的 token 各占多少。
struct RoleBar: View {
    let roles: [(role: ModelRole, use: Use)]
    init(_ roles: [(role: ModelRole, use: Use)]) { self.roles = roles }

    var body: some View {
        let all = max(1, roles.reduce(0) { $0 + $1.use.total })
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(roles, id: \.role) { r in
                        RoundedRectangle(cornerRadius: 3).fill(r.role.color).frame(width: max(4, (g.size.width - 8) * CGFloat(r.use.total) / CGFloat(all)))
                    }
                }
            }
            .frame(height: 10)
            HStack(spacing: 0) {
                ForEach(roles, id: \.role) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle().fill(r.role.color).frame(width: 8, height: 8)
                            Text(r.role.name).font(.system(size: 12.5)).foregroundStyle(Theme.Palette.ink2)
                        }
                        Text(TokenText.short(r.use.total)).font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(Theme.Palette.ink).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.bottom, 4)
    }
}

/// 用量页：今天、最近七天、各个模型。电脑和手机共用。
public struct TokenPanel: View {
    let book: TokenBook
    @State private var span = 7
    public init(_ book: TokenBook) { self.book = book }

    private typealias P = Theme.Palette

    public var body: some View {
        let week = book.last(7), today = week.last ?? TokenDay(day: Date()), models = book.models(span), roles = book.roles(span)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                title(L("今天"))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(TokenText.full(today.total)).font(.system(size: 48, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(P.ink)
                        .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText()).animation(.default, value: today.total)
                    Text("token").font(.system(size: 17, weight: .semibold)).foregroundStyle(P.ink2)
                }
                HStack(spacing: 0) {
                    part(L("读入"), TokenText.short(today.input), P.canopy)
                    part(L("写出"), TokenText.short(today.output), P.gold)
                    part(L("问了"), L("\(today.requests) 次"), nil)
                }
            }
            .card(20)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    title(L("最近 7 天"))
                    Spacer()
                    Text(L("共 \(TokenText.short(week.reduce(0) { $0 + $1.total }))")).font(.system(size: 13, weight: .medium)).foregroundStyle(P.ink2).monospacedDigit()
                }
                TokenBars(week, height: 130)
            }
            .card(20)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    title(L("各个模型"))
                    Spacer()
                    Picker("", selection: $span) { Text(L("7 天")).tag(7); Text(L("30 天")).tag(30); Text(L("一年")).tag(365) }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
                }
                if models.isEmpty { Text(L("还没有用过。")).font(.system(size: 14)).foregroundStyle(P.ink2) }
                if roles.count > 1 { RoleBar(roles) }
                ForEach(models, id: \.name) { m in
                    let role = ModelRole.of(m.name, m.use)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Label(role.name, systemImage: role.icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(role.color)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(role.color.opacity(0.13), in: Capsule()).fixedSize()
                            Text(m.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(P.ink).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(TokenText.short(m.use.total)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(P.ink).monospacedDigit()
                        }
                        GeometryReader { g in
                            Capsule().fill(P.surfaceSunken).overlay(alignment: .leading) {
                                Capsule().fill(role.color).frame(width: max(6, g.size.width * CGFloat(m.use.total) / CGFloat(max(1, models[0].use.total))))
                            }
                        }
                        .frame(height: 6)
                        HStack(spacing: 0) {
                            Text(L("读入 \(TokenText.short(m.use.input)) · 写出 \(TokenText.short(m.use.output)) · \(m.use.requests) 次"))
                            Spacer(minLength: 8)
                            if let s = m.use.seconds {
                                let t = String(format: s < 10 ? "%.1f" : "%.0f", s)
                                Text(role == .voice ? L("平均 \(t) 秒出声") : L("平均 \(t) 秒一次")).fontWeight(.medium)
                            }
                        }
                        .font(.system(size: 12.5)).foregroundStyle(P.ink2).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card(20)
        }
    }

    private func title(_ t: String) -> some View { Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.ink2) }

    private func part(_ name: String, _ value: String, _ dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(name).font(.system(size: 13)).foregroundStyle(P.ink2)
            }
            Text(value).font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(P.ink).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
