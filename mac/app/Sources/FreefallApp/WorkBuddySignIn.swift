import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// 国内版 WorkBuddy 的登录：大脑的 `workbuddy-login` 叫腾讯自己的程序打开微信登录页，登录信息由那个程序自己存，米洛看不到。
@MainActor final class WorkBuddySignIn: ObservableObject {
    enum Step: Equatable { case idle, waiting(URL?), done, failed(String) }

    @Published private(set) var step = Step.idle
    private var process: Process?
    /// The brain's command line; a fake one in tests.
    var tool: () throws -> (executable: String, arguments: [String]) = {
        let c = try BrainProcess.tool(["workbuddy-login"])
        return (c.executable, c.arguments)
    }

    nonisolated init() {}

    func start(then signedIn: @escaping () -> Void) {
        guard process == nil, let cmd = try? tool() else { return }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: cmd.executable)
        p.arguments = cmd.arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        process = p
        step = .waiting(nil)
        Task {
            var end = Step.failed(L("没登录成功，请再点一次。"))
            if (try? p.run()) != nil, let lines = Optional(out.fileHandleForReading.bytes.lines) {
                do {
                    for try await line in lines where process === p {
                        if line.hasPrefix("page ") { step = .waiting(URL(string: String(line.dropFirst(5)))) }
                        if line == "ok" { end = .done }
                        if line.hasPrefix("error ") { end = .failed(String(line.dropFirst(6))) }
                    }
                } catch {}
            }
            guard process === p else { return }  // cancelled
            process = nil
            step = end
            if end == .done { signedIn() }
        }
    }

    func cancel() {
        process?.terminate()
        process = nil
        step = .idle
    }
}

/// 登录按钮和几个考过试的模型。设置、请教更聪明的 AI、首次引导共用。
struct WorkBuddyRow: View {
    @ObservedObject var signIn: WorkBuddySignIn
    var model: String
    var pick: ((String) -> Void)?
    var signedIn: () -> Void = {}

    /// 12-27 实测：点按钮的准头和一步的时间。
    static var models: [(id: String, name: String)] {
        [("mimo-v2.6-pro", L("MiMo-V2.6-Pro：又准又快")), ("glm-5.3-flash", L("GLM-5.3-Flash：更省积分")),
         ("hy4.1-flash", L("Hy4.1 flash：不扣积分，慢一倍")), ("glm-5.4", L("GLM-5.4：适合请教难题"))]
    }

    init(signIn: WorkBuddySignIn, model: String, pick: ((String) -> Void)? = nil, signedIn: @escaping () -> Void = {}) {
        self.signIn = signIn
        self.model = model
        self.pick = pick
        self.signedIn = signedIn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                switch signIn.step {
                case .waiting(let page):
                    ProgressView().controlSize(.small)
                    Text(L("在弹出的网页里点一下确认；没登录过的用微信扫码。")).font(T.callout).foregroundStyle(P.ink2)
                    if let page { Button(L("打开登录页")) { NSWorkspace.shared.open(page) }.buttonStyle(LinkButton()) }
                    Button(L("取消")) { signIn.cancel() }.buttonStyle(LinkButton())
                case .done:
                    Label(L("登录好了"), systemImage: "checkmark.circle.fill").foregroundStyle(P.ink2)
                case .idle, .failed:
                    Button(L("登录 WorkBuddy")) { signIn.start(then: signedIn) }.buttonStyle(SecondaryButton())
                    Text(L("登录过就不用再点")).font(T.callout).foregroundStyle(P.ink2)
                }
                Spacer()
                if let pick {
                    Menu(L("换个模型")) {
                        ForEach(Self.models, id: \.id) { m in
                            Button { pick(m.id) } label: { if m.id == model { Label(m.name, systemImage: "checkmark") } else { Text(m.name) } }
                        }
                    }.fixedSize()
                }
            }
            if case .failed(let why) = signIn.step { Text(why).font(T.callout).foregroundStyle(P.cutaway) }
        }
    }
}
