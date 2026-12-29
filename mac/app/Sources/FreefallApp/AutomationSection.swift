import FreefallCore
import SwiftUI

/// 设置里的“自动化任务”（本机定制）：什么时候做什么，上次怎样；能停、能马上跑一次、能删。新建靠说。
struct AutomationSection: View {
    @ObservedObject var state: AppState
    @ViewState var rows: [Automation] = []
    @ViewState var opened: String?
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        Section(header: FormHeader(L("自动化任务"))) {
            Text(L("说“每天早上八点帮我……”或“二十分钟后提醒我……”就行。它把事情拆成步骤，到点自己做；做成一次，就把走通的办法记成做法，以后照着来。付款、删除照样先问你。到点时电脑要开着、没锁屏，你也没在用；等半个小时还不行，就跳过这一次。"))
                .font(T.callout).foregroundStyle(P.ink2)
            if rows.isEmpty { Text(L("还没有自动化任务。")).font(T.callout).foregroundStyle(P.ink3) }
            ForEach(rows) { a in
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(get: { a.on }, set: { on in edit { try $0.set(a.id, on: on) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title + "  ") + Text(a.when).foregroundStyle(P.ink2)
                            Text(a.state).font(T.callout).foregroundStyle(P.ink2).lineLimit(2)
                        }
                    }
                    .disabled(!a.on && a.at == nil && a.every == nil)      // 只做一次的，做过就完了
                    HStack {
                        Button(L("现在跑一次")) { edit { try $0.run(a.id) } }.disabled(a.waiting || state.status != .connected)
                        if !a.steps.isEmpty { Button(opened == a.id ? L("收起") : L("看步骤")) { opened = opened == a.id ? nil : a.id } }
                        Button(L("删除")) { edit { try $0.remove(a.id) } }
                        if a.learned { Text(L("已经有做法")).font(T.callout).foregroundStyle(P.landed) }
                    }
                    .controlSize(.small)
                    if opened == a.id {
                        Text(a.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                            .font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .onAppear { read() }
        .onReceive(tick) { _ in read() }
    }

    private func read() {
        let new = state.automations.load()
        if new != rows { rows = new }
    }

    private func edit(_ change: (AutomationFile) throws -> Void) {
        try? change(state.automations)
        read()
    }
}
