import Foundation
import FreefallCore
import ImageIO

/// 谁来画图、做视频：三家会员，或者你自己的机器。
public enum StudioMaker: String, CaseIterable, Identifiable, Sendable {
    case workbuddy, chatgpt, google, server
    public var id: String { rawValue }

    public func makes(_ kind: String) -> Bool { kind != "video" || self == .workbuddy || self == .server }

    /// 一般要多少秒（12-28 在笔记本上量的）。只用来画进度。
    public func usual(_ kind: String, editing: Bool = false) -> Double {
        switch self {
        case .workbuddy: return kind == "video" ? 45 : editing ? 35 : 27
        case .chatgpt: return editing ? 90 : 60
        case .google: return 50
        case .server: return kind == "video" ? 215 : 40
        }
    }

    public var name: String {
        switch self {
        case .workbuddy: return "WorkBuddy"
        case .chatgpt: return "ChatGPT"
        case .google: return "Google"
        case .server: return L("自己的机器")
        }
    }
}

/// 用会员画图、做视频：跑各家自己的命令行，不要密钥，也不读、不碰登录信息。
///
/// - 每次只给它一样本事：出图，或者做视频。读写文件、跑命令的工具都不给。
/// - 图一存好就拿走，不等它收尾（ChatGPT 和 Google 的程序做完还要磨蹭四五十秒）。
/// - 它自己记下的这一次随后删掉，按它给的编号删，别的不动。
enum MemberStudio {
    struct Program { var path: String, first: [String], environment: [String: String] }
    /// `codex` 默认的模型会员不一定能用；这个小的够了，画图的是另一个模型。
    static let codexModel = "gpt-5.6-luna", workBuddyModel = "mimo-v2.6-pro", film = "minimax-video-h3-highspeed"

    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }
    private static var nvm: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: home + "/.nvm/versions/node")) ?? []).map { "\(home)/.nvm/versions/node/\($0)/bin" }
    }

    // MARK: - 装了没有、登录了没有

    static func find(_ maker: StudioMaker) -> Program? {
        let env = ProcessInfo.processInfo.environment
        func trusted(_ p: String) -> Bool { ChatGPTPlan.trustedExecutable(p) }
        func cli(_ c: AgentCLI) -> Program? {
            guard let exe = AgentAccounts.find(c, path: env["PATH"], home: home, explicit: c.explicitVariable.flatMap { env[$0] }, nvmBins: nvm, isTrusted: trusted) else { return nil }
            return Program(path: exe, first: [], environment: ChatGPTPlan.childEnvironment(env, codex: exe, home: home, nvmBins: nvm))
        }
        switch maker {
        case .server: return nil
        case .chatgpt: return cli(.codex)
        case .google: return cli(.antigravity)
        case .workbuddy:     // 和 providers/workbuddy.py 一样
            for folder in ["/Applications", home + "/Applications"] {
                let inside = folder + "/WorkBuddy.app/Contents"
                let exe = inside + "/MacOS/Electron", script = inside + "/Resources/app.asar.unpacked/cli/bin/codebuddy"
                guard trusted(exe), trusted(script) else { continue }
                let more = ["ELECTRON_RUN_AS_NODE": "1", "CODEBUDDY_INTERNET_ENVIRONMENT": "internal", "CODEBUDDY_FORCE_LITE_WB_BUNDLE": "1"]
                return Program(path: exe, first: [script], environment: ChatGPTPlan.childEnvironment(env, codex: exe, home: home).merging(more) { $1 })
            }
            return nil
        }
    }

    /// WorkBuddy 没有不花时间的查法：装了就算能用，没登录的话做的时候会说。
    static func account(_ maker: StudioMaker) -> AgentAccount {
        let env = ProcessInfo.processInfo.environment
        switch maker {
        case .server: return .unknown
        case .workbuddy: return find(.workbuddy) == nil ? .missing : .signedIn
        case .chatgpt: return AgentAccounts.check(.codex, env: env, home: home, nvmBins: nvm)
        case .google: return AgentAccounts.check(.antigravity, env: env, home: home, nvmBins: nvm)
        }
    }

    // MARK: - 怎么说

    static func arguments(_ maker: StudioMaker, _ w: WorkEvent, picture: String?) -> [String] {
        let film = w.what == "video"
        let ratio = ["wide": film ? "16:9" : "3:2", "tall": film ? "9:16" : "2:3"][w.shape] ?? "1:1"
        let once = "Read no files or skills, run no commands, do not check the result. Then answer: ok."
        switch maker {
        case .server: return []
        case .workbuddy:
            let tool = film ? "VideoGen" : "ImageGen"
            var p: [String: Any] = ["prompt": w.prompt, "name": "milo"]
            if picture == nil { p["aspect_ratio"] = ratio }
            if film {
                p["model"] = Self.film
                p["resolution"] = "768P"
                p["duration"] = Int(min(15, max(4, w.seconds)))
                p["first_frame"] = picture
            } else if let picture { p["images"] = [picture] }
            let json = (try? JSONSerialization.data(withJSONObject: p, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            return ["-p", "--output-format", "stream-json", "--tools", "\(tool),ToolSearch,DeferExecuteTool",
                    "--settings", #"{"permissions":{"allow":["DeferExecuteTool","\#(tool)"]}}"#, "--strict-mcp-config", "--no-session-persistence",
                    "--setting-sources", "local", "--model", workBuddyModel, "--effort", "low",
                    "Call ToolSearch once with tool_names [\"\(tool)\"], then DeferExecuteTool once with toolName \"\(tool)\" and exactly these params, then answer: ok. "
                        + "Never call \(tool) twice. Params: \(json)"]
        case .chatgpt:
            let off = ["shell_tool", "unified_exec", "apps", "plugins", "multi_agent", "memories", "hooks", "goals", "tool_suggest"].flatMap { ["--disable", $0] }
            return ["exec", "--ignore-user-config", "--ephemeral", "--skip-git-repo-check", "-s", "read-only", "-m", codexModel,
                    "-c", "model_reasoning_effort=low", "-c", "web_search=disabled"] + off + ["--json"] + (picture.map { ["-i", $0] } ?? [])
                + ["--", "Call the image generation tool once, right away, " + (picture == nil ? "with the description below as it is. " : "to edit the attached picture as described below. ")
                    + once + " Description: \(w.prompt)" + (picture == nil ? " Aspect ratio \(ratio)." : "")]
        case .google:
            return ["--no-server", "--sandbox", "--disable-slash-commands", "--output-format", "stream-json", "-p",
                    "Call your image generation tool once, right away, " + (picture == nil ? "with the description below as it is. " : "with the picture ./from.jpg as input, to edit it as described below. ")
                        + once + " Description: \(w.prompt)" + (picture == nil ? " Aspect ratio \(ratio)." : "")]
        }
    }

    // MARK: - 做出来的在哪

    /// 它自己给的编号。只认这个样子的，拿来拼路径才安全。
    static func number(_ maker: StudioMaker, _ said: String) -> String? {
        let key = maker == .chatgpt ? "thread_id" : "conversation_id"
        guard let r = said.range(of: "\"\(key)\":\"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\"", options: .regularExpression) else { return nil }
        return String(said[r].dropLast().suffix(36))
    }

    static func made(_ maker: StudioMaker, _ said: String, in folder: URL, environment: [String: String]) -> URL? {
        let places: [URL]
        switch maker {
        case .server: return nil
        case .workbuddy: places = ["generated-images", "generated-videos"].map(folder.appendingPathComponent)
        case .chatgpt, .google: places = number(maker, said).map { [notes(maker, $0, environment)[0]] } ?? []
        }
        for p in places {
            let all = (try? FileManager.default.contentsOfDirectory(at: p, includingPropertiesForKeys: nil)) ?? []
            if let f = all.first(where: { ["png", "jpg", "jpeg", "webp", "mp4"].contains($0.pathExtension.lowercased()) }) { return f }
        }
        return nil
    }

    /// 它为这一次记下的东西；第一个是放图的文件夹。
    static func notes(_ maker: StudioMaker, _ number: String, _ environment: [String: String]) -> [URL] {
        if maker == .chatgpt { return [URL(fileURLWithPath: environment["CODEX_HOME"] ?? home + "/.codex").appendingPathComponent("generated_images/\(number)")] }
        let at = URL(fileURLWithPath: home + "/.gemini/antigravity-cli")
        let more = ["conversations", "annotations"].flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(at: at.appendingPathComponent(d), includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix(number + ".") }
        }
        return [at.appendingPathComponent("brain/\(number)")] + more
    }

    /// 没做成时它最后说的那句，换成人话。
    static func why(_ said: String) -> String {
        var last = ""
        func look(_ v: Any?) {
            guard let d = v as? [String: Any] else { return }
            for k in ["message", "text", "response", "result"] { if let s = d[k] as? String, s.count > 3 { last = s } }
            for k in ["result", "error", "item"] { look(d[k]) }
        }
        for l in said.split(separator: "\n") { look(try? JSONSerialization.jsonObject(with: Data(l.utf8))) }
        func has(_ p: String) -> Bool { last.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        if has("usage limit|quota|insufficient|credits? (is|are|has|have)|积分不足|余额不足|额度") { return L("这个会员的额度用完了，换一家试试。") }
        if has("capacity|overloaded|\\b(503|429)\\b") { return L("那边现在人太多，过一会儿再试，或者换一家。") }
        if has("log ?in|sign ?in|unauthorized|\\b401\\b|登录") { return L("还没登录。") }
        return last.isEmpty ? L("它没有交出东西来。") : String(last.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }

    // MARK: - 做一件

    /// 在后台线程上跑。`stopped` 说不要了就马上停。
    static func run(_ maker: StudioMaker, _ w: WorkEvent, picture: Data?, stopped: @escaping () -> Bool) throws -> Data {
        guard let p = find(maker) else { throw SongError(L("这台电脑上没装 \(maker.name)。")) }
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("milo-studio-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var said = ""
        defer {
            try? fm.removeItem(at: folder)
            if maker != .workbuddy, let n = number(maker, said) { for f in notes(maker, n, p.environment) { try? fm.removeItem(at: f) } }
        }
        let from = picture == nil ? nil : folder.appendingPathComponent("from.jpg")
        if let from { try picture?.write(to: from) }
        var last: (URL, Int)?
        let r = CLIProbe.run(p.path, p.first + arguments(maker, w, picture: from?.path), environment: p.environment, directory: folder.path,
                             timeout: w.what == "video" ? 900 : 300, limit: 1 << 20, enough: { soFar in
            said = soFar
            if stopped() { return true }
            guard let f = made(maker, soFar, in: folder, environment: p.environment), let size = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else { return false }
            defer { last = (f, size) }
            // 两次看都一样大、图也完整，才算存好；视频还要等它自己说做完了。
            guard last?.0 == f, last?.1 == size else { return false }
            return f.pathExtension == "mp4" ? soFar.contains("video_gen_tool_result") : whole(f)
        })
        if let r { said = r.output }
        if stopped() { throw CancellationError() }
        guard let f = made(maker, said, in: folder, environment: p.environment), let d = try? Data(contentsOf: f), !d.isEmpty else {
            throw SongError(r == nil ? L("等了太久，没等到。") : why(said))
        }
        return f.pathExtension.lowercased() == "mp4" ? d : (png(d) ?? d)
    }

    static func whole(_ f: URL) -> Bool {
        CGImageSourceCreateWithURL(f as CFURL, nil).map { CGImageSourceGetStatus($0) == .statusComplete && CGImageSourceCreateImageAtIndex($0, 0, nil) != nil } ?? false
    }

    static func png(_ d: Data) -> Data? {
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return d }
        let out = NSMutableData()
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil),
              let to = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, i, nil)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }
}
