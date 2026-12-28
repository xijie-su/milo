import SwiftUI

/// 每位秘书有自己的一束光：头像圈里的底色、背后的那片颜色都从这里来。手机版 `ui/theme/Stage.kt` 用同一组数。
extension Secretary {
    struct Light {
        let top: UInt32, mid: UInt32, topDark: UInt32, midDark: UInt32, ringTop: UInt32, ringLow: UInt32
    }

    var hues: Light {
        switch self {
        case .yaoguang: return Light(top: 0xF6D3D8, mid: 0xFBE9E0, topDark: 0x4A2735, midDark: 0x201418, ringTop: 0xFFF1EE, ringLow: 0xEBB9BC)
        case .tianxuan: return Light(top: 0xBFE8DD, mid: 0xE6F4E8, topDark: 0x144538, midDark: 0x0E1C18, ringTop: 0xF0FBF6, ringLow: 0x9BD3C3)
        case .kaiyang: return Light(top: 0xC7DAF5, mid: 0xE6EEF9, topDark: 0x1E3558, midDark: 0x101722, ringTop: 0xF1F6FE, ringLow: 0xA5C1E8)
        case .yuheng: return Light(top: 0xF5DBB0, mid: 0xFBF1DD, topDark: 0x4C371B, midDark: 0x1D1812, ringTop: 0xFFF8EA, ringLow: 0xE5C588)
        case .freya: return Light(top: 0xBEE3F2, mid: 0xE6F5F8, topDark: 0x123F52, midDark: 0x0D1A20, ringTop: 0xF0FAFD, ringLow: 0x98CBE0)
        case .clara: return Light(top: 0xDCD3F0, mid: 0xF1ECF8, topDark: 0x352B52, midDark: 0x181523, ringTop: 0xF8F5FD, ringLow: 0xC0B2E0)
        case .oscar: return Light(top: 0xF0C9C0, mid: 0xF9E6E0, topDark: 0x4F261F, midDark: 0x201311, ringTop: 0xFEF3F0, ringLow: 0xE0A699)
        case .felix: return Light(top: 0xD6E5B4, mid: 0xF0F5DF, topDark: 0x34431A, midDark: 0x171C10, ringTop: 0xF9FCEF, ringLow: 0xB9CF8A)
        }
    }

    public var light: (top: Color, low: Color) { (Color(hex: hues.ringTop), Color(hex: hues.ringLow)) }
}

/// 秘书身后的光：上面偏左一束，右边一束暖一点的，往下化进页面底色里。
public struct StageLight: View {
    let who: Secretary
    /// 光有多亮：对话里收着，只剩一点。
    var strength: Double
    @Environment(\.colorScheme) private var scheme

    public init(_ who: Secretary, strength: Double = 1) { (self.who, self.strength) = (who, strength) }

    public var body: some View {
        GeometryReader { g in
            let h = who.hues, dark = scheme == .dark, w = g.size.width, r = max(w * 0.95, g.size.height * 0.52)
            let a = Color(hex: dark ? h.topDark : h.top), b = Color(hex: dark ? h.midDark : h.mid)
            ZStack {
                Theme.Palette.ground
                ZStack {
                    LinearGradient(colors: [b, b.opacity(0)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.8))
                    RadialGradient(colors: [a, a.opacity(0)], center: .init(x: 0.24, y: 0.05), startRadius: 0, endRadius: r)
                    RadialGradient(colors: [a.opacity(0.75), a.opacity(0)], center: .init(x: 0.95, y: 0.34), startRadius: 0, endRadius: r * 0.7)
                }
                .opacity(strength)
            }
        }
        .ignoresSafeArea()
        .animation(Theme.Motion.soft, value: who)
        .animation(Theme.Motion.soft, value: strength)
        .accessibilityHidden(true)
    }
}

extension View {
    /// 浮在光上面的玻璃：新系统用系统自己的玻璃，老系统用半透明材质。
    @ViewBuilder public func glass<S: Shape>(_ shape: S, tint: Color? = nil) -> some View {
        if SystemLook.lessClear || SystemLook.moreContrast || ProcessInfo.processInfo.environment["FREEFALL_SOLID"] == "1" {
            background(shape.fill(tint ?? Theme.Palette.surface)).overlay(shape.stroke(Theme.Palette.hairlineStrong, lineWidth: 1))
        } else if #available(iOS 26, macOS 26, *) {
            glassEffect(tint.map { .regular.tint($0) } ?? .regular, in: shape)
        } else {
            background { shape.fill(.ultraThinMaterial).overlay(shape.fill(tint ?? Theme.Palette.surface.opacity(0.45))) }
                .overlay(shape.stroke(.white.opacity(0.35), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        }
    }

    /// 一张卡片：白底、大圆角、一层很轻的影子，不画边框。
    public func card(_ padding: CGFloat = 16, radius: CGFloat = 22, fill: Color = Theme.Palette.surface) -> some View {
        self.padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
                .shadow(color: .black.opacity(0.05), radius: 12, y: 4))
    }
}
