import Foundation

/// The app's words. The code says them in Chinese, `L("停下")`, and other languages look them up by that text in
/// `Resources/i18n/<code>.tsv` (written and checked by tools/i18n.py). A sentence with something filled in,
/// `L("还剩 \(n) 步")`, is looked up as "还剩 {0} 步", and the translation may put {0} elsewhere.
/// The Mac and the iPhone app share this file.
public enum Words {
    public static let codes = ["zh", "en", "ja", "ko", "es", "fr", "de", "ru"]

    /// Each language by its own name, for the choice in settings.
    public static let names = ["zh": "中文", "en": "English", "ja": "日本語", "ko": "한국어", "es": "Español", "fr": "Français", "de": "Deutsch", "ru": "Русский"]

    /// Settings > 界面语言: one of `codes`; missing = the system's language.
    public static let choiceKey = "interfaceLanguage"

    /// Read once: a change of language shows after a restart, as in any Mac app.
    public static let code: String = pick(
        forced: ProcessInfo.processInfo.environment["MILO_LANG"] ?? (NSClassFromString("XCTestCase") == nil ? nil : "zh"),
        chosen: UserDefaults.standard.string(forKey: choiceKey), system: Locale.preferredLanguages)

    static func pick(forced: String?, chosen: String?, system: [String]) -> String {
        if let c = forced ?? chosen, codes.contains(c) { return c }
        let first = system.first.map { String($0.prefix(while: { $0 != "-" && $0 != "_" })) } ?? "en"
        return codes.contains(first) ? first : "en"
    }

    public static var chinese: Bool { code == "zh" }

    /// For dates and the names of days.
    public static var locale: Locale { Locale(identifier: ["zh": "zh_CN", "en": "en_US", "ja": "ja_JP", "ko": "ko_KR", "es": "es_ES", "fr": "fr_FR", "de": "de_DE", "ru": "ru_RU"][code] ?? "en_US") }

    /// What speech services want.
    public static var speech: String { locale.identifier.replacingOccurrences(of: "_", with: "-") }

    /// Between two sentences put together by the code, and around a remark: marks of the app's language.
    public static var stop: String { ["zh", "ja"].contains(code) ? "。" : ". " }
    public static func remark(_ s: some StringProtocol) -> String { ["zh", "ja"].contains(code) ? "（\(s)）" : " (\(s))" }

    /// The assistant's name.
    public static var milo: String { chinese ? "米洛" : code == "ko" ? "밀로" : "Milo" }

    static let table: [String: String] = code == "zh" ? [:] : load(code)

    static func load(_ code: String) -> [String: String] {
        let bundled = Bundle.main.url(forResource: code, withExtension: "tsv", subdirectory: "i18n")
        guard let url = bundled ?? source(code), let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        return parse(text)
    }

    /// Beside the code, for a debug build that runs without an app around it. A release build holds no path of the machine that made it.
    static func source(_ code: String) -> URL? {
        #if DEBUG
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Resources/i18n/\(code).tsv").standardized
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
        #else
        return nil
        #endif
    }

    static func parse(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            out[plain(line[..<tab])] = plain(line[line.index(after: tab)...])
        }
        return out
    }

    private static func plain(_ s: Substring) -> String {
        guard s.contains("\\") else { return String(s) }
        var out = "", escaped = false
        for c in s {
            if escaped { out.append(c == "n" ? "\n" : c == "t" ? "\t" : c); escaped = false } else if c == "\\" { escaped = true } else { out.append(c) }
        }
        return out
    }

    /// `key` in the app's language with its values filled in; Chinese when there is no translation.
    static func say(_ key: String, _ values: [String], in table: [String: String]) -> String {
        let text = table[key] ?? key
        guard !values.isEmpty else { return text }
        var out = "", rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            let after = rest.index(after: open)
            if let close = rest[after...].firstIndex(of: "}"), let n = Int(rest[after..<close]), values.indices.contains(n) {
                out += rest[..<open] + values[n]
                rest = rest[rest.index(after: close)...]
            } else {
                out += rest[...open]
                rest = rest[after...]
            }
        }
        return out + rest
    }

    /// A text that is a name in the settings file as well ("本地"): stored in Chinese, shown in the app's language.
    public static func shown(_ name: String) -> String { table[name] ?? name }
}

/// A sentence as the code wrote it: its words, and what was filled in.
public struct Phrase: ExpressibleByStringInterpolation {
    var key: String
    var values: [String]

    public init(stringLiteral value: String) { key = value; values = [] }
    public init(stringInterpolation s: StringInterpolation) { key = s.key; values = s.values }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) { key.reserveCapacity(literalCapacity + interpolationCount * 3) }
        public mutating func appendLiteral(_ literal: String) { key += literal }
        public mutating func appendInterpolation<T>(_ value: T) {
            key += "{\(values.count)}"
            values.append(String(describing: value))
        }
        public mutating func appendInterpolation(_ value: Double, specifier: String) { appendInterpolation(String(format: specifier, value)) }
        public mutating func appendInterpolation(_ value: Int, specifier: String) { appendInterpolation(String(format: specifier, value)) }
    }

    /// Long sentences are written over several lines.
    public static func + (a: Phrase, b: Phrase) -> Phrase {
        var out = a
        var key = b.key
        for n in stride(from: b.values.count - 1, through: 0, by: -1) { key = key.replacingOccurrences(of: "{\(n)}", with: "{\(n + a.values.count)}") }
        out.key += key
        out.values += b.values
        return out
    }
}

/// `phrase` in the app's language.
public func L(_ phrase: Phrase) -> String { Words.say(phrase.key, phrase.values, in: Words.table) }
