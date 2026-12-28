import Foundation

/// 嘴这一刻的样子：张开、圆唇、咧开，各 0…1。
public struct MouthShape: Equatable, Sendable {
    public var a: Double, o: Double, e: Double
    public init(a: Double = 0, o: Double = 0, e: Double = 0) { (self.a, self.o, self.e) = (a, o, e) }
    public static let shut = MouthShape()
}

/// 从正在播放的声音里听出元音，算出每一刻的口型。什么声音、什么语言都行，不用知道念的是什么字。
/// 判断用的几百个数是拿自己的语音合成念元音练出来的（`heads/voice/train.py`），手机版用同一组。
public final class MouthTrack: @unchecked Sendable {
    public static let shared = MouthTrack()
    static let rate = 16_000.0, size = 512, hop = 320
    private let lock = NSLock()
    private var frames: [(at: Date, shape: MouthShape)] = []
    private var left: [Float] = [], leftAt = Date.distantPast, phase = 0.0, sum: Float = 0, count: Float = 0
    private var peak: Float = 0.03

    public init() {}

    /// 一段 16 位单声道声音，`at` 是它开始响的时刻。接着上一段的话前后连着算。
    public func feed(_ pcm: [Int16], rate: Double, at start: Date) {
        lock.lock()
        defer { lock.unlock() }
        let joined = leftAt.addingTimeInterval(Double(left.count) / Self.rate)
        if abs(start.timeIntervalSince(joined)) > 0.05 { (left, leftAt, phase, sum, count) = ([], start, 0, 0, 0) }
        // 降到 16 kHz：每格里的样点取平均。
        let step = Self.rate / rate
        for s in pcm {
            sum += Float(s) / 32768
            count += 1
            phase += step
            if phase >= 1 {
                left.append(sum / count)
                (sum, count) = (0, 0)
                phase -= 1
            }
        }
        var i = 0
        while i + Self.size <= left.count {
            let at = leftAt.addingTimeInterval((Double(i) + Double(Self.size) / 2) / Self.rate)
            frames.append((at, shape(Array(left[i..<i + Self.size]))))
            i += Self.hop
        }
        left.removeFirst(i)
        leftAt = leftAt.addingTimeInterval(Double(i) / Self.rate)
        let old = Date().addingTimeInterval(-1)
        if let k = frames.firstIndex(where: { $0.at > old }), k > 200 { frames.removeFirst(k) }
    }

    /// 停了：后面的都不要了。
    public func clear() {
        lock.withLock { (frames, left, leftAt) = ([], [], .distantPast) }
    }

    /// 这一刻的口型；没有声音在放就是 nil。
    public func at(_ now: Date = Date()) -> MouthShape? {
        lock.withLock {
            guard let k = frames.lastIndex(where: { $0.at <= now }), now.timeIntervalSince(frames[k].at) < 0.12 else { return nil }
            return frames[k].shape
        }
    }

    func shape(_ x: [Float]) -> MouthShape {
        var power: Float = 0
        for v in x { power += v * v }
        let loud = sqrt(power / Float(x.count))
        peak = max(loud, peak * 0.9985, 0.02)
        let open = min(1, max(0, (loud / peak - 0.07) / 0.5))
        guard open > 0 else { return .shut }
        var e = Self.bands(x)
        let mean = e.reduce(0, +) / Float(e.count)
        for i in e.indices { e[i] -= mean }
        // 嘶嘶的辅音：牙关合着，嘴微微咧开。
        let hiss = e.suffix(4).reduce(0, +) / 4 - e.prefix(4).reduce(0, +) / 4
        if hiss > 1.5 { return MouthShape(a: 0.03, o: 0, e: 0.3 * Double(min(1, open * 1.5))) }
        var p = Self.bias
        for i in e.indices { for k in p.indices { p[k] += e[i] * Self.weights[i][k] } }
        let top = p.max() ?? 0
        for k in p.indices { p[k] = exp(p[k] - top) }
        let all = p.reduce(0, +)
        var m = MouthShape()
        for k in p.indices {
            let w = Double(p[k] / all)
            m.a += w * Self.shapes[k][0]
            m.o += w * Self.shapes[k][1]
            m.e += w * Self.shapes[k][2]
        }
        let g = pow(Double(open), 0.7)
        return MouthShape(a: min(0.9, m.a * g * 1.25), o: min(1, m.o * g * 1.35), e: min(0.9, m.e * g * 1.1))
    }

    /// 18 段对数能量。
    static func bands(_ x: [Float]) -> [Float] {
        var re = [Float](repeating: 0, count: size), im = re
        for i in 0..<size { re[i] = x[i] * window[i] }
        fft(&re, &im)
        return filters.map { f in
            var s: Float = 1e-6
            for (k, w) in f { s += (re[k] * re[k] + im[k] * im[k]) * w }
            return log(s)
        }
    }

    private static let window: [Float] = (0..<size).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(size)) }
    private static let filters: [[(Int, Float)]] = (0..<edges.count - 2).map { i in
        (0...size / 2).compactMap { k in
            let f = Float(k) * Float(rate) / Float(size)
            let w = min((f - edges[i]) / (edges[i + 1] - edges[i]), (edges[i + 2] - f) / (edges[i + 2] - edges[i + 1]))
            return w > 0 ? (k, w) : nil
        }
    }

    static func fft(_ re: inout [Float], _ im: inout [Float]) {
        let n = re.count
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        var len = 2
        while len <= n {
            let a = -2 * Float.pi / Float(len)
            for i in Swift.stride(from: 0, to: n, by: len) {
                for k in 0..<len / 2 {
                    let c = cos(a * Float(k)), s = sin(a * Float(k)), p = i + k, q = p + len / 2
                    let x = re[q] * c - im[q] * s, y = re[q] * s + im[q] * c
                    (re[q], im[q]) = (re[p] - x, im[p] - y)
                    (re[p], im[p]) = (re[p] + x, im[p] + y)
                }
            }
            len <<= 1
        }
    }

    // MARK: 练出来的数（train.py 写的，别手改）。元音依次是 a o e i u v ei n

    static let edges: [Float] = [120, 222.59, 338.01, 467.87, 613.98, 778.36, 963.32, 1171.41, 1405.53, 1668.95, 1965.32, 2298.77, 2673.93, 3096.03, 3570.94, 4105.26, 4706.42, 5382.8, 6143.8, 7000]
    static let bias: [Float] = [0.6752, -1.357, 1.4219, 1.4687, -1.2027, -0.1163, 1.9807, -2.8704]
    static let weights: [[Float]] = [
        [0.2181, -0.1348, -0.0948, 0.0185, -0.0659, -0.0448, -0.1169, 0.2206],
        [-0.2064, -0.0016, -0.052, 0.209, 0.5184, 0.188, -0.5638, -0.0917],
        [-0.7081, 0.203, 0.4015, -0.0142, -0.1036, -0.0057, 0.408, -0.1809],
        [0.1592, 0.0329, 0.367, -0.2075, -0.0152, -0.2806, 0.2008, -0.2566],
        [0.0426, 0.2803, -0.5992, -0.1303, 0.3912, -0.1282, 0.1155, 0.0281],
        [0.0573, 0.369, -0.3764, 0.0871, -0.1313, -0.2766, -0.1127, 0.3835],
        [0.3917, 0.294, 0.6649, -0.2453, 0.0025, -0.1358, -0.6022, -0.3697],
        [0.2456, -0.277, 0.3954, 0.0648, -0.0472, -0.4135, 0.0552, -0.0233],
        [-0.1, -0.3904, 0.1883, -0.3944, -0.3265, 0.2866, 0.2151, 0.5212],
        [0.026, -0.1777, -0.4803, 0.2846, 0.037, 0.251, 0.127, -0.0676],
        [-0.0454, -0.2779, -0.3252, -0.1412, -0.114, 0.5444, 0.2383, 0.121],
        [-0.3655, -0.2644, 0.0657, -0.0424, -0.5047, 0.4254, 0.3508, 0.335],
        [0.5607, -0.0307, 0.2173, -0.0198, 0.0537, -0.467, -0.223, -0.0912],
        [-0.28, 0.0462, 0.1945, 0.7816, -0.2028, -0.3442, 0.5168, -0.7121],
        [0.1305, 0.0905, -0.0056, 0.0832, -0.1379, 0.147, 0.0714, -0.3792],
        [-0.08, -0.0621, 0.2731, 0.3493, 0.2809, -0.0204, 0.0493, -0.7901],
        [-0.292, 0.1765, 0.0679, -0.1394, -0.1415, 0.0925, -0.2837, 0.5197],
        [0.0195, 0.3211, -0.0615, -0.2976, 0.354, -0.4491, -0.1945, 0.3081],
    ]
    /// 每个元音的张嘴、圆唇、咧嘴。
    static let shapes: [[Double]] = [[0.8, 0, 0.05], [0.18, 0.7, 0], [0.3, 0.05, 0.3], [0.06, 0, 0.75], [0.05, 0.95, 0], [0.04, 0.8, 0.1], [0.28, 0, 0.5], [0.1, 0, 0.1]]
}
