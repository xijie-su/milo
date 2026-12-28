// 画出程序图标：墨绿底上象牙白的 M，托着一颗金色星光（形状在 Mark.swift）。
// 用法（在 app/ 下）：
//   swiftc -parse-as-library -O scripts/make_icon.swift Sources/FreefallClient/UI/Mark.swift -o /tmp/make_icon
//   /tmp/make_icon Resources/AppIcon.icns [预览.png]
import AppKit
import SwiftUI

struct Icon: View {
    static func c(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Self.c(0x2A7C6A), Self.c(0x14493D), Self.c(0x0A241E)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { g, size in
                let k = size.width / 100 * 0.66
                g.translateBy(x: size.width * 0.5 - 50 * k, y: size.height * 0.5 - 48 * k)
                g.scaleBy(x: k, y: k)
                let sun = Mark.star
                g.fill(Path(ellipseIn: CGRect(x: sun.x - 36, y: sun.y - 36, width: 72, height: 72)),
                       with: .radialGradient(Gradient(colors: [Self.c(0xF3D692).opacity(0.5), .clear]), center: sun, startRadius: 0, endRadius: 36))
                g.stroke(Mark.line, with: .linearGradient(Gradient(colors: [Self.c(0xFFFDF6), Self.c(0xE9DDC0)]), startPoint: CGPoint(x: 20, y: 24), endPoint: CGPoint(x: 80, y: 90)),
                         style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                g.fill(Mark.spark(23), with: .linearGradient(Gradient(colors: [Self.c(0xFFF3CF), Self.c(0xE3BC66)]), startPoint: CGPoint(x: sun.x, y: sun.y - 22), endPoint: CGPoint(x: sun.x, y: sun.y + 22)))
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom), lineWidth: 4)
        }
        .frame(width: 824, height: 824)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@main @MainActor enum Make {
    static func png(_ px: Int) -> Data {
        let r = ImageRenderer(content: Icon())
        r.scale = CGFloat(px) / 1024
        return NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
    }

    static func main() throws {
        let args = CommandLine.arguments
        let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("milo-\(ProcessInfo.processInfo.processIdentifier).iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: set) }
        for pt in [16, 32, 128, 256, 512] {
            try png(pt).write(to: set.appendingPathComponent("icon_\(pt)x\(pt).png"))
            try png(pt * 2).write(to: set.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
        }
        if args.count > 2 { try png(512).write(to: URL(fileURLWithPath: args[2])) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        p.arguments = ["-c", "icns", set.path, "-o", args.count > 1 ? args[1] : "Resources/AppIcon.icns"]
        try p.run()
        p.waitUntilExit()
        exit(p.terminationStatus)
    }
}
