import SwiftUI

// 电脑版和苹果手机版共用这个文件夹；两边不一样的地方都收在这里。
#if os(macOS)
import AppKit
public typealias PlatformColor = NSColor
public typealias PlatformImage = NSImage
public typealias PlatformView = NSView
#else
import UIKit
public typealias PlatformColor = UIColor
public typealias PlatformImage = UIImage
public typealias PlatformView = UIView
#endif

extension PlatformColor {
    public convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let (r, g, b) = (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
        #if os(macOS)
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
        #else
        self.init(red: r, green: g, blue: b, alpha: alpha)
        #endif
    }
}

extension Color {
    public init(hex: UInt32, alpha: CGFloat = 1) { self.init(PlatformColor(hex: hex, alpha: alpha)) }

    /// 浅色、深色各一个值，跟着系统换。
    public static func dynamic(_ light: UInt32, _ dark: UInt32, la: CGFloat = 1, da: CGFloat = 1) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { app in
            let isDark = app.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            return isDark ? NSColor(hex: dark, alpha: da) : NSColor(hex: light, alpha: la)
        })
        #else
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: da) : UIColor(hex: light, alpha: la) })
        #endif
    }
}

extension Image {
    init(platform: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platform)
        #else
        self.init(uiImage: platform)
        #endif
    }
}

/// 系统里“减弱动态效果”“增强对比度”“降低透明度”开没开。
enum SystemLook {
    #if os(macOS)
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var moreContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    static var lessClear: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    #else
    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    static var moreContrast: Bool { UIAccessibility.isDarkerSystemColorsEnabled }
    static var lessClear: Bool { UIAccessibility.isReduceTransparencyEnabled }
    #endif
}
