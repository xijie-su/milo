import Foundation

struct ToolCall: Equatable {
    var id = "", name = "", arguments = ""
    var input: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any] ?? [:] }
}

/// 一次回答：说了什么、要用什么工具、用了多少 token。
struct Reply {
    var text = "", calls: [ToolCall] = [], input = 0, output = 0
}

struct BrainError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

/// 问模型（OpenAI 的 chat/completions 格式），边出字边报。
enum Brain {
    static func ask(_ server: Server, model: String, messages: [[String: Any]], tools: [[String: Any]],
                    onText: @MainActor (String) -> Void) async throws -> Reply {
        var body: [String: Any] = ["model": model, "stream": true, "stream_options": ["include_usage": true], "messages": messages,
                                   "reasoning_effort": "max"]
        if !tools.isEmpty { body["tools"] = tools }
        let (bytes, response) = try await URLSession.shared.bytes(for: server.json("chat/completions", body, timeout: 180))
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            var raw = Data()
            for try await b in bytes.prefix(2_000) { raw.append(b) }
            throw BrainError(why(code, raw))
        }
        var r = Reply(), calls: [Int: ToolCall] = [:]
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if data == "[DONE]" { break }
            guard let j = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] else { continue }
            if let e = j["error"] { throw BrainError(why(code, (try? JSONSerialization.data(withJSONObject: ["error": e])) ?? Data())) }
            if let u = j["usage"] as? [String: Any] {
                r.input = u["prompt_tokens"] as? Int ?? r.input
                r.output = u["completion_tokens"] as? Int ?? r.output
            }
            for c in j["choices"] as? [[String: Any]] ?? [] {
                guard let d = c["delta"] as? [String: Any] else { continue }
                if let t = d["content"] as? String, !t.isEmpty {
                    r.text += t
                    await onText(r.text)
                }
                for part in d["tool_calls"] as? [[String: Any]] ?? [] {
                    let i = part["index"] as? Int ?? 0, f = part["function"] as? [String: Any]
                    if let id = part["id"] as? String, !id.isEmpty { calls[i, default: ToolCall()].id = id }
                    if let n = f?["name"] as? String, !n.isEmpty { calls[i, default: ToolCall()].name = n }
                    calls[i, default: ToolCall()].arguments += f?["arguments"] as? String ?? ""
                }
            }
        }
        r.calls = calls.sorted { $0.key < $1.key }.map(\.value).filter { !$0.name.isEmpty }
        return r
    }

    /// 服务器上有哪些模型；也用来试连接。
    static func models(_ server: Server) async throws -> [String] {
        var r = server.post("models", timeout: 8)
        r.httpMethod = "GET"
        let (d, response) = try await URLSession.shared.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let l = j["data"] as? [[String: Any]] else { throw BrainError(why(code, d)) }
        return l.compactMap { $0["id"] as? String }
    }

    /// 错在哪儿，说人话。
    static func why(_ code: Int, _ raw: Data) -> String {
        if code == 401 || code == 403 { return L("密钥不对，到设置里重新填一下。") }
        if code == 404 { return L("这个地址下没有找到模型服务，检查一下地址。") }
        if code == 502 || code == 503 || code == 504 { return L("模型服务没开或者正忙，过一会儿再试。") }
        let j = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any], e = j?["error"]
        let said = (e as? [String: Any])?["message"] as? String ?? e as? String
        return said.map { L("服务器说：\($0.prefix(160))") } ?? L("服务器没有正常回答（\(code)）。")
    }

    static func why(_ e: Error) -> String {
        if let b = e as? BrainError { return b.errorDescription ?? "" }
        switch (e as? URLError)?.code {
        case .notConnectedToInternet: return L("手机没有连上网。")
        case .timedOut: return L("等太久了，服务器没有回答。")
        case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost: return L("连不上你的服务器，看看它开着没有。")
        default: return e.localizedDescription
        }
    }
}
