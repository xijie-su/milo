import FreefallClient
import FreefallCore
import SwiftUI

/// 设置 > 模型：难题问谁，外接哪些工具（本机定制）。
struct HelpersSections: View {
    @ObservedObject var state: AppState
    @ViewState var helpers = Helpers()
    @ViewState var who = ""
    @ViewState var model = ""
    @ViewState var address = ""
    @ViewState var key = KeychainDraft()
    @ViewState var adding = false
    @ViewState var newName = ""
    @ViewState var newLine = ""
    @ViewState var failed = false

    static let own = "own"
    /// 演示模型不会想事；谷歌会员那条线路是整件事交给它，不能单问一句。
    static var choices: [BrainLaunch.Provider] { BrainLaunch.providers.filter { !$0.scripted && $0.vendor != "antigravity" } }

    /// 点屏幕要快，请教要聪明：这两家默认的不是同一个模型。
    static let advisers = ["workbuddy": "glm-5.4", "workbuddy-ai": "balanced-model"]

    var body: some View {
        Group {
            expertSection
            toolsSection
        }
        .onAppear(perform: read)
    }

    var expertSection: some View {
        Section(header: FormHeader(L("请教更聪明的 AI"))) {
            Picker(selection: Binding(get: { who }, set: choose)) {
                Text(L("不请教")).tag("")
                ForEach(Self.choices, id: \.vendor) { Text(Words.shown($0.name)).tag($0.vendor) }
                Text(L("另外一台服务器…")).tag(Self.own)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("难题问谁"))
                    Text(L("遇到想不明白的、好几步的事，先问它再动手")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if who == Self.own {
                TextField(L("地址"), text: $address, prompt: Text("https://api.deepseek.com/v1")).font(T.mono).onSubmit(save)
                if !address.isEmpty, !Helpers.allowed(address) {
                    Text(L("地址要以 https:// 开头，例如 https://api.deepseek.com/v1")).font(T.callout).foregroundStyle(.red)
                }
            }
            if !who.isEmpty {
                TextField(L("模型名"), text: $model).font(T.mono).onSubmit(save)
                if who == "workbuddy" {
                    WorkBuddyRow(signIn: state.workBuddySignIn, model: model) { model = $0; save() }
                }
            }
            if let account = helpers.expertKeyAccount, !KeychainStore.has(account: account) || key.replacing {
                HStack {
                    SecureField(L("粘贴密钥"), text: $key.value)
                    Button(L("保存")) {
                        if key.save(using: { KeychainStore.save($0, account: account) }) { state.brainSettingsChanged() }
                    }.disabled(!key.canSave)
                }
                if key.saveFailed { Text(L("未能写入钥匙串，请重试。")).foregroundStyle(.red) }
            }
            Text(L("只在需要时问。会把你的问题发给它，有时还有当时屏幕上的文字，不发画面；用外面的 AI 会花那边的额度。"))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    var toolsSection: some View {
        Section(header: FormHeader(L("外接工具（MCP）"))) {
            ForEach(helpers.tools ?? []) { t in
                HStack {
                    Toggle(isOn: Binding(get: { t.on ?? true }, set: { on in change(t.id) { $0.on = on } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name)
                            Text(t.id).font(T.mono).foregroundStyle(P.ink2).lineLimit(1).truncationMode(.middle).help(t.id)
                        }
                    }
                    Button(L("删除")) {
                        helpers.tools?.removeAll { $0.id == t.id }
                        write()
                    }
                }
            }
            if adding {
                HStack {
                    TextField("", text: $newName, prompt: Text(L("名字"))).textFieldStyle(.roundedBorder).frame(width: 110)
                    TextField("", text: $newLine, prompt: Text(L("命令，或者 https 地址"))).font(T.mono).textFieldStyle(.roundedBorder)
                    Button(L("添加")) {
                        guard let t = Helpers.Tools(name: newName, line: newLine) else { return }
                        helpers.tools = (helpers.tools ?? []).filter { $0.id != t.id } + [t]
                        (newName, newLine, adding) = ("", "", false)
                        write()
                    }.disabled(Helpers.Tools(name: newName, line: newLine) == nil)
                }.labelsHidden()
            } else {
                Button(L("添加工具")) { adding = true }
            }
            if failed { Text(L("没存上，请再试一次。")).foregroundStyle(.red) }
            Text(L("接上以后，有合适的工具它会直接用，不用去屏幕上点。会改东西的工具先问你一声。命令会在你的电脑上运行，只加你信得过的。"))
                .font(T.callout).foregroundStyle(P.ink2)
        }
    }

    func read() {
        helpers = state.helpers.load()
        let e = helpers.expert
        let spec = (e?.spec ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        who = e?.url != nil ? Self.own : spec.first ?? ""
        model = e?.model ?? (spec.count > 1 ? spec[1] : "")
        address = e?.url ?? ""
    }

    func choose(_ vendor: String) {
        who = vendor
        model = Self.advisers[vendor] ?? Self.choices.first { $0.vendor == vendor }?.defaultModel ?? ""
        key = KeychainDraft()
        save()
    }

    func save() {
        let m = model.trimmingCharacters(in: .whitespaces), a = address.trimmingCharacters(in: .whitespaces)
        if who.isEmpty {
            helpers.expert = nil
        } else if who == Self.own {
            guard Helpers.allowed(a), !m.isEmpty else { return }
            helpers.expert = .init(url: a, model: m)
        } else {
            helpers.expert = .init(spec: m.isEmpty ? who : "\(who):\(m)")
        }
        write()
        // 大脑启动时只拿到要用的钥匙。
        if let account = helpers.expertKeyAccount, KeychainStore.has(account: account) { state.brainSettingsChanged() }
    }

    func change(_ id: String, _ edit: (inout Helpers.Tools) -> Void) {
        guard let i = helpers.tools?.firstIndex(where: { $0.id == id }) else { return }
        edit(&helpers.tools![i])
        write()
    }

    func write() { failed = (try? state.helpers.save(helpers)) == nil }
}
