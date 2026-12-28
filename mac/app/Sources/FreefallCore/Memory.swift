import Foundation

/// A small local memory of the user's recent tasks and stated preferences.
///
/// Stored only in `~/.freefall/memory.json` (folder 0700, file 0600). It
/// leaves the Mac only inside the planner prompt sent to the model the user
/// chose (`memory.set`, PROTOCOL.md). Viewable and clearable in Settings.
public final class MemoryStore {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var text: String
        public var at: Date
        public var id: String { "\(at.timeIntervalSince1970)|\(text)" }
        public init(text: String, at: Date) {
            self.text = text
            self.at = at
        }
    }

    public struct Contents: Codable, Equatable, Sendable {
        public var version = 1
        public var tasks: [Entry] = []
        public var preferences: [Entry] = []
        public init() {}
        public var isEmpty: Bool { tasks.isEmpty && preferences.isEmpty }
    }

    public static let maxTasks = 12
    public static let maxPreferences = 12
    public static let maxEntryChars = 200
    public static let maxContextChars = 1_500

    public let directory: URL
    public var url: URL { directory.appendingPathComponent("memory.json") }
    public private(set) var contents = Contents()

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".freefall")
    }

    public init(directory: URL = MemoryStore.defaultDirectory) {
        self.directory = directory
        contents = load()
    }

    public func load() -> Contents {
        guard let d = try? Data(contentsOf: url) else { return Contents() }
        return (try? JSONDecoder.memory.decode(Contents.self, from: d)) ?? Contents()
    }

    /// Record a task the user asked for, plus the preference it states, if any.
    public func record(task: String, at now: Date = Date()) {
        guard let t = Self.clean(task) else { return }
        contents.tasks.removeAll { $0.text.caseInsensitiveCompare(t) == .orderedSame }
        contents.tasks.insert(Entry(text: t, at: now), at: 0)
        contents.tasks = Array(contents.tasks.prefix(Self.maxTasks))
        if let p = Self.statedPreference(in: task).flatMap(Self.clean) {
            contents.preferences.removeAll { $0.text.caseInsensitiveCompare(p) == .orderedSame }
            contents.preferences.insert(Entry(text: p, at: now), at: 0)
            contents.preferences = Array(contents.preferences.prefix(Self.maxPreferences))
        }
        try? save()
    }

    /// 删掉一条（设置里点的）。
    public func remove(_ e: Entry) {
        // 按内容比：存盘的时间只到秒，跟内存里的对不上。说出这条偏好的那句话也一起删，不然它还会照着做。
        contents.tasks.removeAll { $0.text == e.text || Self.statedPreference(in: $0.text).flatMap(Self.clean) == e.text }
        contents.preferences.removeAll { $0.text == e.text }
        try? save()
    }

    public func clear() throws {
        contents = Contents()
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    /// Write with 0600 in a 0700 folder; refuses a folder another user owns or can write.
    public func save() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let attrs = try fm.attributesOfItem(atPath: directory.path)
        let owner = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value
        let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        guard owner == getuid(), mode & 0o022 == 0 else { throw MemoryError.folderNotPrivate }
        let data = try JSONEncoder.memory.encode(contents)
        let tmp = directory.appendingPathComponent(".memory.json.tmp")
        try? fm.removeItem(at: tmp)
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw MemoryError.writeFailed
        }
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: url)
        }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// The short context the planner gets ("" when empty).
    public func context() -> String { Self.context(contents) }

    public static func context(_ c: Contents) -> String {
        guard !c.isEmpty else { return "" }
        var lines: [String] = []
        if !c.preferences.isEmpty { lines.append("Stated preferences: " + c.preferences.map(\.text).joined(separator: " | ")) }
        if !c.tasks.isEmpty { lines.append("Recent tasks (newest first): " + c.tasks.map(\.text).joined(separator: " | ")) }
        return lines.joined(separator: "\n").prefixScalars(maxContextChars)  // well under WireLimits.memoryChars
    }

    /// "Remember that I use Arc", "I prefer dark mode", "always reply in French".
    public static func statedPreference(in text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()
        for p in ["remember that ", "remember: ", "remember "] where lower.hasPrefix(p) {
            return String(t.dropFirst(p.count))
        }
        if let said = otherPreference(in: t) { return said }
        for p in ["i prefer ", "i always ", "i never ", "i like ", "i use ", "call me ", "always ", "never ", "my name is "]
        where lower.hasPrefix(p) {
            return t
        }
        return chinesePreference(in: t)
    }

    /// “记住……”和“我一般……”“以后……”，日韩西法德俄各自的说法。前一种只存后半句，后一种整句存。
    private static let told: [(keep: String, whole: String)] = [
        ("^(?:覚えておいて|覚えて)(?:ください|ね)?[、。:：\\s]*|(?:って|と|を)?(?:覚えておいて|覚えて)(?:ください|ね)?[。!！]*$", "^(?:これから|今後|次から)(?:は|も)?|^私は(?:いつも|普段)|^(?:いつも|普段)は?|と呼んで(?:ください|ね)?[。!！]*$"),
        ("^(?:기억해\\s?(?:줘|둬|주세요|두세요)?)[,.:\\s]+|(?:라고|다고|고|을|를)?\\s?기억해\\s?(?:줘|둬|주세요|두세요)?[.!]*$", "^(?:앞으로|다음부터|이제부터)|^(?:나는|난|저는|전)\\s(?:보통|항상|늘)|(?:라고|이라고)\\s?불러\\s?(?:줘|주세요)[.!]*$"),
        ("^(?:recuerda|acuérdate de|no olvides)(?: que)?[ :,]+", "^(?:prefiero|siempre|nunca|normalmente|a partir de ahora|de ahora en adelante|llámame|me llamo|me gusta) "),
        ("^(?:souviens-toi|souvenez-vous|retiens|retenez|rappelle-toi|n['’]oublie pas)(?: que| de)?[ :,]+", "^(?:je préfère|je n['’]utilise que|toujours|jamais|d['’]habitude|désormais|à partir de maintenant|dorénavant|appelle-moi|appelez-moi|je m['’]appelle)[ ,]"),
        ("^(?:merk dir|merke dir|denk daran|vergiss nicht)(?: das)?(?:,? dass)?(?:[ :,.!]+|$)", "^(?:ich bevorzuge|ich mag|ich nutze immer|immer|nie|normalerweise|ab jetzt|von jetzt an|in zukunft|nenn mich|ich heiße) "),
        ("^(?:запомни(?:те)?|помни(?:те)?|не забудь(?:те)?)(?:,? что)?[ :,]+", "^(?:я предпочитаю|я всегда|я обычно|я никогда|всегда|никогда|обычно|впредь|отныне|теперь всегда|зови(?:те)? меня|называй(?:те)? меня|меня зовут) "),
    ]
    private static let called = "^\\W*(?:(?:hey|hi|hola|oye|salut|hallo|hey|привет|эй|ねえ|야)\\W+)?(?:milo|mylo|ミロ|밀로|мило)(?:야|아)?\\W+"

    static func otherPreference(in text: String) -> String? {
        var t = text
        if let r = t.range(of: called, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        for w in told {
            if let r = t.range(of: w.keep, options: [.regularExpression, .caseInsensitive]) {
                let s = t.replacingCharacters(in: r, with: "").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                return s.count >= 3 ? s : nil
            }
            if t.count >= 5, t.range(of: w.whole, options: [.regularExpression, .caseInsensitive]) != nil { return t }
        }
        return nil
    }

    /// 本机定制：“记住我用夸克搜索”“以后回我短一点”“叫我老王”。原来只认英文，中文说的一条也没存过。
    static func chinesePreference(in text: String) -> String? {
        func rest(_ pattern: String) -> String? {
            guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
            return String(text[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        }
        let who = "^\\W*(?:米洛\\W*)?(?:请|你|要|给我|帮我|一定){0,3}"
        if let s = rest(who + "(?:记住了?|记着|记好|别忘了|不要忘了)\\W*(?:这个|这点|一下)?\\W*"), s.count >= 3 { return s }
        guard let s = rest("^\\W*(?:米洛\\W*)?"), s.count >= 5 else { return nil }
        let begins = "^(?:以后|下次|从现在起|从今天起|往后)(?!再说|吧|再)|^我(?:一般|平时|习惯|喜欢|不喜欢|只用|从来不)|^我叫|^叫我|^(?:永远|千万)?(?:不要|别)再"
        return s.range(of: begins, options: .regularExpression) == nil ? nil : s
    }

    /// One line, capped, with anything that looks like a key or password dropped.
    static func clean(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { !looksSecret($0) }
        let lower = text.lowercased()
        if ["password", "passcode", "api key", "secret", "token"].contains(where: lower.contains) { return nil }
        let secrets = "(?:密码|口令|验证码|安全码)(?:是|为|叫|：|:|=|\\s|“|「)*[A-Za-z0-9]{4,}|(?<![0-9])(?:[0-9][ -]?){12,18}[0-9](?![0-9])"
        if text.range(of: secrets, options: .regularExpression) != nil { return nil }
        let t = words.joined(separator: " ")
        guard !t.isEmpty else { return nil }
        return String(t.prefix(maxEntryChars))
    }

    static func looksSecret(_ w: String) -> Bool {
        let core = w.trimmingCharacters(in: .punctuationCharacters)
        guard core.count >= 20 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./+="))
        guard core.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        return core.contains(where: \.isNumber) && core.contains(where: \.isLetter)
    }
}

public enum MemoryError: Error, Equatable { case folderNotPrivate, writeFailed }

/// Which task updates go into memory: only tasks the user started (typed,
/// spoken or re-activated), when they become active, with memory on and
/// outside the first-run dry run. A task the model added (`task add
/// "Always ..."`) never becomes a stored task or preference.
public enum MemoryPolicy {
    public static func remembers(_ t: TaskUpdated, memoryOn: Bool, firstRun: Bool) -> Bool {
        memoryOn && !firstRun && t.startedByUser && t.state == "active"
    }
}

extension JSONEncoder {
    static var memory: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

extension JSONDecoder {
    static var memory: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
