import Foundation

/// 米洛自己的音量：说话、唱歌、试听都听它的，电脑的总音量不动。
public final class OwnVolume: ObservableObject {
    public static let shared = OwnVolume()
    static let key = "ownVolume", changed = Notification.Name("ai.milo.volume")

    /// 0–1。
    @Published public var level: Double {
        didSet {
            UserDefaults.standard.set(level, forKey: Self.key)
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
    }
    private var before = 0.6

    init() { level = Self.stored }

    /// 静音；再按一次回到原来那么响。
    public func toggle() {
        if level > 0 { (before, level) = (level, 0) } else { level = before }
    }

    public var icon: String {
        level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    private static var stored: Double { min(1, max(0, UserDefaults.standard.object(forKey: key) as? Double ?? 1)) }

    /// 该放多响，哪个线程都能问。平方：滑块拉到一半，听起来才像一半。
    static var gain: Float { Float(stored * stored) }
}

/// 正在放的也跟着变：建的时候设一次，以后音量一动就再设。
final class VolumeTie {
    private let token: NSObjectProtocol
    init(_ set: @escaping (Float) -> Void) {
        set(OwnVolume.gain)
        token = NotificationCenter.default.addObserver(forName: OwnVolume.changed, object: nil, queue: nil) { _ in set(OwnVolume.gain) }
    }
    deinit { NotificationCenter.default.removeObserver(token) }
}
