import AppKit
import FreefallClient

/// `FreefallApp --try-voice "你好" --voice cove --wav 文件前缀`：用 ChatGPT 会员的声音念两遍，存成文件，不外放。
/// 第一遍含接通的时间，第二遍线路已经通了。开发时用来看这条路还通不通。
enum VoiceTry {
    static func run(_ text: String, argv: [String]) -> Never {
        func value(_ name: String) -> String? { argv.firstIndex(of: name).flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil } }
        let voice = value("--voice") ?? "cove", out = value("--wav")
        MemberVoice.launch = { AppState.codexLaunch().map { ($0.codex, $0.env) } }
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            var good = true
            for n in 1...2 {
                MemberVoice.shared.retry()
                var r = URLRequest(url: URL(string: "codex://realtime")!)
                r.httpBody = try? JSONSerialization.data(withJSONObject: ["input": text, "voice": voice])
                let began = Date()
                var pcm = Data(), first: Double?
                do {
                    for try await d in MemberVoice.fetch(r) {
                        if first == nil { first = Date().timeIntervalSince(began) }
                        pcm.append(d)
                    }
                    print(String(format: "第 %d 遍：%.1f 秒出声，念了 %.1f 秒", n, first ?? -1, Double(pcm.count) / 96_000))
                } catch {
                    good = false
                    print("第 \(n) 遍：没成（\(error)），等了 \(Int(Date().timeIntervalSince(began))) 秒")
                }
                if let out, !pcm.isEmpty { try? pcm.write(to: URL(fileURLWithPath: "\(out)-\(n).pcm")) }
            }
            exit(good ? 0 : 1)
        }
        NSApplication.shared.run()
        exit(1)
    }
}
