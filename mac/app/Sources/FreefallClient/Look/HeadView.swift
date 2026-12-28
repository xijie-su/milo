import Metal
import QuartzCore
import simd
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 三维头像这一刻该怎么演。
public struct HeadCue: Equatable {
    public var mood = HeadMood.idle, speaking = false, look = SIMD2<Double>(0, 0), tone = 0.0
    public init(mood: HeadMood = .idle, speaking: Bool = false, look: SIMD2<Double> = .zero, tone: Double = 0) {
        (self.mood, self.speaking, self.look, self.tone) = (mood, speaking, look, tone)
    }
}

/// 全程序共用一套画笔；模型一次只留一个在内存里。
@MainActor public enum HeadStore {
    static let renderer: HeadRenderer? = MTLCreateSystemDefaultDevice().flatMap { HeadRenderer(device: $0) }
    private static var kept: (who: Secretary, model: HeadModel)?
    private static var waiting: [Secretary: [(HeadModel?) -> Void]] = [:]

    static func load(_ who: Secretary, _ then: @escaping (HeadModel?) -> Void) {
        if let k = kept, k.who == who { return then(k.model) }
        guard let d = renderer?.device, let u = HeadModel.file(who) else { return then(nil) }
        waiting[who, default: []].append(then)
        guard waiting[who]!.count == 1 else { return }
        Task.detached(priority: .userInitiated) {
            let m = HeadModel(url: u, device: d)
            await MainActor.run {
                if let m { kept = (who, m) }
                waiting.removeValue(forKey: who)?.forEach { $0(m) }
            }
        }
    }

    /// 出一张定格图，给界面截图用。
    public static func still(_ who: Secretary, _ pose: HeadPose, side: CGFloat, face: CGFloat, scale: CGFloat = 2) -> CGImage? {
        guard let r = renderer, let u = HeadModel.file(who), let m = kept.flatMap({ $0.who == who ? $0.model : nil }) ?? HeadModel(url: u, device: r.device) else { return nil }
        kept = (who, m)
        let (box, clip) = HeadView.frame(m.info.crop, view: side, face: face)
        return r.image(m, pose, box: box, clip: clip, pixels: Int(side * scale))
    }
}

/// 会动的三维头。没事做的时候一帧都不画，只在眨眼、转头、说话时画。
public final class HeadView: PlatformView {
    let motion = HeadMotion()
    private(set) var who: Secretary?
    private var model: HeadModel?
    private var face: CGFloat = 70
    /// 圆圈边框多粗，头像下半边裁在边框里面。
    private var inset: CGFloat = 0
    private var link: CADisplayLink?
    private var alarm: Timer?
    private var depth: MTLTexture?, smooth: MTLTexture?
    /// 第一帧画出来了，底下的平面头像可以收起来。
    var onReady: (Bool) -> Void = { _ in }
    private var shown = false

    private var metal: CAMetalLayer { layer as! CAMetalLayer }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        #if os(macOS)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        #else
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        dress(metal)
        #endif
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func dress(_ l: CAMetalLayer) {
        l.device = HeadStore.renderer?.device
        l.pixelFormat = HeadRenderer.format
        l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        l.isOpaque = false
        l.framebufferOnly = true
        l.maximumDrawableCount = 2
    }

    #if os(macOS)
    public override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer()
        dress(l)
        return l
    }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #else
    public override class var layerClass: AnyClass { CAMetalLayer.self }
    #endif

    func show(_ who: Secretary, face: CGFloat, inset: CGFloat, cue: HeadCue) {
        let same = self.face == face && self.inset == inset
        (self.face, self.inset) = (face, inset)
        motion.calm = Theme.Motion.reduce
        motion.mood = cue.mood
        motion.speaking = cue.speaking
        motion.tone = cue.tone
        if simd_distance(motion.look, cue.look) > 0.02 { motion.look = cue.look }
        if self.who != who {
            self.who = who
            HeadStore.load(who) { [weak self] m in
                guard let self, self.who == who else { return }
                self.model = m
                if m == nil { self.shown = false; self.onReady(false) }
                self.run()
            }
        } else if !same || motion.speaking || !motion.resting || link == nil {
            run()
        }
    }

    // MARK: 什么时候画

    #if os(macOS)
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { halt() } else { run() }
    }

    public override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        run()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        run()
    }

    private var inSight: Bool { window.map { $0.isVisible && ($0.occlusionState.contains(.visible) || !shown) } ?? false }
    private var pixels: CGFloat { window?.backingScaleFactor ?? 2 }
    private func beat() -> CADisplayLink { displayLink(target: self, selector: #selector(tick)) }
    #else
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { halt() } else { run() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        run()
    }

    private var inSight: Bool { window != nil && UIApplication.shared.applicationState != .background }
    private var pixels: CGFloat { window?.traitCollection.displayScale ?? 3 }
    private func beat() -> CADisplayLink { CADisplayLink(target: self, selector: #selector(tick)) }
    #endif

    private func run() {
        alarm?.invalidate()
        alarm = nil
        guard window != nil, model != nil, link == nil else { return }
        let l = beat()
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func halt() {
        link?.invalidate()
        link = nil
        alarm?.invalidate()
        alarm = nil
    }

    @objc private func tick() {
        guard let m = model, inSight else { return }
        let pose = motion.step(Date())
        draw(m, pose)
        guard motion.resting else { return }
        // 停稳了：歇着，到下次眨眼再起来。
        halt()
        let wait = motion.wake.timeIntervalSinceNow
        guard wait < 3600 else { return }
        alarm = Timer.scheduledTimer(withTimeInterval: max(0.02, wait), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.run() }
        }
    }

    // MARK: 画

    /// 平面头像的取景 → 三维画面的取景：（中心、半边长）和（圆心、半径），单位是原画像素。
    static func frame(_ crop: [Float], view: CGFloat, face: CGFloat, inset: CGFloat = 0) -> (SIMD3<Float>, SIMD3<Float>) {
        let px = CGFloat(crop[2]) / (face * 1.18)  // 一个点等于原画几个像素
        let c = SIMD2<Float>(crop[0] + crop[2] / 2, crop[1] + crop[2] / 2 + Float(face * 0.015 * px))
        return (SIMD3(c.x, c.y, Float(view / 2 * px)), SIMD3(c.x, c.y, Float((face / 2 - inset) * px)))
    }

    private func draw(_ m: HeadModel, _ pose: HeadPose) {
        guard let r = HeadStore.renderer else { return }
        let scale = pixels, n = Int((min(bounds.width, bounds.height) * scale).rounded())
        guard n > 8 else { return }
        if metal.drawableSize.width != CGFloat(n) || depth == nil {
            metal.contentsScale = scale
            metal.drawableSize = CGSize(width: n, height: n)
            func tex(_ f: MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: false)
                (d.textureType, d.sampleCount, d.usage, d.storageMode) = (.type2DMultisample, HeadRenderer.samples, .renderTarget, .memoryless)
                if !r.device.supportsFamily(.apple2) { d.storageMode = .private }
                return r.device.makeTexture(descriptor: d)
            }
            (smooth, depth) = (tex(HeadRenderer.format), tex(.depth32Float))
        }
        guard let out = metal.nextDrawable(), let b = r.queue.makeCommandBuffer(), let smooth, let depth else { return }
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = smooth
        p.colorAttachments[0].resolveTexture = out.texture
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.storeAction = .dontCare
        p.depthAttachment.clearDepth = 1
        guard let e = b.makeRenderCommandEncoder(descriptor: p) else { return }
        let (box, clip) = Self.frame(m.info.crop, view: CGFloat(n) / scale, face: face, inset: inset)
        r.draw(m, HeadRenderer.uniforms(m, pose, box: box, clip: clip), e)
        e.endEncoding()
        if !shown {
            shown = true
            // 等这一帧真的上了屏再收平面头像：交出去就收，中间会空一下。
            let settle: @Sendable () -> Void = { [weak self] in
                DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.shown { self.onReady(true) } } }
            }
            #if !targetEnvironment(simulator)
            out.addPresentedHandler { _ in settle() }
            #endif
            // 窗口被挡着、或在模拟器里，系统可能不报“上屏了”。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: settle)
        }
        b.present(out)
        b.commit()
    }
}

/// 圆圈里的三维头像，`face` 是圈的直径，画面比圈大一圈，转头时头发不会被切掉。
/// 显卡用不了或者缺文件，就还是平面头像。
public struct LiveHead: View {
    let who: Secretary, side: CGFloat, face: CGFloat, ring: Color, cue: HeadCue
    @State private var ready = false

    public init(_ who: Secretary, side: CGFloat, face: CGFloat, ring: Color, cue: HeadCue) {
        (self.who, self.side, self.face, self.ring, self.cue) = (who, side, face, ring, cue)
    }

    public var body: some View {
        ZStack {
            PortraitView(who, side: face, closed: cue.mood == .asleep ? 1 : 0, ring: ring, bare: ready)
            Host(who: who, face: face, inset: max(1, face * 0.028), cue: cue, ready: $ready).frame(width: side, height: side)
        }
    }

    struct Host {
        let who: Secretary, face: CGFloat, inset: CGFloat, cue: HeadCue
        @Binding var ready: Bool
        @MainActor func make() -> HeadView {
            let v = HeadView(frame: .zero)
            v.onReady = { on in DispatchQueue.main.async { if ready != on { ready = on } } }
            return v
        }
    }
}

#if os(macOS)
extension LiveHead.Host: NSViewRepresentable {
    func makeNSView(context: Context) -> HeadView { make() }
    func updateNSView(_ v: HeadView, context: Context) { v.show(who, face: face, inset: inset, cue: cue) }
    static func dismantleNSView(_ v: HeadView, coordinator: ()) { v.removeFromSuperview() }
}
#else
extension LiveHead.Host: UIViewRepresentable {
    func makeUIView(context: Context) -> HeadView { make() }
    func updateUIView(_ v: HeadView, context: Context) { v.show(who, face: face, inset: inset, cue: cue) }
    static func dismantleUIView(_ v: HeadView, coordinator: ()) { v.removeFromSuperview() }
}
#endif
