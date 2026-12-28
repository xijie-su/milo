import SwiftUI

/// 米洛的标志：一笔写成的 M，中间弯成微笑，托着一颗星光。菜单栏、程序图标和手机上都是它，画在 100×100 的格子里。
public enum Mark {
    /// M 的一笔。手机版 `drawable/ic_*.xml` 里是同一条线。
    public static let line = Path { p in
        p.move(to: CGPoint(x: 14, y: 84))
        p.addLine(to: CGPoint(x: 14, y: 34))
        p.addQuadCurve(to: CGPoint(x: 86, y: 34), control: CGPoint(x: 50, y: 100))
        p.addLine(to: CGPoint(x: 86, y: 84))
    }

    public static let star = CGPoint(x: 50, y: 31)

    /// 四个尖的星光。
    public static func spark(_ r: CGFloat) -> Path {
        let c = star, k = r * 0.27
        return Path { p in
            for i in 0..<4 {
                let a = Double(i) * .pi / 2 - .pi / 2, b = a + .pi / 4
                let tip = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)), dip = CGPoint(x: c.x + k * cos(b), y: c.y + k * sin(b))
                i == 0 ? p.move(to: tip) : p.addLine(to: tip)
                p.addLine(to: dip)
            }
            p.closeSubpath()
        }
    }
}
