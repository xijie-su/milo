import CoreGraphics
import Foundation
import Metal
import simd

/// 头这一刻的样子。表情各 0…1，角度按度算（向右、向下、顺时针为正）。
public struct HeadPose: Equatable, Sendable {
    /// 张嘴、圆唇、咧嘴、微笑、惊讶、担心、闭眼。
    public var a = 0.0, o = 0.0, e = 0.0, smile = 0.0, surprise = 0.0, worry = 0.0, blink = 0.0
    public var yaw = 0.0, pitch = 0.0, roll = 0.0
    /// 眼珠相对脸的方向。
    public var gazeX = 0.0, gazeY = 0.0
    public init() {}
    var weights: [Float] { [a, o, e, smile, surprise, worry, blink].map { Float(min(1.1, max(0, $0))) } }
}

/// 把 `HeadModel` 画出来。画法和 `heads/src/preview.py` 一致，手机版是同一套式子。
final class HeadRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let solid: MTLRenderPipelineState, veil: MTLRenderPipelineState
    private let write: MTLDepthStencilState, test: MTLDepthStencilState
    static let samples = 4
    static let format = MTLPixelFormat.bgra8Unorm

    init?(device: MTLDevice) {
        guard let q = device.makeCommandQueue(), let lib = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        func pipe(_ blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "headVertex")
            d.fragmentFunction = lib.makeFunction(name: "headFragment")
            d.rasterSampleCount = Self.samples
            d.depthAttachmentPixelFormat = .depth32Float
            let c = d.colorAttachments[0]!
            c.pixelFormat = Self.format
            c.isBlendingEnabled = blend
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        func depth(_ write: Bool) -> MTLDepthStencilState? {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = .less
            d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)
        }
        guard let solid = pipe(false), let veil = pipe(true), let write = depth(true), let test = depth(false) else { return nil }
        self.device = device
        queue = q
        (self.solid, self.veil, self.write, self.test) = (solid, veil, write, test)
    }

    /// 和 shader 里的 `U` 一一对应。
    struct Uniforms {
        var turn: simd_float3x3, gaze: simd_float3x3
        var pivot: SIMD4<Float>, eyeL: SIMD4<Float>, eyeR: SIMD4<Float>  // eye 的 w：瞳仁半径
        var box: SIMD4<Float>  // 画面中心 x、y，半边长，毛边
        var clip: SIMD4<Float>  // 圆圈中心 x、y，半径（0 = 不裁）
        var wrinkle: SIMD4<Float>
        var w0: SIMD4<Float>, w1: SIMD4<Float>  // 七种表情；w1.w = 嘴里亮不亮
        var misc: SIMD4<Float>  // 画布边长、眼球后退、每像素格数、会动的点数
    }

    static func turn(yaw: Double, pitch: Double, roll: Double) -> simd_float3x3 {
        func r(_ d: Double) -> (Float, Float) { (Float(cos(d * .pi / 180)), Float(sin(d * .pi / 180))) }
        let (cy, sy) = r(yaw), (cp, sp) = r(pitch), (cr, sr) = r(roll)
        let y = simd_float3x3(rows: [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]), p = simd_float3x3(rows: [[1, 0, 0], [0, cp, sp], [0, -sp, cp]])
        return simd_float3x3(rows: [[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]]) * p * y
    }

    /// `box`：画原图坐标里的哪一块（中心和半边长）；`clip`：下半边裁到这个圆里。
    static func uniforms(_ m: HeadModel, _ p: HeadPose, box: SIMD3<Float>, clip: SIMD3<Float> = .zero) -> Uniforms {
        let i = m.info, w = p.weights
        func v(_ a: [Float], _ w: Float = 0) -> SIMD4<Float> { SIMD4(a[0], a[1], a[2], w) }
        let open = min(1, max(0, (w[0] + 0.6 * w[2] + 0.3 * w[1]) / 0.3)), lit = 0.42 + 0.58 * open * open * (3 - 2 * open)
        return Uniforms(turn: turn(yaw: p.yaw, pitch: p.pitch, roll: p.roll), gaze: turn(yaw: p.gazeX, pitch: p.gazeY, roll: 0),
                        pivot: v(i.pivot), eyeL: v(i.eyeL, i.irisRad[0]), eyeR: v(i.eyeR, i.irisRad[1]),
                        box: SIMD4(box.x, box.y, box.z, 0), clip: SIMD4(clip.x, clip.y, clip.z, 0),
                        wrinkle: SIMD4(i.wrinkle[0], i.wrinkle[1], i.wrinkle[2], i.wrinkle[3]),
                        w0: SIMD4(w[0], w[1], w[2], w[3]), w1: SIMD4(w[4], w[5], w[6], lit),
                        misc: SIMD4(i.size, 4 * w[6] + 12 * w[6] * (1 - min(1, w[6])), i.q, Float(i.live)))
    }

    func draw(_ m: HeadModel, _ u: Uniforms, _ e: MTLRenderCommandEncoder) {
        var u = u
        e.setVertexBuffer(m.points, offset: 0, index: 0)
        e.setVertexBuffer(m.morphs, offset: 0, index: 1)
        e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        for (i, t) in [m.face, m.alpha, m.wrinkle, m.atlas].enumerated() { e.setFragmentTexture(t, index: i) }
        let body = m.info.tris[0] + m.info.tris[1]
        for (pipe, depth, from, count) in [(solid, write, 0, body), (veil, test, body, m.info.tris[2])] where count > 0 {
            e.setRenderPipelineState(pipe)
            e.setDepthStencilState(depth)
            e.drawIndexedPrimitives(type: .triangle, indexCount: count * 3, indexType: .uint32, indexBuffer: m.index, indexBufferOffset: from * 12)
        }
    }

    /// 不上屏，直接出一张图：测试和设置页的小图用。
    func image(_ m: HeadModel, _ p: HeadPose, box: SIMD3<Float>, clip: SIMD3<Float> = .zero, pixels: Int) -> CGImage? {
        func tex(_ f: MTLPixelFormat, _ samples: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: pixels, height: pixels, mipmapped: false)
            d.usage = .renderTarget
            if samples > 1 { (d.textureType, d.sampleCount, d.storageMode) = (.type2DMultisample, samples, .private) } else { d.storageMode = .shared }
            return device.makeTexture(descriptor: d)
        }
        guard let ms = tex(Self.format, Self.samples), let out = tex(Self.format, 1), let z = tex(.depth32Float, Self.samples), let b = queue.makeCommandBuffer() else { return nil }
        let r = MTLRenderPassDescriptor()
        r.colorAttachments[0].texture = ms
        r.colorAttachments[0].resolveTexture = out
        r.colorAttachments[0].loadAction = .clear
        r.colorAttachments[0].storeAction = .multisampleResolve
        r.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        r.depthAttachment.texture = z
        r.depthAttachment.loadAction = .clear
        r.depthAttachment.storeAction = .dontCare
        r.depthAttachment.clearDepth = 1
        guard let e = b.makeRenderCommandEncoder(descriptor: r) else { return nil }
        draw(m, Self.uniforms(m, p, box: box, clip: clip), e)
        e.endEncoding()
        b.commit()
        b.waitUntilCompleted()
        guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), let bytes = c.data else { return nil }
        out.getBytes(bytes, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0)
        return c.makeImage()
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct P { packed_short4 p; packed_char4 n; packed_ushort2 uv0, uv1; packed_uchar4 c, m; };
    struct M { packed_short4 d[7]; };
    struct U { float3x3 turn, gaze; float4 pivot, eyeL, eyeR, box, clip, wrinkle, w0, w1, misc; };
    struct F { float4 at [[position]]; float2 uv0, uv1, eye, xy; float4 col; float3 n, nr; float mask, front; float mode [[flat]]; };

    vertex F headVertex(uint i [[vertex_id]], const device P *ps [[buffer(0)]], const device M *ms [[buffer(1)]], constant U &u [[buffer(2)]]) {
        P q = ps[i];
        float3 p = float3(short4(q.p).xyz) / u.misc.z, n = float3(char4(q.n).xyz) / 127;
        float hw = char4(q.n).w / 127.0;
        if (float(i) < u.misc.w) {
            float w[7] = {u.w0.x, u.w0.y, u.w0.z, u.w0.w, u.w1.x, u.w1.y, u.w1.z};
            for (int k = 0; k < 7; k++) if (w[k] > 0) p += float3(short4(ms[i].d[k]).xyz) * (w[k] / u.misc.z);
        }
        F o;
        uchar4 m = uchar4(q.m);
        o.eye = 0;
        if (m.x == 3 || m.x == 4) {
            float4 c = m.x == 3 ? u.eyeL : u.eyeR;
            p = u.gaze * (p - c.xyz) + c.xyz;
            n = u.gaze * n;
            float2 mid = c.xy + (u.gaze * float3(0, 0, c.w * 2.05)).xy * 0.75;
            o.eye = (p.xy - mid) / c.w;
            p.z -= u.misc.y;
        }
        float3 r = u.turn * (p - u.pivot.xyz) + u.pivot.xyz;
        p = mix(p, r, hw);
        o.n = n;
        o.nr = mix(n, u.turn * n, hw);
        o.xy = p.xy;
        o.at = float4((p.x - u.box.x) / u.box.z, -(p.y - u.box.y) / u.box.z, 0.5 - p.z / 6000, 1);
        o.uv0 = float2(ushort2(q.uv0)) / 65535;
        o.uv1 = float2(ushort2(q.uv1)) / 65535;
        o.col = float4(uchar4(q.c)) / 255;
        o.mask = m.y / 255.0;
        o.front = m.z / 255.0;
        o.mode = m.x;
        return o;
    }

    static float lit(float3 n) { return 0.62 + 0.38 * pow(saturate(dot(n, float3(-0.35, -0.45, 0.82)) * 0.5 + 0.5), 1.2); }

    fragment float4 headFragment(F f [[stage_in]], constant U &u [[buffer(0)]], texture2d<float> face [[texture(0)]], texture2d<float> alpha [[texture(1)]],
                                 texture2d<float> wrinkle [[texture(2)]], texture2d<float> atlas [[texture(3)]]) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float a = 1;
        if (u.clip.z > 0 && f.xy.y > u.clip.y) a = saturate((u.clip.z - distance(f.xy, u.clip.xy)) / max(fwidth(f.xy.y), 1e-3) + 0.5);
        if (a <= 0) discard_fragment();
        int mode = int(f.mode + 0.5);
        float3 at = atlas.sample(s, f.uv1, bias(-0.6)).rgb, c;
        if (mode == 2) {
            c = at * f.col.a * u.w1.w;
        } else if (mode == 3 || mode == 4) {
            c = at * (1 - 0.35 * (1 - smoothstep(-1.15, -0.35, f.eye.y)));
            float g = 0.92 * (1 - smoothstep(0.11, 0.2, distance(f.eye, float2(0.12, -0.42)))) + 0.5 * (1 - smoothstep(0.05, 0.1, distance(f.eye, float2(-0.33, -0.36))));
            c = mix(c, float3(1), saturate(g));
        } else {
            c = face.sample(s, f.uv0, bias(-0.6)).rgb;
            float2 t = f.uv0 * u.misc.x - 0.5 - u.wrinkle.xy, z = u.wrinkle.zw;
            if (all(t > 0.5) && all(t < z - 1.5)) {
                float w[7] = {u.w0.x, u.w0.y, u.w0.z, u.w0.w, u.w1.x, u.w1.y, u.w1.z};
                float2 dx = dfdx(t) / (z * float2(4, 2)), dy = dfdy(t) / (z * float2(4, 2));
                for (int k = 0; k < 7; k++) if (w[k] > 0.004)
                    c += w[k] * 2 * (wrinkle.sample(s, (t + 0.5 + z * float2(k % 4, k / 4)) / (z * float2(4, 2)), gradient2d(dx, dy)).rgb - 128.0 / 255);
            }
            c = mix(c, at, f.mask * u.w1.z) * f.col.a;
            if (mode == 0) c = mix(f.col.rgb, c, f.front);
            if (mode == 5) a *= alpha.sample(s, f.uv0).r * f.col.a;
        }
        if (mode != 2 && mode != 5) c *= clamp(lit(normalize(f.nr)) / lit(normalize(f.n)), 0.75, 1.25);
        if (mode == 5) c = face.sample(s, f.uv0, bias(-0.6)).rgb;
        return float4(saturate(c) * a, a);
    }
    """
}
