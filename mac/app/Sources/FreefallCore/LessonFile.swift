import Foundation

/// 米洛学会的做法（本机定制）：大脑写进 `~/.freefall/lessons.json`（src/freefall/lessons.py），设置里从这里看和删。
public struct Lesson: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var at: Double

    public init(id: String, text: String, at: Double) {
        self.id = id
        self.text = text
        self.at = at
    }

    /// 第一行是名字，其余是步骤。
    public var title: String { String(text.split(separator: "\n", maxSplits: 1).first ?? "") }
    public var details: String { text.split(separator: "\n", maxSplits: 1).dropFirst().joined() }
}

public struct LessonFile: Sendable {
    struct Contents: Codable {
        var version = 1
        var lessons: [Lesson] = []
    }

    public let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("lessons.json") }

    public func load() -> [Lesson] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode(Contents.self, from: d))?.lessons ?? []
    }

    /// 和大脑用同一把锁，它正在写的时候等它写完。
    public func remove(_ id: String) throws {
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        let left = load().filter { $0.id != id }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try e.encode(Contents(lessons: left)).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
