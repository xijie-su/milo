import FreefallClient
import FreefallCore
import SwiftUI

typealias P = Theme.Palette
typealias T = Theme.Typography

/// 现在这位秘书的头像，放在弹窗、关于页和分享图上。
struct SecretaryMark: View {
    var size: CGFloat = 16
    @AppStorage(Secretary.key) private var who = Secretary.first
    var body: some View { PortraitView(who, side: size) }
}

/// 设置里挑秘书：四张头像排一行，点谁就是谁。
struct SecretaryPicker: View {
    @Binding var who: Secretary
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 4) {
            ForEach(Secretary.allCases) { s in
                Button { who = s } label: {
                    VStack(spacing: 5) {
                        PortraitView(s, side: 58, ring: who == s ? P.canopy : P.hairlineStrong)
                            .padding(.top, 8)
                        Text(s.name).font(T.headline).foregroundStyle(who == s ? P.canopy : P.ink)
                        Text(s.about).font(T.caption).foregroundStyle(P.ink2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 8).padding(.horizontal, 4)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(who == s ? P.canopySoft : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(s.name), \(s.about)")
                .accessibilityAddTraits(who == s ? .isSelected : [])
            }
        }
    }
}

/// 给现在这位秘书改名字。改完喊新名字就答应。
struct NameField: View {
    @ObservedObject var state: AppState
    @ViewState private var typed = ""

    /// 常用词表跟着大脑一起装在程序里；没有就不提醒。
    static let everyday: Set<String> = {
        let brain = Bundle.main.resourceURL?.appendingPathComponent("brain/python/lib")
        let py = brain.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }?.first { $0.lastPathComponent.hasPrefix("python3") }
        let file = py?.appendingPathComponent("site-packages/freefall/names.txt")
        return file.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(GivenName.everyday) ?? []
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("怎么称呼"))
                Spacer()
                TextField("", text: $typed, prompt: Text(state.secretary.born))
                    .textFieldStyle(.roundedBorder).frame(width: 180).multilineTextAlignment(.leading)
                    .accessibilityLabel(L("怎么称呼"))
                if state.givenNames[state.secretary.rawValue] != nil {
                    Button(L("用回原名")) { state.rename(""); show() }
                }
            }
            Text(L("喊“\(state.secretary.name)”就答应，喊“米洛”也行。换了人，就喊那个人的名字。")).font(T.callout).foregroundStyle(P.ink2)
            switch GivenName.trouble(state.secretary.name, words: Self.everyday) {
            case .short: Text(L("名字太短，容易听不准。两三个字最好。")).font(T.callout).foregroundStyle(P.cutaway)
            case .everyday: Text(L("这是平时常说的词，聊天时说到它也会答应。")).font(T.callout).foregroundStyle(P.cutaway)
            case nil: EmptyView()
            }
        }
        .onAppear(perform: show)
        .onChange(of: state.secretary) { _, _ in show() }
        .onChange(of: typed) { _, now in state.rename(now) }  // 边敲边生效
    }

    private func show() { typed = state.givenNames[state.secretary.rawValue] ?? "" }
}

struct Keycap: View {
    let text: String
    var lit = false
    var body: some View {
        Text(text)
            .font(T.mono)
            .foregroundStyle(P.ink2)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.keycap).fill(lit ? P.canopySoft : P.ink.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.keycap).stroke(P.canopy, lineWidth: lit ? 1.5 : 0))
    }
}

/// Dry-run | Background | Drive | Guide, styled like the mock (white selected segment on a sunken track).
struct ModeSegments: View {
    @Binding var mode: InputMode
    var driveAllowed: Bool
    var body: some View {
        HStack(spacing: 2) {
            ForEach(InputMode.allCases, id: \.self) { m in
                let disabled = m == .drive && !driveAllowed
                Button { if !disabled { mode = m } } label: {
                    Text(m.title)
                        .font(.system(size: 12, weight: mode == m ? .semibold : .regular))
                        .foregroundStyle(disabled ? P.ink3 : mode == m ? P.onCanopy : P.ink)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity)
                        .frame(height: 27)
                        .background { if mode == m { Capsule().fill(P.canopy) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(disabled ? L("请先在设置中打开「允许接管模式」") : m.note)
                .accessibilityLabel(m.title)
                .accessibilityAddTraits(mode == m ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(P.surfaceSunken))
        .animation(Theme.Motion.snappy, value: mode)
    }
}

extension InputMode {
    var title: String {
        switch self {
        case .dryRun: return L("预演")
        case .background: return L("后台")
        case .drive: return L("接管")
        case .guide: return L("指导")
        }
    }
    var note: String {
        switch self {
        case .dryRun: return L("展示它会怎么做。什么都不点。")
        case .background: return L("在你继续工作时替你操作应用，鼠标指针不会动。")
        case .drive: return L("使用你真实的鼠标和键盘。移动鼠标即可接管。")
        case .guide: return L("讲解、指点、标注。由你来点，它从不动手。")
        }
    }
}

/// 16 pt status glyph for a step or task.
struct StepGlyph: View {
    let status: Step.Status
    var time: Double = 0
    var body: some View {
        ZStack {
            switch status {
            case .done:
                Circle().fill(P.canopySoft)
                Image(systemName: "checkmark").font(.system(size: 7.5, weight: .bold)).foregroundStyle(P.canopy)
            case .active:
                Circle().fill(P.canopySoft)
                Circle().fill(P.canopy).frame(width: 6, height: 6)
                    .opacity(Theme.Motion.reduce ? 1 : 0.5 + 0.5 * cos(time * 4))
            case .waiting:
                Circle().stroke(P.hold, lineWidth: 2).padding(2)
            case .todo:
                Circle().stroke(P.ink3, lineWidth: 1).padding(1.5)
            case .failed:
                Circle().fill(P.cutaway.opacity(0.14))
                Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(P.cutaway)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}

struct SectionHeader: View {
    let text: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack {
            Text(text).font(T.label).foregroundStyle(P.ink2)
            Spacer()
            trailing
        }
    }
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(P.onCanopy)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(Capsule()
                .fill(LinearGradient(colors: [P.canopyHi, configuration.isPressed ? P.canopyDeep : P.canopy], startPoint: .top, endPoint: .bottom)))
    }
}

struct SecondaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(P.ink)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(Capsule().fill(P.ink.opacity(0.07)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct LinkButton: ButtonStyle {
    var color: Color = P.ink2
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(T.callout).foregroundStyle(color).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Switch tinted Canopy in every window state (the system switch greys out
/// in inactive windows, which reads as "off").
struct CanopySwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Button { configuration.isOn.toggle() } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? P.canopy : P.ink.opacity(0.12)).frame(width: 32, height: 19)
                    Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).frame(width: 17, height: 17).padding(1)
                }
                .animation(Theme.Motion.snappy, value: configuration.isOn)
            }
            .buttonStyle(.plain)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

struct FormHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(T.label).foregroundStyle(P.ink2) }
}

func formatDuration(_ s: Double) -> String {
    if s < 10 { return String(format: L("%.1f 秒"), s) }
    if s < 60 { return String(format: L("%.0f 秒"), s) }
    if s < 3600 { return String(format: L("%.0f 分钟"), s / 60) }
    return String(format: L("%.0f 小时"), s / 3600)
}
