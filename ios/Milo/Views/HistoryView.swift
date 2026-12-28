import SwiftUI

struct HistoryView: View {
    @Environment(Milo.self) private var milo
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var found: [Chat] {
        query.isEmpty ? milo.store.chats : milo.store.chats.filter { c in c.title.localizedCaseInsensitiveContains(query) || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) } }
    }

    private var groups: [(String, [Chat])] {
        let c = Calendar.current
        return Dictionary(grouping: found) { c.isDateInToday($0.updated) ? 0 : c.isDateInYesterday($0.updated) ? 1 : 2 }.sorted { $0.key < $1.key }.map { ([L("今天"), L("昨天"), L("更早")][$0.key], $0.value) }
    }

    var body: some View {
        Sheet(title: L("聊天记录")) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(P.ink3)
                TextField(L("搜说过的话"), text: $query).font(.system(size: 16))
            }
            .card(13, radius: 18)
            if found.isEmpty { Text(query.isEmpty ? L("还没有聊过。") : L("没有找到。")).font(.system(size: 15)).foregroundStyle(P.ink2).padding(6) }
            ForEach(groups, id: \.0) { g in
                CardTitle(g.0).padding(.leading, 6).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(g.1) { c in
                        Button { milo.open(c); dismiss() } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.title).font(.system(size: 16, weight: .medium)).foregroundStyle(P.ink).lineLimit(1)
                                    Text(Mouth.plain(c.messages.last?.text ?? "").replacingOccurrences(of: "\n", with: " ")).font(.system(size: 13.5)).foregroundStyle(P.ink2).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Text(c.updated.formatted(date: Calendar.current.isDateInToday(c.updated) ? .omitted : .abbreviated, time: .shortened)).font(.system(size: 12)).foregroundStyle(P.ink3)
                            }
                            .padding(.vertical, 13).padding(.horizontal, 16).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button(L("删掉"), systemImage: "trash", role: .destructive) { withAnimation { milo.store.delete(c) }; if milo.chat.id == c.id { milo.fresh() } } }
                        if c.id != g.1.last?.id { Divider().padding(.leading, 16) }
                    }
                }
                .card(0)
            }
        }
    }
}
