#if canImport(FreefallCore)
import FreefallCore
#endif
import SwiftUI

/// 米洛的样子。每一种颜色、字号，
/// 圆角、动画都从这里来；手机版 `ui/theme/Theme.kt` 用同一组颜色。
public enum Theme {
    static func dynamic(_ light: UInt32, _ dark: UInt32, la: CGFloat = 1, da: CGFloat = 1) -> Color { .dynamic(light, dark, la: la, da: da) }

    public enum Palette {
        /// 翡翠：按钮、开关、选中的东西。
        public static let canopy = dynamic(0x0B7A5E, 0x4FD1A8)
        public static let canopyHi = dynamic(0x1FA47E, 0x8CE8CB)
        public static let canopyDeep = dynamic(0x07503F, 0x2A9A7A)
        public static let canopySoft = dynamic(0x0B7A5E, 0x4FD1A8, la: 0.10, da: 0.16)
        /// 写在翡翠底上的字。
        public static let onCanopy = dynamic(0xFFFFFF, 0x04211A)
        /// 点缀的淡金：头像的圈、标志。不拿来写字。
        public static let gold = dynamic(0xBF9A52, 0xE0C284)
        public static let sky = dynamic(0x3478C9, 0x84BDF5)
        public static let hold = dynamic(0xE08A1E, 0xFFB454)
        public static let holdDeep = dynamic(0xB4660B, 0xE59A38)
        public static let cutaway = dynamic(0xD33F35, 0xFF7F73)
        public static let landed = dynamic(0x12996A, 0x45D49B)
        public static let ink = dynamic(0x101C19, 0xF1F6F4)
        public static let ink2 = dynamic(0x51605B, 0xAAB7B2)
        public static let ink3 = dynamic(0x84918C, 0x72807B)
        public static let hairline = dynamic(0x101C19, 0xFFFFFF, la: 0.08, da: 0.08)
        public static let hairlineStrong = dynamic(0x101C19, 0xFFFFFF, la: 0.14, da: 0.16)
        /// 整页的底、浮在上面的卡片、卡片里凹下去的地方。
        public static let ground = dynamic(0xF3F7F5, 0x0C1010)
        public static let surface = dynamic(0xFFFFFF, 0x1A1F1F)
        public static let surfaceSunken = dynamic(0xEFF4F2, 0x101414)
        public static let materialTint = dynamic(0xFFFFFF, 0x1A1F1F, la: 0.72, da: 0.78)
        public static let stratos = Color(hex: 0x07201A)
    }

    public enum Gradient {
        public static func colors(for s: BuddyState) -> [Color] {
            switch s {
            case .waiting, .paused: return [Palette.hold.opacity(0.85), Palette.hold, Palette.holdDeep]
            case .error: return [Palette.cutaway.opacity(0.85), Palette.cutaway, Palette.cutaway]
            default: return [Palette.canopyHi, Palette.canopy, Palette.canopyDeep]
            }
        }
        public static func body(for s: BuddyState) -> LinearGradient {
            LinearGradient(colors: colors(for: s), startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        /// Altitude: high (cool) to horizon (warm), for onboarding art.
        public static let altitude = LinearGradient(
            colors: [Color(hex: 0x8CCFD2), Color(hex: 0xC9E6E2), Color(hex: 0xF3EBD3), Color(hex: 0xF6D2A6)],
            startPoint: .top, endPoint: .bottom)
    }

    public enum Typography {
        public static let display = Font.system(size: 27, weight: .bold)
        public static let title = Font.system(size: 15, weight: .semibold)
        public static let headline = Font.system(size: 13, weight: .semibold)
        public static let body = Font.system(size: 13)
        public static let bubble = Font.system(size: 13.5, weight: .medium)
        public static let label = Font.system(size: 12, weight: .semibold)
        public static let callout = Font.system(size: 12)
        public static let caption = Font.system(size: 11, weight: .medium)
        public static let mono = Font.system(size: 11, design: .monospaced)
        public static let monoStrong = Font.system(size: 11, weight: .semibold, design: .monospaced)
    }

    public enum Radius {
        public static let bubble: CGFloat = 18, popover: CGFloat = 22, window: CGFloat = 14, card: CGFloat = 16
        public static let field: CGFloat = 14, button: CGFloat = 10, segment: CGFloat = 9, keycap: CGFloat = 7
    }

    public enum Space {
        public static let s4: CGFloat = 4, s6: CGFloat = 6, s8: CGFloat = 8, s12: CGFloat = 12
        public static let s16: CGFloat = 16, s20: CGFloat = 20, s24: CGFloat = 24, s32: CGFloat = 32
        public static let popoverPadding: CGFloat = 14
    }

    public enum Motion {
        public static var reduce: Bool { SystemLook.reduceMotion }
        static func spring(_ r: Double, _ d: Double) -> Animation {
            reduce ? .easeOut(duration: 0.2) : .spring(response: r, dampingFraction: d)
        }
        public static var snappy: Animation { spring(0.28, 0.82) }
        public static var buddy: Animation { spring(0.42, 0.72) }
        public static var soft: Animation { spring(0.55, 0.90) }
        public static var pop: Animation { spring(0.32, 0.60) }
    }

    public enum Duration {
        public static let micro = 0.12, fast = 0.18, base = 0.24, slow = 0.40
    }

    public enum Buddy {
        public static let size: CGFloat = 28
        public static let tip = CGPoint(x: 3, y: 3)
        public static let tipToCenter = CGSize(width: 13, height: 13)
        public static let restOffset = CGSize(width: 24, height: 20)
        public static let breathPeriod: Double = 3.6
        public static func flightDuration(_ d: CGFloat) -> Double { min(max(Double(d) / 900, 0.55), 1.2) / speed.factor }

        /// How fast the companion glides to a target (Settings > Drawings).
        public enum Speed: String, CaseIterable, Sendable {
            case slow, normal, fast
            public var factor: Double { self == .slow ? 0.65 : self == .fast ? 1.6 : 1 }
        }
        nonisolated(unsafe) public static var speed: Speed = .normal
        public static func arcLift(_ d: CGFloat) -> CGFloat { min(d * 0.22, 110) }
        public static let trailSamples = 12
        public static let trailStep: Double = 0.022
        public static let maxTilt: Double = 40
        public static let pillGap: CGFloat = 22
    }

    public enum Accessibility {
        public static var increaseContrast: Bool { SystemLook.moreContrast }
        public static var reduceTransparency: Bool { SystemLook.lessClear }
    }
}

/// What the Drop shows. One mapping from protocol labels, in one place.
public enum BuddyState: String, CaseIterable, Sendable {
    case idle, listening, thinking, working, waiting, paused, error, done

    public init(label: String) {
        switch label {
        case "Listening": self = .listening
        case "Thinking": self = .thinking
        case "Working": self = .working
        case "Paused": self = .paused
        case "Waiting for you": self = .waiting
        default: self = .idle
        }
    }

    /// 本机定制：界面上显示的中文；协议和测试里仍用英文原词。
    public static func shown(_ text: String) -> String {
        ["Listening": L("在听"), "Thinking": L("在想"), "Working": L("正在操作"), "Waiting for you": L("等你确认"),
         "Paused": L("已暂停"), "Error": L("出错了"), "Done": L("做好了")][text] ?? text
    }

    public var word: String {
        switch self {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .working: return "Working"
        case .waiting: return "Waiting for you"
        case .paused: return "Paused"
        case .error: return "Error"
        case .done: return "Done"
        }
    }

    public var dot: Color {
        switch self {
        case .waiting, .paused: return Theme.Palette.hold
        case .error: return Theme.Palette.cutaway
        case .done: return Theme.Palette.landed
        default: return Theme.Palette.canopy
        }
    }
}

/// Material that honours Reduce Transparency and Increase Contrast.
public struct FloatingSurface<S: Shape>: ViewModifier {
    let shape: S
    let material: Material
    public func body(content: Content) -> some View {
        let solid = Theme.Accessibility.reduceTransparency || Theme.Accessibility.increaseContrast
            || ProcessInfo.processInfo.environment["FREEFALL_SOLID"] == "1"
        content
            .background {
                if solid {
                    shape.fill(Theme.Palette.surface)
                } else {
                    shape.fill(material).overlay(shape.fill(Theme.Palette.materialTint))
                }
            }
            .overlay(shape.stroke(Theme.Accessibility.increaseContrast ? Theme.Palette.ink.opacity(0.35) : Theme.Palette.hairline,
                                  lineWidth: Theme.Accessibility.increaseContrast ? 1 : 0.5))
            .shadow(color: .black.opacity(0.16), radius: 9, y: 6)
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
    }
}

extension View {
    public func floatingSurface<S: Shape>(_ shape: S, material: Material = .ultraThinMaterial) -> some View {
        modifier(FloatingSurface(shape: shape, material: material))
    }
}
