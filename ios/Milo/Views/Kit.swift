import SwiftUI

/// 四角上的圆按钮。
struct RoundButton: View {
    let icon: String, label: String, action: () -> Void
    init(_ icon: String, _ label: String, action: @escaping () -> Void) { (self.icon, self.label, self.action) = (icon, label, action) }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(P.ink).frame(width: 46, height: 46).glass(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 主按钮。
struct BigButton: ButtonStyle {
    var quiet = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 16, weight: .semibold))
            .foregroundStyle(quiet ? P.ink : P.onCanopy)
            .frame(maxWidth: .infinity).frame(height: 50)
            .background(Capsule().fill(quiet ? AnyShapeStyle(P.surfaceSunken) : AnyShapeStyle(LinearGradient(colors: [P.canopyHi, P.canopy], startPoint: .top, endPoint: .bottom))))
            .opacity(c.isPressed ? 0.75 : 1).scaleEffect(c.isPressed ? 0.98 : 1).animation(.snappy, value: c.isPressed)
    }
}

/// 设置、用量、记录这些页共用的架子：大标题、关闭、滚动的卡片。
struct Sheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(title).font(.system(size: 30, weight: .bold)).foregroundStyle(P.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    RoundButton("xmark", L("关闭")) { dismiss() }
                }
                .padding(.top, 18).padding(.bottom, 4)
                content
            }
            .padding(.horizontal, 18).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(P.ground.ignoresSafeArea())
    }
}

struct CardTitle: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.ink2) }
}

/// 一段回答：标题、列表、引用、代码、表格和普通段落。
struct Bubble: View {
    let text: String
    init(_ t: String) { text = t }

    enum Block: Equatable { case head(String), item(String, String), quote(String), code(String), table([[String]]), para(String) }

    static func blocks(_ s: String) -> [Block] {
        var out: [Block] = [], para: [String] = [], code: [String]?, rows: [[String]] = []
        func flush() {
            if !para.isEmpty { out.append(.para(para.joined(separator: "\n"))); para = [] }
            if !rows.isEmpty { out.append(.table(rows)); rows = [] }
        }
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(line); continue }
            if t.hasPrefix("|"), t.count > 1 {
                if !para.isEmpty { flush() }
                let cells = t.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { rows.append(cells) }
                continue
            }
            if !rows.isEmpty { flush() }
            if t.isEmpty { flush(); continue }
            if let m = t.wholeMatch(of: /#{1,6}\s+(.+)/) { flush(); out.append(.head(String(m.1))) }
            else if let m = t.wholeMatch(of: /[-*•]\s+(.+)/) { flush(); out.append(.item("•", String(m.1))) }
            else if let m = t.wholeMatch(of: /(\d{1,2})[.、)]\s*(.+)/) { flush(); out.append(.item("\(m.1).", String(m.2))) }
            else if let m = t.wholeMatch(of: />\s*(.+)/) { flush(); out.append(.quote(String(m.1))) }
            else { para.append(t) }
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }

    /// 加粗自己认：标准写法规定“**话。**后面”不算加粗，中文里偏偏总这么写。
    static func rich(_ s: String) -> AttributedString {
        func inline(_ t: String) -> AttributedString {
            (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t)
        }
        let parts = s.components(separatedBy: "**")
        guard parts.count >= 3 else { return inline(s) }
        return parts.enumerated().reduce(into: AttributedString()) { out, p in
            var a = inline(p.element)
            if p.offset % 2 == 1 {
                if p.offset == parts.count - 1 { a = inline("**" + p.element) } else { a.font = .system(size: 16.5, weight: .semibold) }
            }
            out += a
        }
    }

    private func grid(_ rows: [[String]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                GridRow {
                    ForEach(Array(r.enumerated()), id: \.offset) { j, c in
                        Text(Self.rich(c)).font(.system(size: 14.5, weight: i == 0 || j == 0 ? .semibold : .regular)).foregroundStyle(i == 0 ? P.ink2 : P.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if i == 0 { Divider() }
            }
        }
        .padding(14)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, b in
                switch b {
                case .head(let t): Text(Self.rich(t)).font(.system(size: 18, weight: .bold)).padding(.top, 4)
                case .item(let mark, let t):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(mark).foregroundStyle(P.canopy).fontWeight(.semibold).monospacedDigit()
                        Text(Self.rich(t))
                    }
                case .quote(let t):
                    Text(Self.rich(t)).padding(.leading, 12).overlay(alignment: .leading) { Capsule().fill(P.gold).frame(width: 3) }
                case .code(let t):
                    ScrollView(.horizontal, showsIndicators: false) { Text(t).font(.system(size: 13.5, design: .monospaced)).padding(12) }
                        .background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken))
                case .table(let rows):
                    Group {
                        if (rows.first?.count ?? 0) <= 4 { grid(rows).frame(maxWidth: .infinity, alignment: .leading) } else { ScrollView(.horizontal, showsIndicators: false) { grid(rows) } }
                    }
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(P.surface))
                case .para(let t): Text(Self.rich(t))
                }
            }
        }
        .font(.system(size: 16.5)).lineSpacing(4).foregroundStyle(P.ink)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 听的时候一圈一圈往外的声波。
struct Ripples: View {
    let level: Double, side: CGFloat
    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle().stroke(P.canopy.opacity(0.32 - Double(i) * 0.1), lineWidth: 2)
                    .frame(width: side, height: side).scaleEffect(1.03 + (0.05 + 0.13 * level) * Double(i + 1))
            }
        }
        .animation(.easeOut(duration: 0.18), value: level).accessibilityHidden(true)
    }
}
