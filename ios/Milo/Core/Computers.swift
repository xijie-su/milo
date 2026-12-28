import Foundation

struct Device: Identifiable, Equatable, Hashable {
    let name: String, ready: Bool
    var id: String { name }
    var icon: String {
        let n = name.lowercased()
        func has(_ w: [String]) -> Bool { w.contains(where: n.contains) }
        if has(["手机", "phone", "スマホ", "携帯", "폰", "móvil", "teléfono", "téléphone", "handy", "телефон"]) { return "iphone.gen3" }
        return has(["笔记本", "laptop", "notebook", "macbook", "ノート", "노트북", "portátil", "portable", "ноутбук"]) ? "macbook" : "macstudio.fill"
    }
}

/// 一台设备要用户点头才往下做的事。
struct Question: Identifiable, Equatable { let id: String, device: String, what: String }

/// 把一整件活交给用户自己的电脑或安卓手机。它们在 AI 服务器的 `/computers` 后面，用同一把密钥。
/// 要确认的事只认人点的，模型看不到也答不了。
struct Computers {
    let server: Server
    static let limit: TimeInterval = 15 * 60

    func call(_ body: [String: Any], timeout: TimeInterval = 110) async throws -> [String: Any] {
        #if targetEnvironment(simulator)
        if server.near { return try await Near.call(body, timeout: timeout) }
        #endif
        let (d, r) = try await URLSession.shared.data(for: server.json("computers", body, timeout: timeout))
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw BrainError(Brain.why(code, d)) }
        if let e = j["error"] as? String { throw BrainError(e) }
        return j
    }

    func list() async -> [Device] {
        let j = try? await call(["op": "devices"], timeout: 5)
        return (j?["devices"] as? [[String: Any]] ?? []).compactMap { d in (d["name"] as? String).map { Device(name: $0, ready: d["ready"] as? Bool ?? true) } }
    }

    /// 做完才回来。`ask` 问用户允不允许。
    func run(_ device: String, _ task: String, ask: @MainActor (Question) async -> Bool) async throws -> (state: Work.State, said: String) {
        func at(_ more: [String: Any]) -> [String: Any] { more.merging(["device": device]) { a, _ in a } }
        do {
            var a = try await call(at(["op": "run", "task": task, "wait": 45])), refused: String?
            let end = Date().addingTimeInterval(Self.limit)
            func state() -> String { a["state"] as? String ?? "" }
            let open = ["running", "confirm", "queued", "waiting"]
            while open.contains(state()), Date() < end {
                guard let id = a["id"] else { throw BrainError(L("\(device)没有说是哪件活。")) }
                if let c = a["confirm"] as? [String: Any] {
                    let q = Question(id: "\(c["id"] ?? "")", device: device, what: c["summary"] as? String ?? "")
                    let yes = await ask(q)
                    if !yes { refused = q.what }
                    _ = try await call(at(["op": "answer", "confirm_id": c["id"] ?? "", "approved": yes]))
                }
                a = try await call(at(["op": "wait", "id": id, "wait": 45]))
            }
            let said = a["result"] as? String ?? ""
            if let refused, state() != "done" { return (.stopped, L("用户在手机上点了“不允许”：\(refused)。\(device)停下了，没有做。")) }
            if open.contains(state()) {
                await stop(device)
                return (.failed, L("\(device)做了 15 分钟还没完，已经停下。"))
            }
            return (state() == "done" || state() == "needs_input" ? .done : .failed, said)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { await stop(device) }
            throw error
        }
    }

    /// 这边停了，那边也得停。
    func stop(_ device: String) async {
        let me = self
        _ = await Task.detached { try? await me.call(["op": "stop", "device": device], timeout: 5) }.value
    }
}

#if targetEnvironment(simulator)
import Darwin

/// 模拟器就在这台 Mac 上，直接走笔记本自己的派活口，不用密钥。
enum Near {
    static func call(_ body: [String: Any], timeout: TimeInterval) async throws -> [String: Any] {
        let d = try JSONSerialization.data(withJSONObject: body) + Data("\n".utf8)
        let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()
        return try await withCheckedThrowingContinuation { k in
            DispatchQueue.global().async {
                k.resume(with: Result {
                    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
                    defer { close(fd) }
                    var a = sockaddr_un(), t = timeval(tv_sec: Int(timeout), tv_usec: 0)
                    a.sun_family = sa_family_t(AF_UNIX)
                    let path = home + "/.freefall/relay.sock"
                    withUnsafeMutableBytes(of: &a.sun_path) { p in p.copyBytes(from: path.utf8.prefix(103)) }
                    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
                    let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
                    guard ok == 0 else { throw BrainError(L("那台电脑上的派活服务没开。")) }
                    _ = d.withUnsafeBytes { write(fd, $0.baseAddress, d.count) }
                    var all = Data(), buf = [UInt8](repeating: 0, count: 65_536)
                    while all.last != 10 {
                        let n = read(fd, &buf, buf.count)
                        guard n > 0 else { break }
                        all.append(contentsOf: buf[0..<n])
                    }
                    guard let j = try? JSONSerialization.jsonObject(with: all) as? [String: Any] else { throw BrainError(L("派活服务没有回答。")) }
                    if let e = j["error"] as? String { throw BrainError(e) }
                    return j
                })
            }
        }
    }
}
#endif
