import Foundation

/// 大脑和界面都会改的小文件（src/freefall/jsonfile.py）：用同一把锁，不认识的字段原样留着。
struct MiloFile: Sendable {
    let url: URL

    func read() -> [String: Any] {
        guard let d = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }

    func rows(_ key: String) -> [[String: Any]] { read()[key] as? [[String: Any]] ?? [] }

    func change(_ edit: (inout [String: Any]) -> Void) throws {
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        var d = read()
        edit(&d)
        try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .withoutEscapingSlashes]).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func change(_ key: String, id: String, _ edit: (inout [String: Any]) -> Bool) throws {
        try change { d in
            d[key] = (d[key] as? [[String: Any]] ?? []).compactMap { row in
                guard row["id"] as? String == id else { return row }
                var row = row
                return edit(&row) ? row : nil
            }
        }
    }
}

/// 长记忆（src/freefall/long_memory.py）：用户说过的事，和以前做过的事。
public struct LongMemoryFile: Sendable {
    public struct Fact: Equatable, Sendable, Identifiable { public var id: String, text: String, at: Double }

    let file: MiloFile
    public init(directory: URL) { file = MiloFile(url: directory.appendingPathComponent("long-memory.json")) }

    public func facts() -> [Fact] {
        file.rows("facts").compactMap { r in
            guard let id = r["id"] as? String, let text = r["text"] as? String else { return nil }
            return Fact(id: id, text: text, at: r["at"] as? Double ?? 0)
        }
    }

    public var past: Int { file.rows("past").count }
    public var bytes: Int { (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.size] as? Int) ?? 0 }
    public func remove(_ id: String) throws { try file.change("facts", id: id) { _ in false } }
    public func clear() throws {
        if FileManager.default.fileExists(atPath: file.url.path) { try FileManager.default.removeItem(at: file.url) }
    }
}

/// 自动化任务（src/freefall/automations.py）：到点自己做的事。
public struct Automation: Equatable, Sendable, Identifiable {
    public var id: String, title: String
    public var steps: [String] = []
    public var at: String?
    /// 周一是 0；空的是每天。
    public var days: [Int] = []
    public var every: Int?
    public var next: Date
    public var on = true, waiting = false, learned = false
    public var ok: Bool?
    public var result: String?
    public var runs = 0

    init?(_ r: [String: Any]) {
        guard let id = r["id"] as? String, let title = r["title"] as? String, let next = r["next"] as? Double else { return nil }
        (self.id, self.title, self.next) = (id, title, Date(timeIntervalSince1970: next))
        steps = r["steps"] as? [String] ?? []
        if steps.isEmpty, let said = r["say"] as? String { steps = [said] }
        (at, days, every) = (r["at"] as? String, r["days"] as? [Int] ?? [], r["every"] as? Int)
        (on, waiting, learned) = (r["on"] as? Bool ?? true, r["run"] as? Bool ?? false, r["lesson"] is String)
        (ok, result, runs) = (r["ok"] as? Bool, r["result"] as? String, r["runs"] as? Int ?? 0)
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Words.locale
        f.setLocalizedDateFormatFromTemplate("MMMdEEEHHmm")
        return f.string(from: d)
    }

    /// 什么时候做。
    public var when: String {
        if let every { return L("每 \(every) 分钟") }
        guard let at else { return L("只做一次") }
        guard !days.isEmpty else { return L("每天 \(at)") }
        let f = DateFormatter()
        f.locale = Words.locale
        let names = f.shortStandaloneWeekdaySymbols ?? []
        return days.filter { (0..<7).contains($0) && names.count == 7 }.map { names[($0 + 1) % 7] }.joined(separator: L("、")) + " " + at
    }

    /// 下次和上次。
    public var state: String {
        var out = [waiting ? L("马上就跑") : on ? L("下次 \(Self.stamp(next))") : L("停着")]
        if runs > 0 { out.append(L("做成过 \(runs) 次")) }
        if let result, !result.isEmpty { out.append(ok == true ? L("上次：\(result)") : L("上次没做成：\(result)")) }
        return out.joined(separator: " · ")
    }
}

public struct AutomationFile: Sendable {
    let file: MiloFile
    public init(directory: URL) { file = MiloFile(url: directory.appendingPathComponent("automations.json")) }

    public func load() -> [Automation] { file.rows("automations").compactMap(Automation.init) }
    /// 重新打开时，下次的时间由大脑重新算。
    public func set(_ id: String, on: Bool) throws {
        try file.change("automations", id: id) {
            $0["on"] = on
            if on { $0["renew"] = true }
            return true
        }
    }

    public func run(_ id: String) throws { try file.change("automations", id: id) { $0["run"] = true; return true } }
    public func remove(_ id: String) throws { try file.change("automations", id: id) { _ in false } }
}
