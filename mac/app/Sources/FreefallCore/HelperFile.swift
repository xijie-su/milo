import Foundation

/// 帮手（本机定制）：难题问谁、外接了哪些工具。写在 `~/.freefall/helpers.json`，大脑每次开工前读
///（src/freefall/helpers.py）。密钥不写在这里，在钥匙串里。
public struct Helpers: Codable, Equatable, Sendable {
    /// 更聪明的模型：`spec` 是“服务商:模型”；自己的服务器用 `url` 和 `model`。都空着就是不请教。
    public struct Expert: Codable, Equatable, Sendable {
        public var spec: String?
        public var url: String?
        public var model: String?
        public init(spec: String? = nil, url: String? = nil, model: String? = nil) {
            self.spec = spec
            self.url = url
            self.model = model
        }
    }

    /// 一处外接工具（MCP）：本机的一条命令，或者一个 https 地址。
    public struct Tools: Codable, Equatable, Sendable, Identifiable {
        public var name: String
        public var command: String?
        public var url: String?
        public var token: String?
        public var on: Bool?
        public var id: String { url ?? command ?? name }
        public init(name: String, command: String? = nil, url: String? = nil) {
            self.name = name
            self.command = command
            self.url = url
        }

        /// 用户填的一行：地址，或者命令。空的、没加密的外部地址都不收。
        public init?(name: String, line: String) {
            let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return nil }
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.contains("://") else {
                self.init(name: name.isEmpty ? L("工具") : name, command: line)
                return
            }
            guard let u = URL(string: line), let host = u.host, Helpers.allowed(line) else { return nil }
            self.init(name: name.isEmpty ? host : name, url: line)
        }
    }

    /// 唱歌服务。有这一项，大脑才多一件“唱歌”的工具（src/freefall/singing.py）。
    public struct Singing: Codable, Equatable, Sendable {
        public static let usual = "http://127.0.0.1:19131/v1", original = "original"
        public var url: String
        /// 谁的嗓子：空的跟着人物，`original` 是模型自己的歌手。
        public var voice: String?
        public init(url: String = usual, voice: String? = nil) { (self.url, self.voice) = (url, voice) }
    }

    /// 创作服务。有这一项，大脑才多“画图”和“做视频”两件工具（src/freefall/studio.py）。
    public struct Studio: Codable, Equatable, Sendable {
        public static let usual = "http://127.0.0.1:19132/v1"
        public var url: String
        public init(url: String = usual) { self.url = url }
    }

    public var expert: Expert?
    public var tools: [Tools]?
    public var singing: Singing?
    public var studio: Studio?
    /// 长记忆（src/freefall/long_memory.py）。
    public var long_memory: Bool?

    public init(expert: Expert? = nil, tools: [Tools]? = nil, singing: Singing? = nil, studio: Studio? = nil) {
        self.studio = studio
        self.expert = expert
        self.tools = tools
        self.singing = singing
    }

    /// 你自己的服务器的密钥，存在钥匙串里的名字（大脑 config.py 的 "expert"）。
    public static let ownServerKey = "MILO_EXPERT_API_KEY"

    /// https，或者本机。别的地方不加密的话，问的话会明文传出去。
    public static func allowed(_ address: String) -> Bool {
        guard let u = URL(string: address.trimmingCharacters(in: .whitespaces)), let host = u.host else { return false }
        return u.scheme == "https" || (u.scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host))
    }

    /// 请教谁要用哪把钥匙串里的钥匙；不用钥匙就是空。
    public var expertKeyAccount: String? {
        if let url = expert?.url { return url.hasPrefix("https") ? Self.ownServerKey : nil }  // 本机的服务不用钥匙
        guard let vendor = expert?.spec?.split(separator: ":").first.map(String.init) else { return nil }
        return BrainLaunch.providers.first { $0.vendor == vendor }?.keyAccount
    }

    /// 设置里显示的名字。
    public var expertName: String? {
        guard let e = expert else { return nil }
        if let url = e.url { return URL(string: url)?.host ?? url }
        let parts = (e.spec ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        return parts.first.flatMap { v in BrainLaunch.providers.first { $0.vendor == v }?.name }
    }
}

public struct HelperFile: Sendable {
    public let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("helpers.json") }

    public func load() -> Helpers {
        guard let d = try? Data(contentsOf: url) else { return Helpers() }
        return (try? JSONDecoder().decode(Helpers.self, from: d)) ?? Helpers()
    }

    public func save(_ h: Helpers) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try e.encode(h).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
