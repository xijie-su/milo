import SwiftUI

/// 用量：今天和最近几天各用了多少 token。
struct UsageView: View {
    @Environment(Milo.self) private var milo
    var body: some View {
        Sheet(title: L("用量")) {
            TokenPanel(milo.store.usage)
            Text(L("只算这台手机问模型用掉的。派给电脑做的活，在那台电脑上看。")).font(.system(size: 13)).foregroundStyle(P.ink2).padding(.horizontal, 6)
        }
    }
}
