#if canImport(FreefallCore)
import FreefallCore
#endif
import SwiftUI

/// 米洛的八位秘书。手机版 `ui/theme/Buddy.kt` 用同一套图、同样的叫法。
/// 每人三张平面图（平时、闭眼、说话）和一个三维头（`HeadModel`），在 app 包的 Resources/secretaries 里。
public enum Secretary: String, CaseIterable, Identifiable, Sendable {
    case yaoguang, tianxuan, kaiyang, yuheng, freya, clara, oscar, felix

    public var id: String { rawValue }
    /// 用户起的名字，没起就是原来的。
    public var name: String { GivenName.all()[rawValue] ?? born }
    public var born: String { ["yaoguang": L("安娜"), "tianxuan": L("艾琳"), "kaiyang": L("里昂"), "yuheng": L("伊森"),
                                 "freya": L("芙蕾雅"), "clara": L("克拉拉"), "oscar": L("奥斯卡"), "felix": L("菲利克斯")][rawValue]! }
    public var about: String { ["yaoguang": L("温婉周到"), "tianxuan": L("干练利落"), "kaiyang": L("沉稳可靠"), "yuheng": L("儒雅细致"),
                                  "freya": L("明快开朗"), "clara": L("从容优雅"), "oscar": L("稳重绅士"), "felix": L("随和温暖")][rawValue]! }
    /// 选了谁就先用谁的声音，之后还能单独换。
    public var voice: String { ["yaoguang": "gentle", "tianxuan": "bright", "kaiyang": "calm", "yuheng": "butler",
                                  "freya": "bright", "clara": "gentle", "oscar": "deep", "felix": "warm"][rawValue]! }

    public static let key = "secretary"
    /// 默认的声音是沉稳男声，所以默认是里昂。
    public static let first = Secretary.kaiyang
    public static func saved(_ d: UserDefaults = .standard) -> Secretary { Secretary(rawValue: d.string(forKey: key) ?? "") ?? first }

    public enum Face: String, Sendable { case base, blink, talk }

    @MainActor private static var loaded: [String: PlatformImage] = [:]
    @MainActor public func image(_ face: Face) -> PlatformImage? {
        let file = "\(rawValue)_\(face.rawValue)"
        if let i = Self.loaded[file] { return i }
        guard let u = Bundle.main.resourceURL?.appendingPathComponent("secretaries/\(file).webp"), let i = PlatformImage(contentsOfFile: u.path) else { return nil }
        Self.loaded[file] = i
        return i
    }
}

/// 圆圈里的半身像，头发从圈上沿探出来一点。`side` 是圈的直径。
public struct PortraitView: View {
    let who: Secretary
    let side: CGFloat
    /// 眼睛闭上几分、嘴张开几分：0…1。
    var closed: Double, talk: Double
    var ring: Color?
    /// 只画圆圈，不画人：三维头像盖在上面时用。
    var bare = false

    public init(_ who: Secretary, side: CGFloat, closed: Double = 0, talk: Double = 0, ring: Color? = Theme.Palette.gold, bare: Bool = false) {
        self.who = who
        self.side = side
        self.closed = closed
        self.talk = talk
        self.ring = ring
        self.bare = bare
    }

    public var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [who.light.top, who.light.low], startPoint: .top, endPoint: .bottom))
            if let ring { Circle().strokeBorder(ring, lineWidth: max(1, side * 0.028)) }
            ZStack {
                face(.base)
                if closed > 0 { face(.blink).opacity(closed) }
                if talk > 0 { face(.talk).opacity(talk) }
            }
            .frame(width: side * 1.18, height: side * 1.18)
            .offset(y: -side * 0.015)
            .frame(width: side, height: side)
            .opacity(bare ? 0 : 1)
            .mask { PopOut(inset: ring == nil ? 0 : max(1, side * 0.028)) }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func face(_ f: Secretary.Face) -> some View {
        if let i = who.image(f) {
            Image(platform: i).resizable().interpolation(.high).scaledToFit()
        } else if f == .base {
            Image(systemName: "person.fill").resizable().scaledToFit().foregroundStyle(Theme.Palette.canopy).padding(side * 0.3)
        }
    }

    /// 下半边按圆圈裁，上半边放开，头发才能探出来。
    struct PopOut: Shape {
        let inset: CGFloat
        func path(in r: CGRect) -> Path {
            let c = r.insetBy(dx: inset, dy: inset)
            return Path { p in
                p.move(to: CGPoint(x: c.minX, y: c.midY))
                p.addArc(center: CGPoint(x: c.midX, y: c.midY), radius: c.width / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                p.addLine(to: CGPoint(x: c.maxX, y: r.minY - r.height * 0.2))
                p.addLine(to: CGPoint(x: c.minX, y: r.minY - r.height * 0.2))
                p.closeSubpath()
            }
        }
    }
}
