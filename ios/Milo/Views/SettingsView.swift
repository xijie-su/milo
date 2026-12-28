import SwiftUI

struct SettingsView: View {
    @AppStorage(DailyCount.offKey) private var countOff = false
    @State private var letter = DeveloperNote()
    @Environment(Milo.self) private var milo
    @State private var base = ""
    @State private var key = ""
    @State private var models: [String] = []
    @State private var result: (ok: Bool, text: String)?
    @State private var trying = false
    @State private var called = ""

    var body: some View {
        @Bindable var set = milo.settings
        Sheet(title: L("设置")) {
            VStack(spacing: 14) {
                LiveHead(set.secretary, side: 186, face: 150, ring: P.gold, cue: HeadCue(mood: .idle, speaking: milo.mouth.speaking)).frame(width: 150, height: 150)
                VStack(spacing: 2) {
                    Text(set.name).font(.system(size: 22, weight: .bold)).foregroundStyle(P.ink)
                    Text(set.secretary.about).font(.system(size: 14)).foregroundStyle(P.ink2)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 14) {
                    ForEach(Secretary.allCases) { s in
                        Button { withAnimation(.snappy) { set.secretary = s } } label: {
                            VStack(spacing: 6) {
                                PortraitView(s, side: 54, ring: set.secretary == s ? P.canopy : P.hairlineStrong)
                                Text(set.name(of: s)).font(.system(size: 13.5, weight: set.secretary == s ? .semibold : .regular)).foregroundStyle(set.secretary == s ? P.canopy : P.ink2).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(set.secretary == s ? .isSelected : [])
                    }
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .card(16)

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(L("怎么称呼"))
                TextField(set.secretary.born, text: $called).font(.system(size: 16)).padding(13).background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken))
                    .submitLabel(.done).accessibilityLabel(L("怎么称呼"))
                Text(L("每一位都能改成你喜欢的名字，留空就用原名。")).font(.system(size: 14.5)).foregroundStyle(P.ink2)
            }
            .card(18)
            .onChange(of: set.secretary) { _, _ in showName() }
            .onChange(of: called) { _, now in set.rename(now) }  // 边敲边生效

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(L("连接你的 AI"))
                field(L("地址"), L("https://你的服务器/ai/v1/"), $base).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                HStack { Text(L("密钥")).lineLimit(1).minimumScaleFactor(0.6).frame(width: 64, alignment: .leading); SecureField(L("只存在这台手机的钥匙串里"), text: $key) }.font(.system(size: 16)).padding(13).background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken))
                if models.count > 1 { Picker(L("模型"), selection: $set.model) { ForEach(models, id: \.self, content: Text.init) } }
                if let r = result { Label(r.text, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 14)).foregroundStyle(r.ok ? P.landed : P.cutaway) }
                Button(trying ? L("正在连…") : L("保存并试一下")) { save() }.buttonStyle(BigButton()).disabled(trying)
            }
            .card(18)

            VStack(alignment: .leading, spacing: 14) {
                CardTitle(L("声音"))
                HStack {
                    Text(L("嗓音")).font(.system(size: 16)).foregroundStyle(P.ink)
                    Spacer()
                    Picker(L("嗓音"), selection: $set.voice) { ForEach(Settings.voices, id: \.id) { Text($0.name).tag($0.id) } }.labelsHidden().fixedSize()
                    Button(L("试听")) { milo.mouth.stop(); milo.mouth.say(L("你好，我是\(set.name)，今天想先做哪一件？")) }.font(.system(size: 15, weight: .semibold)).foregroundStyle(P.canopy)
                }
                Divider()
                Toggle(isOn: $set.speakReplies) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("打字时也念回答")).font(.system(size: 16)).foregroundStyle(P.ink)
                        Text(L("面对面说话时总会念")).font(.system(size: 13)).foregroundStyle(P.ink2)
                    }
                }
            }
            .card(18)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(L("外观"))
                Picker(L("外观"), selection: $set.look) { ForEach(Settings.Look.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            .card(18)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(L("记住的事"))
                if milo.store.facts.isEmpty { Text(L("还没有。跟它说“记住，我……”就会记下来。")).font(.system(size: 15)).foregroundStyle(P.ink2) }
                ForEach(Array(milo.store.facts.enumerated()), id: \.element) { i, f in
                    HStack(alignment: .firstTextBaseline) {
                        Text(f).font(.system(size: 15.5)).foregroundStyle(P.ink).frame(maxWidth: .infinity, alignment: .leading)
                        Button { withAnimation { milo.store.forget(i) } } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(P.ink3).frame(width: 30, height: 30) }.accessibilityLabel(L("忘掉这条"))
                    }
                }
            }
            .card(18)

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { !countOff }, set: { countOff = !$0 })) { CardTitle(L("把我算进今天的使用人数")) }.tint(P.canopy)
                Text(L("用到米洛的那天，向开发者报一次数，只有三样：是 Mac 还是手机、版本号、界面语言。不带任何编号，看不出是谁，也不含你说的话和屏幕内容。")).font(.system(size: 14.5)).foregroundStyle(P.ink2)
            }
            .card(18)

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(L("留言给开发者"))
                TextField(L("哪里好用，哪里不好用，还想要什么"), text: $letter.text, axis: .vertical).lineLimit(4...10).font(.system(size: 16)).padding(13).background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken)).accessibilityLabel(L("留言"))
                TextField(L("想要回复就留一个，微信、邮箱都行，可以不填"), text: $letter.contact).font(.system(size: 16)).padding(13).background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken)).accessibilityLabel(L("联系方式"))
                Text(letter.said).font(.system(size: 14.5)).foregroundStyle(letter.state == .failed ? P.cutaway : letter.state == .sent ? P.landed : P.ink2)
                Button(letter.state == .sending ? L("正在发…") : L("发送")) { Task { await letter.send() } }.buttonStyle(BigButton()).disabled(!letter.ready)
            }
            .card(18)

            VStack(alignment: .leading, spacing: 6) {
                CardTitle(L("不打开也能叫它"))
                Text(L("在“快捷指令”里能找到“和米洛说话”“交代米洛一件事”，可以放到操作按钮或锁屏上，也可以对 Siri 说。")).font(.system(size: 14.5)).foregroundStyle(P.ink2)
            }
            .card(18)
        }
        .onAppear { (base, key) = (set.base, set.key); showName() }
    }

    private func showName() { called = milo.settings.givenNames[milo.settings.secretary.rawValue] ?? "" }

    private func field(_ name: String, _ hint: String, _ v: Binding<String>) -> some View {
        HStack { Text(name).lineLimit(1).minimumScaleFactor(0.6).frame(width: 64, alignment: .leading); TextField(hint, text: v) }.font(.system(size: 16)).padding(13).background(RoundedRectangle(cornerRadius: 14).fill(P.surfaceSunken))
    }

    private func save() {
        guard let s = Server(base: base, key: key) else { return result = (false, L("地址要以 https:// 开头。")) }
        (milo.settings.base, milo.settings.key, trying) = (base, key, true)
        Task {
            do {
                models = try await Brain.models(s)
                if !models.contains(milo.settings.model), let m = models.first { milo.settings.model = m }
                await milo.look()
                result = (true, L("连上了：\(milo.settings.model)") + (milo.devices.isEmpty ? "" : L("，能派活给\(milo.devices.map(\.name).joined(separator: "、"))")))
            } catch { result = (false, Brain.why(error)) }
            trying = false
        }
    }
}
