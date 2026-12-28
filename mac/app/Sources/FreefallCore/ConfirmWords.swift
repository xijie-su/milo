import Foundation

/// The brain asks in its own notation, `press return (button "Send" in dialog "…")`. The card says it in plain words;
/// what is not recognised stays as it is. The Windows app does the same (windows/ui/app.js, plainAsk).
public enum ConfirmWords {
    public static func plain(_ line: String) -> String {
        guard let m = match(#"^(press|hold|type|click|double|right|open)\s+(?:"((?:[^"\\]|\\.)*)"|([^("]*))\s*(?:\((.*)\))?"#, line),
              let verb = m[1] else { return line }
        if line.contains(#"(task ""#) { return L("这件事会动到重要的东西。允许后，后面的步骤大多不再问。") }
        let what = m[4] ?? ""
        let quoted = m[2] ?? ""
        let said = short(quoted.replacingOccurrences(of: #"\n"#, with: " ⏎ ").replacingOccurrences(of: #"\"#, with: ""))
        let keys = (m[3] ?? "").trimmingCharacters(in: .whitespaces)
        // Return in a text is not a click on it.
        let texts = verb == "press" || verb == "hold" ? "" : "|field|combobox|document|text"
        let name = match(#"(?:button|link|menuitem|menu item|tab|row|cell|checkbox|radio|image|group"# + texts + #")\s+"([^"]+)""#, what)?[1]
        let all = what.contains("replaces all the text there")

        var said1: String
        switch verb {
        case "type": said1 = L("要输入“\(said)”。")
        case "open": said1 = L("要打开“\(said.isEmpty ? short(keys) : said)”。")
        case "press" where match(#"^(.*\+)?(del|delete|backspace|forwarddelete)$"#, keys.lowercased()) != nil:
            said1 = L("要按删除键，选中的东西会被删掉。")
        default:
            if let name { said1 = L("要点“\(short(name))”。") }
            else if verb == "press" || verb == "hold" { said1 = L("要按 \(symbols(keys))。") }
            else { said1 = L("要点一下屏幕。") }
        }
        var parts = [said1]
        if all { parts.append(L("原来写的文字会全部没了。")) }
        if let dialog = match(#"in dialog "([^"]+)""#, what)?[1] { parts.append(L("在“\(short(dialog))”里。")) }
        if !all, keys.contains("return") || keys.contains("enter") || quoted.contains(#"\n"#) { parts.append(L("按回车可能会把内容发出去。")) }
        return parts.joined(separator: " ")
    }

    private static func short(_ s: String) -> String { s.count > 40 ? s.prefix(40) + "…" : s }

    private static func symbols(_ keys: String) -> String {
        let known = ["cmd": "⌘", "command": "⌘", "shift": "⇧", "option": "⌥", "alt": "⌥", "ctrl": "⌃", "control": "⌃",
                     "return": "↩", "enter": "↩", "escape": "Esc", "esc": "Esc"]
        return keys.split(separator: "+").map { known[$0.lowercased()] ?? ($0.count == 1 ? $0.uppercased() : String($0)) }.joined(separator: " ")
    }

    /// The groups of the first match, the whole match first.
    private static func match(_ pattern: String, _ s: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }
}
