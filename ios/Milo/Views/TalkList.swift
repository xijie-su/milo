import SwiftUI

/// 一段对话。
struct TalkList: View {
    @Environment(Milo.self) private var milo
    var body: some View {
        ScrollViewReader { r in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(milo.chat.messages) { m in
                        let last = m.id == milo.chat.messages.last?.id
                        if m.role == .user { Asked(m: m) } else { Answered(m: m, live: last && milo.busy, words: last && milo.busy ? milo.writing : m.text) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 18).padding(.top, 14)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black }.ignoresSafeArea(edges: .bottom) }
            .onChange(of: milo.chat.messages.count) { withAnimation(.snappy) { r.scrollTo("end", anchor: .bottom) } }
            .onChange(of: milo.writing) { r.scrollTo("end", anchor: .bottom) }
        }
    }
}

private struct Asked: View {
    @Environment(Milo.self) private var milo
    let m: Message
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(m.pictures, id: \.self) { p in
                if let u = UIImage(contentsOfFile: milo.store.picture(p).path) {
                    Image(uiImage: u).resizable().scaledToFit().frame(maxWidth: 230, maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityLabel(L("你发的照片"))
                }
            }
            if !m.text.isEmpty {
                Text(m.text).font(.system(size: 16.5)).lineSpacing(3).foregroundStyle(.white).textSelection(.enabled)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 7, topTrailingRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0x17886A), Color(hex: 0x0A6A52)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 48)
    }
}

private struct Answered: View {
    @Environment(Milo.self) private var milo
    let m: Message, live: Bool, words: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(m.work) { WorkCard(w: $0) }
            ForEach(m.notes, id: \.self) { n in
                Label(n, systemImage: "sparkle").font(.system(size: 14)).foregroundStyle(P.ink2)
            }
            if !words.isEmpty { Bubble(words) } else if live, m.work.last?.state != .running { Thinking() }
            if let t = m.trouble {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(P.cutaway)
                    Text(t).font(.system(size: 15)).foregroundStyle(P.ink).frame(maxWidth: .infinity, alignment: .leading)
                    if m.id == milo.chat.messages.last?.id { Button(L("再试一次")) { milo.again() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(P.canopy) }
                }
                .card(14, radius: 18)
            }
            if !live, m.tokens > 0 {
                HStack(spacing: 14) {
                    Button { milo.mouth.speaking ? milo.mouth.stop() : milo.mouth.say(m.text) } label: { Image(systemName: milo.mouth.speaking ? "stop.circle" : "speaker.wave.2") }.accessibilityLabel(L("念出来"))
                    Button { UIPasteboard.general.string = m.text } label: { Image(systemName: "doc.on.doc") }.accessibilityLabel(L("复制"))
                    Text("\(TokenText.short(m.tokens)) token").monospacedDigit().accessibilityLabel(L("用了 \(m.tokens) 个 token，读入 \(m.input)，写出 \(m.output)"))
                }
                .font(.system(size: 13)).foregroundStyle(P.ink3).buttonStyle(.plain)
            }
        }
    }
}

struct Thinking: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Circle().fill(P.canopy).frame(width: 8, height: 8).opacity(on ? 1 : 0.25).scaleEffect(on ? 1 : 0.7)
                    .animation(.easeInOut(duration: 0.55).repeatForever().delay(Double(i) * 0.17), value: on)
            }
        }
        .frame(height: 24).onAppear { on = true }.accessibilityElement().accessibilityLabel(L("在想"))
    }
}

/// 派出去的一件活：谁在做、做什么、多久了、结果。
struct WorkCard: View {
    let w: Work
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: Device(name: w.device, ready: true).icon).font(.system(size: 19)).foregroundStyle(P.canopy)
                    .frame(width: 42, height: 42).background(RoundedRectangle(cornerRadius: 13).fill(P.canopySoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.device).font(.system(size: 13, weight: .semibold)).foregroundStyle(P.ink2)
                    Text(w.task).font(.system(size: 15.5, weight: .medium)).foregroundStyle(P.ink).lineLimit(open ? nil : 2)
                }
                Spacer(minLength: 4)
                state
            }
            if open, !w.result.isEmpty { Divider(); Text(w.result).font(.system(size: 14.5)).foregroundStyle(P.ink2).textSelection(.enabled) }
        }
        .card(12, radius: 20)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy) { open.toggle() } }
        .accessibilityElement(children: .combine).accessibilityHint(L("点一下看结果"))
    }

    @ViewBuilder private var state: some View {
        switch w.state {
        case .running:
            TimelineView(.periodic(from: w.began, by: 1)) { t in
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(P.canopy)
                    Text(L("\(max(0, Int(t.date.timeIntervalSince(w.began)))) 秒")).font(.system(size: 13)).monospacedDigit().foregroundStyle(P.ink2)
                }
            }
        case .done:
            HStack(spacing: 5) {
                Text(L("\(Int((w.ended ?? w.began).timeIntervalSince(w.began))) 秒")).font(.system(size: 13)).monospacedDigit().foregroundStyle(P.ink2)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(P.landed).accessibilityLabel(L("做完了"))
            }
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(P.cutaway).accessibilityLabel(L("没做成"))
        case .stopped: Text(L("停了")).font(.system(size: 13)).foregroundStyle(P.ink2)
        }
    }
}
