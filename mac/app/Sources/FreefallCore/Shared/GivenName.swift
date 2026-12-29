import Foundation

/// 用户给秘书起的名字，每位一个；没起就用原来的。喊的就是这个名字。
public enum GivenName {
    public static let key = "givenNames"
    /// 再长就喊不利索，界面上也放不下。
    public static let longest = 16

    public static func all(_ d: UserDefaults = .standard) -> [String: String] { d.dictionary(forKey: key) as? [String: String] ?? [:] }

    /// 用户敲的字能当名字用的部分：一行，不带引号和标点。
    public static func tidy(_ typed: String) -> String {
        let marks = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " '’·.-")).union(.nonBaseCharacters)
        let clean = String(String.UnicodeScalarView(typed.unicodeScalars.map { marks.contains($0) ? $0 : " " }))
        return String(clean.split(separator: " ").joined(separator: " ").prefix(longest)).trimmingCharacters(in: CharacterSet(charactersIn: " '’·.-"))
    }

    public enum Trouble { case short, everyday }

    /// 这个名字喊起来会有什么麻烦：太短听不准，常用词会误叫醒。`words` 是常用词表（大脑的 names.txt）。
    public static func trouble(_ name: String, words: Set<String> = []) -> Trouble? {
        let letters = name.filter(\.isLetter)
        guard !letters.isEmpty else { return nil }
        let wide = letters.unicodeScalars.contains { $0.value >= 0x3040 && $0.value < 0xD7B0 }  // 汉字、假名、谚文：一个字一个音
        if letters.count < (wide ? 2 : 3) { return .short }
        return words.contains(name) ? .everyday : nil
    }

    /// names.txt 里的常用词。
    public static func everyday(_ file: String) -> Set<String> {
        var out = Set<String>(), part = ""
        for line in file.split(separator: "\n") {
            if line.hasPrefix("[") { part = String(line); continue }
            let cells = line.split(separator: " ")
            if part == "[words]", cells.count == 2 { for c in cells[1] { out.insert(cells[0] + String(c)) } }
            if part == "[words3]" { out.formUnion(cells.map(String.init)) }
        }
        return out
    }
}

/// 喊过一次名字之后（`~/.freefall/ears.json`，src/freefall/live/local.py）：接着听多少秒（0 是每句都要喊），是不是只听同一个人。
public struct EarsFile: Codable, Equatable, Sendable {
    public static let choices = [0, 30, 60, 120], usual = 30
    public var stay: Int
    public var same_voice: Bool
    public init(stay: Int = usual, sameVoice: Bool = true) { (self.stay, same_voice) = (stay, sameVoice) }

    public func save(in directory: URL) throws {
        let url = directory.appendingPathComponent("ears.json")
        if let d = try? Data(contentsOf: url), (try? JSONDecoder().decode(EarsFile.self, from: d)) == self { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// 现在的名字写给大脑看（`~/.freefall/name.json`，src/freefall/names.py）：换了人、改了名，下一句话就按新的来。
public struct NameFile: Sendable {
    public let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("name.json") }

    public func save(_ name: String) throws {
        let data = try JSONEncoder().encode(["name": name])
        guard (try? Data(contentsOf: url)) != data else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
    }
}
