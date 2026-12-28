import FreefallClient
import FreefallCore
import SwiftUI

/// 本机定制：国内几家会员（WorkBuddy、火山、百炼）。选中以后就地说清楚钥匙从哪来，并且就地粘贴，不用去下面的列表里找。
struct PlanNote: View {
    @ObservedObject var state: AppState
    @State private var key = KeychainDraft()

    static let vendors: Set = ["workbuddy", "workbuddy-ai", "ark-plan", "bailian-plan"]
    /// 火山和百炼写明套餐只能用在他们列出的工具里，米洛不在名单上。
    static let listed: Set = ["ark-plan", "bailian-plan"]

    static var risk: some View {
        Text(L("注意：官方写明套餐只能用在他们列出的工具里，米洛不在名单上，有被停用套餐的风险。")).font(T.callout).foregroundStyle(.orange)
    }

    var body: some View {
        let p = BrainLaunch.provider(named: state.provider)
        if Self.vendors.contains(p.vendor) {
            Text(p.keyHint).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            if let account = p.keyAccount {
                if KeychainStore.has(account: account), !key.replacing {
                    LabeledContent(L("已保存到钥匙串")) { Button(L("替换")) { key.beginReplacement() } }
                } else {
                    HStack {
                        SecureField(L("粘贴密钥"), text: $key.value, prompt: Text(L("粘贴密钥"))).textFieldStyle(.roundedBorder).labelsHidden()
                        Button(L("保存")) {
                            if key.save(using: { KeychainStore.save($0, account: account) }) { state.keySaved(account: account) }
                        }.disabled(!key.canSave)
                    }
                    if key.saveFailed { Text(L("未能写入钥匙串，请重试。")).foregroundStyle(.red) }
                }
            }
            if p.vendor == "workbuddy" {
                WorkBuddyRow(signIn: state.workBuddySignIn, model: state.model) { state.model = $0; state.brainSettingsChanged() }
                    signedIn: { state.brainSettingsChanged() }
            }
            if Self.listed.contains(p.vendor) { Self.risk }
        }
    }
}
