import FreefallClient
import FreefallCore
import SwiftUI

/// Where a pasted key is: not checked yet, being checked, or the answer.
enum KeyCheckPhase: Equatable {
    case idle, checking
    case done(KeyCheck.Verdict)
}

/// Step 1, Agent: accounts already signed in on this Mac first ("Use
/// ChatGPT"), then 手动配置 (a key into the login Keychain,
/// checked before it is saved, or Ollama on this Mac), then the 演示模型.
extension OnboardingView {
    static let manualProviders: [(value: String, title: String)] = [
        ("OpenAI", "OpenAI"), ("Anthropic", "Anthropic"), ("Gemini", "Gemini"),
        ("OpenRouter", "OpenRouter"), ("DeepSeek", "DeepSeek"), ("本地", "Ollama"),
        ("WorkBuddy", "WorkBuddy"), ("火山 Agent 套餐", L("火山 Agent 套餐")), ("百炼 Token 套餐", L("百炼 Token 套餐")),
    ]

    var chosen: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    var hasKey: Bool { chosen.keyAccount.map { state.keyIsSaved($0) } ?? true }

    var checkingAccounts: Bool { state.agentAccounts.isEmpty || state.agentAccounts.values.contains(.checking) }
    var signedInCLIs: [AgentCLI] { AgentAccounts.signedIn(state.agentAccounts) }

    /// Open when nothing is signed in, or when a manual provider is already
    /// set up (its key saved, or Ollama). A first run on the default provider
    /// with no key and a signed-in account keeps it folded: the account comes first.
    var showManual: Bool {
        let manual = Self.manualProviders.contains { $0.value == state.provider }
        return manualOpen ?? (signedInCLIs.isEmpty && !checkingAccounts || manual && hasKey)
    }

    /// Who receives data with this provider, from the same rule as the
    /// disclosure (Live off, as it is during setup).
    func dataLine(_ provider: String) -> String {
        let model = provider == state.provider ? state.model : ModelChoice.preselectedModel(provider: provider)
        let r = Disclosure.recipients(provider: provider, model: model, liveProvider: nil,
                                      openAIKey: state.keyIsSaved("OPENAI_API_KEY"),
                                      localBaseURL: state.localBaseURL, voiceLocal: state.voiceStaysLocal)
        return r.isEmpty ? L("仅在本机处理") : L("数据发送至 \(Disclosure.list(r))")
    }

    func pick(_ name: String) {
        let before = state.provider
        state.chooseModel(name)  // restarts a running brain (重新运行首次设置)
        if state.provider != before {
            keyDraft = KeychainDraft()
            keyCheck = .idle
        }
    }

    /// Under the 演示模型. Not "什么都不会离开这台 Mac": with a saved key,
    /// speech to text and the safety check still go to that company.
    static let demoLine = L("演示模型在本机运行，从不真正操作。它只展示计划和将要操作的位置。选一个真正的模型才能干活。")

    static let firstLookHint = L("不用模型、不用密钥、不用权限的预演：米洛会把这句话变成一次"
        + "滚动，并展示出来。什么都不动，不截取任何画面，什么都不会离开这台 Mac。")

    /// What the first look did, in one line; nil before it ran.
    var firstLookLine: String? {
        switch state.firstLookState {
        case .idle: return nil
        case .running: return state.brainNote ?? L("正在这台 Mac 上启动米洛")
        case .done:
            let time = state.firstLookMS.map { L("，用时 \($0) 毫秒") } ?? ""
            return L("完成\(time)：“\(AppState.instantDemoText)”变成了一次滚动，没用到模型。预演，什么都没动。")
        case .failed(let why): return why
        }
    }

    /// "先看看效果", before any choice: the instant dry run (OnboardingFlow.firstLookAllowed).
    @ViewBuilder var firstLookSection: some View {
        if state.firstLookAvailable || state.firstLookState != .idle {
            HStack(spacing: 10) {
                Button(state.firstLookState == .idle ? L("先看看效果：试试“\(AppState.instantDemoText)”")
                                                     : L("再试一次“\(AppState.instantDemoText)”")) {
                    state.runFirstLook()
                }
                .buttonStyle(OBTextButton(accent: true))
                .disabled(state.firstLook || !state.firstLookAvailable)
                .obControl(L("先看看效果：试试 \(AppState.instantDemoText)"), hint: Self.firstLookHint)
                if let line = firstLookLine {
                    Text(line).font(.callout).foregroundStyle(OB.ink2).lineLimit(2)
                        .obLabel(line)
                }
            }
        }
    }

    /// 官方正版防病毒警示与个人/商业开源许可说明：首次打开第一时间可见。
    var openSourceSafetyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OB.action)
                Text(L("纯开源 · 纯免费 · 谨防非正版木马病毒"))
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(OB.ink)
            }
            Text(L("米洛纯开源、纯免费，能看屏幕并操作电脑。切勿下载任何非正版或第三方修改版，极易遭遇木马病毒、恶意插件与窃密风险！官方下载只有两处：国内 modelscope.cn/models/xijie233333/milo，国外 github.com/xijie-su/milo/releases。安装前核对 SHA-256 校验值。"))
                .font(.caption)
                .foregroundStyle(OB.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(L("许可协议：个人及年营收 100 万美元以下团队免费开源；年营收超过 100 万美元的商业机构须通过邮件协商商业授权（在「设置 › 关于 › 留言给开发者」或 GitHub 联系获取授权邮箱）。"))
                .font(.caption)
                .foregroundStyle(OB.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(OB.action.opacity(0.45), lineWidth: 1.2))
        .obLabel(L("纯开源 · 纯免费 · 谨防非正版木马病毒"))
    }

    @ViewBuilder var agentStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            openSourceSafetyCard
            firstLookSection
            signedInSection
            manualSection
            if state.provider == "演示" {
                HStack(spacing: 10) {
                    OBStatusTag(on: true, onText: L("演示模型"))
                    Text(Self.demoLine).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Button(L("只是看看？用演示模型")) { pick("演示") }
                    .buttonStyle(OBTextButton(accent: true))
                    .obControl(L("只是看看？用演示模型"), hint: L("无需密钥、无需联网的脚本演示模型，供初次体验"))
            }
        }
        // Ask each agent CLI whether it is signed in, once, when this page shows.
        .onAppear { if state.agentAccounts.isEmpty && !isStatic { state.checkAgentAccounts() } }
    }

    // MARK: 本机账号

    @ViewBuilder var signedInSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("本机账号")).font(.system(.headline)).foregroundStyle(OB.ink)
                    .obLabel(L("本机账号")).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("重新检查")) { state.checkAgentAccounts() }
                    .buttonStyle(OBTextButton(accent: true))
                    .disabled(checkingAccounts && !state.agentAccounts.isEmpty)
                    .obControl(L("重新检查"), hint: L("重新询问 Codex、Claude 和 Antigravity 命令行工具是否已登录"))
            }
            if checkingAccounts {
                HStack(spacing: 8) {
                    if isStatic { Image(systemName: "hourglass").foregroundStyle(OB.ink2) } else { ProgressView().controlSize(.small) }
                    Text(L("正在查找本机已登录的代理")).font(.callout).foregroundStyle(OB.ink2)
                }
                .obLabel(L("正在查找本机已登录的代理"))
            } else if signedInCLIs.isEmpty {
                Text(L("没有找到本机已登录的代理，可以在下方配置。"))
                    .font(.callout).foregroundStyle(OB.ink2)
                    .obLabel(L("没有找到本机已登录的代理，可以在下方配置。"))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(signedInCLIs.enumerated()), id: \.element) { i, cli in
                        if i > 0 { Rectangle().fill(OB.line).frame(height: 1).padding(.leading, 58) }
                        accountRow(cli)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(OB.line, lineWidth: 1))
            }
            if !checkingAccounts, [.signedOut, .apiKeyOnly].contains(state.agentAccounts[.codex]) || state.chatgptSigningIn != .idle {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("本机装有 Codex，但尚未用 ChatGPT 登录。登录后即可使用你的 ChatGPT 订阅，无需 API 密钥。"))
                        .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    ChatGPTSignInControls(state: state)
                }
            }
            Text(L("米洛只询问各工具是否已登录，从不打开它们的登录文件。"))
                .font(.caption).foregroundStyle(OB.ink2)
        }
    }

    func accountIcon(_ cli: AgentCLI) -> String {
        switch cli {
        case .codex: return "bubble.left.and.text.bubble.right.fill"
        case .claude: return "asterisk"
        case .antigravity: return "triangle.fill"
        }
    }

    func accountRow(_ cli: AgentCLI) -> some View {
        let selected: Bool = {
            switch cli.route {
            case .provider(let name): return state.provider == name
            case .manual: return false
            }
        }()
        return HStack(spacing: 12) {
            Image(systemName: accountIcon(cli)).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? OB.actionText : OB.ink)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(selected ? OB.action : OB.surface))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cli.accountName).font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
                    Text(L("本机账号")).font(.callout).foregroundStyle(OB.ink2)
                }
                Text(cli.cardLine).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                if case .provider(let name) = cli.route {
                    Text(dataLine(name)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if selected {
                Label(L("已选择"), systemImage: "checkmark.circle.fill")
                    .font(.system(.callout, weight: .semibold)).foregroundStyle(OB.accentText).labelStyle(.titleAndIcon)
                    .obLabel(L("已选 \(cli.accountName)"))
            } else {
                Button(cli.buttonTitle) { use(cli) }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(cli.buttonTitle, hint: cli.cardLine)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    func use(_ cli: AgentCLI) {
        switch cli.route {
        case .provider(let name): pick(name)
        case .manual(let name):
            pick(name)
            withAnimation(pageAnimation) { manualOpen = true }
        }
    }

    // MARK: 手动配置

    @ViewBuilder var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(pageAnimation) { manualOpen = !showManual } } label: {
                Label(L("手动配置"), systemImage: showManual ? "chevron.down" : "chevron.right")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(OBTextButton())
            .obControl(L("手动配置"), hint: L("保存在钥匙串里的 API 密钥，或运行在本机的模型"),
                       value: showManual ? L("打开") : L("已关闭"))
            if showManual {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach([0, 5], id: \.self) { from in  // nine do not fit in one row
                        OBSegments(label: L("服务商"), options: Array(Self.manualProviders.dropFirst(from).prefix(5)),
                                   selection: Binding(get: { state.provider }, set: { pick($0) }))
                    }
                    if Self.manualProviders.contains(where: { $0.value == state.provider }) {
                        if state.provider == "本地" {
                            Text(BrainLaunch.localPullHint(model: state.model))
                                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                        } else {
                            keyRow
                        }
                        modelRow
                        ModelPicksNote(provider: state.provider, model: state.model)
                        Text(dataLine(state.provider)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                    }
                    if !state.chatgptSignIn.usable, state.chatgptSignIn != .unchecked, state.chatgptSignIn != .missing {
                        Label(L("ChatGPT 订阅：\(state.chatgptSignIn.summary)"), systemImage: "info.circle")
                            .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
            }
        }
    }

    @ViewBuilder var keyRow: some View {
        if chosen.vendor == "workbuddy" {
            Text(chosen.keyHint).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
            WorkBuddyRow(signIn: state.workBuddySignIn, model: state.model)
        }
        if let account = chosen.keyAccount {
            HStack(spacing: 10) {
                if hasKey && !keyDraft.replacing {
                    OBStatusTag(on: true, onText: keyCheck == .done(.notVerified) ? L("已保存，未验证") : L("已存入钥匙串"))
                    Button(L("替换")) { keyDraft.beginReplacement(); keyCheck = .idle }.buttonStyle(OBTextButton(accent: true))
                        .obControl(L("更换密钥"), hint: L("粘贴新的 \(chosen.name) 密钥"))
                } else {
                    Group {
                        if isStatic {
                            OBFieldLook(text: L("粘贴你的 \(chosen.name) 密钥"), placeholder: true)
                        } else {
                            SecureField(L("粘贴你的 \(chosen.name) 密钥"), text: $keyDraft.value)
                                .textFieldStyle(.roundedBorder).font(.body)
                                .onSubmit(checkAndSaveKey)
                        }
                    }
                    .obControl(L("\(chosen.name) API 密钥"), hint: L("已向 \(chosen.name) 验证，并存入登录钥匙串，绝不写入文件。按 Return 执行。"))
                    Button(keyCheck == .checking ? L("正在检查") : L("验证并保存"), action: checkAndSaveKey)
                        .buttonStyle(OBSecondaryButton())
                        .disabled(!keyDraft.canSave || keyCheck == .checking)
                        .obControl(L("验证并保存密钥"), hint: L("向 \(chosen.name) 验证密钥是否可用（免费请求，不含截图），然后存入登录钥匙串"))
                }
            }
            if case .done(let verdict) = keyCheck {
                HStack(spacing: 10) {
                    Label(verdict.message, systemImage: verdict.saves ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(verdict.saves ? OB.ok : OB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .obLabel(verdict.message)
                    if (verdict == .unreachable || verdict == .refused) && keyDraft.canSave {
                        Button(L("不验证，直接保存")) {
                            saveKey()
                            if hasKey { keyCheck = .done(.notVerified) }
                        }
                        .buttonStyle(OBTextButton(accent: true))
                            .obControl(L("不验证，直接保存"), hint: L("不询问 \(chosen.name)，直接把密钥存入登录钥匙串"))
                    }
                }
            }
            if keyDraft.saveFailed {
                Label(L("未能写入钥匙串，请重试。"), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(OB.ink)
            }
            Text(L("可在此获取：\(chosen.keyHint)。将作为 \(account) 保存在登录钥匙串中。"))
                .font(.callout).foregroundStyle(OB.ink2)
            if PlanNote.listed.contains(chosen.vendor) { PlanNote.risk }
        }
    }

    var modelRow: some View {
        HStack(spacing: 10) {
            Text(L("模型")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.model, mono: true).frame(width: 220)
                } else {
                    TextField(L("模型"), text: $state.model).font(.system(.body, design: .monospaced))
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                        .onSubmit { state.applyBrainSettings() }  // as in Settings: a running brain picks it up
                }
            }
            .obControl(L("模型名称"), hint: L("\(chosen.name) 的模型 ID。用默认的就行。"))
        }
    }

    /// Asks the provider whether the key works (one free request, no
    /// screenshot), then saves it. A refused key is not saved; with no answer
    /// the user may save it anyway.
    func checkAndSaveKey() {
        guard chosen.keyAccount != nil, keyDraft.canSave, keyCheck != .checking else { return }
        let provider = chosen.name, key = keyDraft.value
        keyCheck = .checking
        Task { @MainActor in
            // Where the brain will send this key: a custom base URL (a gateway) when one is set.
            let base = KeyCheck.vendor(provider: provider).flatMap { state.brainBaseURL(vendor: $0) }
            let cleartext = ProcessInfo.processInfo.environment["FREEFALL_ALLOW_CLEARTEXT_BASE_URL"] == "1"
            let verdict = await KeyCheck.check(provider: provider, key: key, baseURL: base, allowCleartext: cleartext,
                                               send: Self.send)
            guard state.provider == provider, keyDraft.value == key else { return }  // changed meanwhile
            keyCheck = .done(verdict)
            if verdict.saves { saveKey() }
        }
    }

    func saveKey() {
        guard let account = chosen.keyAccount else { return }
        if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
            state.keySaved(account: account)
        }
    }

    /// The key check's network: an ephemeral session (no cookies, no cache).
    static func send(_ request: URLRequest) async -> Int? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
