import CoreGraphics
import Foundation
import ImageIO
import Metal

/// 一位秘书的三维头像（`shared/secretaries/<人>.head`），由仓库里的 `heads/` 做出来。
/// 约四十多万个三角面；七种表情存成每个点的位移，在显卡上混合。手机版用同一个文件。
public final class HeadModel: @unchecked Sendable {
    struct Info: Decodable {
        let size: Float, crop: [Float], q: Float, verts: Int, live: Int, tris: [Int], raw: Int, shapes: [String]
        let eyeL: [Float], eyeR: [Float], irisRad: [Float], pivot: [Float], wrinkle: [Float], chin: [Float], w: Float
        let sections: [String: [Int]]
    }

    /// 每个点固定的部分 28 字节，会动的点另有 7×8 字节位移。
    static let stride = 28, morphStride = 56

    let info: Info
    let device: MTLDevice
    let points: MTLBuffer, morphs: MTLBuffer, index: MTLBuffer
    let face: MTLTexture, alpha: MTLTexture, wrinkle: MTLTexture, atlas: MTLTexture

    public static func file(_ who: Secretary) -> URL? {
        let u = Bundle.main.resourceURL?.appendingPathComponent("secretaries/\(who.rawValue).head")
        return u.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// 读文件、解压、送进显卡，约零点几秒，别在主线程做。
    public init?(url: URL, device: MTLDevice) {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 8, d.prefix(4) == Data("TSH1".utf8) else { return nil }
        let n = Int(d[4]) | Int(d[5]) << 8 | Int(d[6]) << 16 | Int(d[7]) << 24
        guard n > 0, 8 + n < d.count, let info = try? JSONDecoder().decode(Info.self, from: d.subdata(in: 8..<8 + n)) else { return nil }
        func section(_ k: String) -> Data? {
            guard let s = info.sections[k], s.count == 2, s[0] >= 0, s[1] > 0, 8 + n + s[0] + s[1] <= d.count else { return nil }
            return d.subdata(in: 8 + n + s[0]..<8 + n + s[0] + s[1])
        }
        let faces = info.tris.reduce(0, +)
        guard let mesh = section("mesh"), let raw = try? (mesh as NSData).decompressed(using: .zlib) as Data,
              raw.count == info.raw, info.live <= info.verts, info.tris.count == 3,
              raw.count == info.verts * (7 * 2 + 11) + info.live * 42 + faces * 12,
              let points = device.makeBuffer(length: info.verts * Self.stride, options: .storageModeShared),
              let morphs = device.makeBuffer(length: max(1, info.live) * Self.morphStride, options: .storageModeShared),
              let index = device.makeBuffer(length: faces * 12, options: .storageModeShared)
        else { return nil }
        raw.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            var at = b.bindMemory(to: UInt8.self).baseAddress!
            /// 两字节一列：先全部低字节、再全部高字节，差分后折成正数。
            func col16(_ count: Int, _ out: UnsafeMutableRawPointer, _ stride: Int) {
                var v: UInt16 = 0
                for i in 0..<count {
                    let z = UInt16(at[i]) | UInt16(at[count + i]) << 8
                    v &+= (z >> 1) ^ (0 &- (z & 1))
                    out.storeBytes(of: v, toByteOffset: i * stride, as: UInt16.self)
                }
                at += count * 2
            }
            func col8(_ count: Int, _ out: UnsafeMutableRawPointer, _ stride: Int) {
                var v: UInt8 = 0
                for i in 0..<count {
                    v &+= at[i]
                    out.storeBytes(of: v, toByteOffset: i * stride, as: UInt8.self)
                }
                at += count
            }
            let p = points.contents(), m = morphs.contents()
            for k in [0, 2, 4, 12, 14, 16, 18] { col16(info.verts, p + k, Self.stride) }
            for k in 0..<4 { col8(info.verts, p + 8 + k, Self.stride) }
            for k in 0..<7 { col8(info.verts, p + 20 + k, Self.stride) }
            for k in 0..<21 { col16(info.live, m + (k / 3) * 8 + (k % 3) * 2, Self.morphStride) }
            let c = faces * 3, t = index.contents().bindMemory(to: UInt32.self, capacity: c)
            var v: UInt32 = 0
            for i in 0..<c {
                let z = UInt32(at[i]) | UInt32(at[c + i]) << 8 | UInt32(at[2 * c + i]) << 16 | UInt32(at[3 * c + i]) << 24
                v &+= (z >> 1) ^ (0 &- (z & 1))
                t[i] = v
            }
        }
        guard let queue = device.makeCommandQueue(),
              let face = section("face").flatMap({ Self.texture($0, device, queue) }), let alpha = section("alpha").flatMap({ Self.texture($0, device, queue) }),
              let wrinkle = section("wrinkle").flatMap({ Self.texture($0, device, queue) }), let atlas = section("atlas").flatMap({ Self.texture($0, device, queue) })
        else { return nil }
        self.info = info
        self.device = device
        (self.points, self.morphs, self.index) = (points, morphs, index)
        (self.face, self.alpha, self.wrinkle, self.atlas) = (face, alpha, wrinkle, atlas)
    }

    private static func texture(_ webp: Data, _ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
        guard let s = CGImageSourceCreateWithData(webp as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        let w = i.width, h = i.height, space = CGColorSpace(name: CGColorSpace.sRGB)!
        // 不做颜色换算：像素值原样进显卡。
        let plain = i.colorSpace?.model == .rgb ? i.copy(colorSpace: space) ?? i : i
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = c.data else { return nil }
        c.draw(plain, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d), let b = queue.makeCommandBuffer(), let e = b.makeBlitCommandEncoder() else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        e.generateMipmaps(for: t)
        e.endEncoding()
        b.commit()
        return t
    }
}
