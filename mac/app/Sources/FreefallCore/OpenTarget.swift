import Foundation

/// An app, plain folder, web link or mail draft.
///
/// Pure: the file system is injected, so tests need no real apps. Paths
/// resolve only to existing plain folders (never a file, a package or a
/// program); names resolve to a well-known home folder ("downloads",
/// "desktop") or to `<name>.app` in the usual application folders,
/// case-insensitively. The client opens folders in Finder and apps with
/// NSWorkspace; nothing here launches anything.
public enum OpenTarget: Equatable, Sendable {
    case folder(path: String)
    case app(path: String)
    case link(url: URL, browser: URL?)

    public enum LinkError: String, Error {
        case scheme = "open_scheme_refused"
        case invalid = "open_invalid_url"
    }

    /// A refused scheme never falls through to an application lookup.
    public static func linkURL(_ name: String) throws -> URL? {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*:"#, options: .regularExpression) != nil else { return nil }
        let scheme = text.prefix { $0 != ":" }.lowercased()
        guard ["http", "https", "mailto"].contains(scheme) else { throw LinkError.scheme }
        guard text.count <= 200, !text.contains("\\"),
              let decoded = text.removingPercentEncoding,
              decoded.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text, encodingInvalidCharacters: false),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else { throw LinkError.invalid }
        if scheme == "mailto" {
            guard parts.host == nil, parts.fragment == nil,
                  parts.percentEncodedPath.range(of: #"^[^@/:,;?&%]+@[\w.-]+$"#, options: .regularExpression) != nil,
                  (parts.queryItems ?? []).allSatisfy({ ["subject", "body"].contains($0.name.lowercased()) && $0.value != nil })
            else { throw LinkError.invalid }
        } else {
            guard let host = parts.percentEncodedHost, !host.isEmpty, !host.contains("%"),
                  parts.port.map({ (1...65535).contains($0) }) ?? true else { throw LinkError.invalid }
        }
        return url
    }

    /// Spoken folder names -> path under the home folder ("" = home itself),
    /// or an absolute path.
    public static let folders: [String: String] = [
        "home": "", "home folder": "", "desktop": "Desktop", "documents": "Documents", "downloads": "Downloads",
        "pictures": "Pictures", "music": "Music", "movies": "Movies", "public": "Public",
        "applications": "/Applications",
        // What the same folders are called in Finder in the app's other languages.
        "桌面": "Desktop", "下载": "Downloads", "文稿": "Documents", "图片": "Pictures", "音乐": "Music", "影片": "Movies",
        "应用程序": "/Applications", "个人": "", "主目录": "", "下載項目": "Downloads", "文件": "Documents", "圖片": "Pictures",
        "音樂": "Music", "應用程式": "/Applications", "デスクトップ": "Desktop", "ダウンロード": "Downloads", "書類": "Documents",
        "ピクチャ": "Pictures", "ミュージック": "Music", "ムービー": "Movies", "アプリケーション": "/Applications",
        "데스크탑": "Desktop", "다운로드": "Downloads", "문서": "Documents", "그림": "Pictures", "음악": "Music",
        "동영상": "Movies", "응용 프로그램": "/Applications", "escritorio": "Desktop", "descargas": "Downloads",
        "documentos": "Documents", "bureau": "Desktop", "téléchargements": "Downloads", "schreibtisch": "Desktop",
        "dokumente": "Documents", "загрузки": "Downloads", "рабочий стол": "Desktop", "документы": "Documents",
    ]

    /// Where a folder is looked for that was named without saying where it is.
    static let near = ["Desktop", "Documents", "Downloads", ""]

    public static func appDirectories(home: String) -> [String] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
         home + "/Applications"]
    }

    /// - Parameters:
    ///   - isFolder: true when `path` is an existing plain folder (not a package).
    ///   - list: the entry names of a directory.
    public static func resolve(_ name: String, home: String, isFolder: (String) -> Bool,
                               list: (String) -> [String]) -> OpenTarget? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !n.contains("\0") else { return nil }
        if n.hasPrefix("/") || n == "~" || n.hasPrefix("~/") {
            let raw = n.hasPrefix("~") ? home + n.dropFirst() : n
            let path = (raw as NSString).standardizingPath
            return isFolder(path) ? .folder(path: path) : nil
        }
        let low = n.lowercased()
        if let sub = folders[low] {
            let path = sub.hasPrefix("/") ? sub : sub.isEmpty ? home : home + "/" + sub
            if isFolder(path) { return .folder(path: path) }
        }
        // "桌面/发票", "Downloads/2026": a known folder and what is in it.
        if let cut = n.firstIndex(of: "/"), let sub = folders[String(low[..<low.firstIndex(of: "/")!]).trimmingCharacters(in: .whitespaces)],
           !sub.hasPrefix("/") {
            let base = sub.isEmpty ? home : home + "/" + sub
            let path = ((base + "/" + n[n.index(after: cut)...]) as NSString).standardizingPath
            return path.hasPrefix(base + "/") && isFolder(path) ? .folder(path: path) : nil
        }
        guard !n.contains("/") else { return nil }
        let want = low.hasSuffix(".app") ? low : low + ".app"
        for dir in appDirectories(home: home) {
            if let hit = list(dir).first(where: { $0.lowercased() == want }) { return .app(path: dir + "/" + hit) }
        }
        // A folder of the user's by its name alone; an app of that name comes first. Hidden ones are not offered.
        guard !n.hasPrefix(".") else { return nil }
        for sub in near {
            let path = (sub.isEmpty ? home : home + "/" + sub) + "/" + n
            if isFolder(path) { return .folder(path: path) }
        }
        return nil
    }
}
