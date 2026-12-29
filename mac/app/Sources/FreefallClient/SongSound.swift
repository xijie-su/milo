import AVFoundation
import FreefallCore
import ScreenCaptureKit

/// 一段接一段地放，中间没有缝：歌还在做，先做好的先放。
@MainActor final class SongTape {
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var all: [Int16] = [], begin: Date?
    private var changed: NSObjectProtocol?, tie: VolumeTie?

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        tie = VolumeTie { [node] in node.volume = $0 }
        // 插拔耳机会让它停下：从停的地方接着放。
        changed = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
    }

    /// 左右交错的 16 位样点。返回这一段多少秒。
    func add(_ pcm: [Int16]) throws -> Double {
        guard pcm.count > 1 else { throw SongError(L("放不出来。")) }
        if begin == nil { begin = Date() }
        all += pcm
        try put(pcm[...])
        return Double(pcm.count / 2) / format.sampleRate
    }

    private func put(_ pcm: ArraySlice<Int16>) throws {
        let n = pcm.count / 2
        guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData else { return }
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            out[0][i] = Float(pcm[pcm.startIndex + 2 * i]) / 32768
            out[1][i] = Float(pcm[pcm.startIndex + 2 * i + 1]) / 32768
        }
        if !engine.isRunning { try engine.start() }
        node.scheduleBuffer(b)
        if !node.isPlaying { node.play() }
    }

    private func resume() {
        guard let begin else { return }
        node.stop()
        let from = Int(Date().timeIntervalSince(begin) * format.sampleRate) * 2
        if from < all.count { try? put(all[from...]) }
    }

    func stop() {
        if let changed { NotificationCenter.default.removeObserver(changed) }
        begin = nil
        node.stop()
        engine.stop()
    }
}

/// 没删干净的录音和图片。
public enum Leftovers {
    /// 开机时扫一遍：以前没删干净的录音和图片，超过一天的都不要了。
    public static func sweep(_ folder: URL = FileManager.default.temporaryDirectory, before: Date = Date(timeIntervalSinceNow: -86_400)) {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in all where f.lastPathComponent.hasPrefix("milo-song-") || f.lastPathComponent.hasPrefix("milo-studio-") {
            guard let at = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, at < before else { continue }
            try? FileManager.default.removeItem(at: f)
        }
    }
}

/// 把电脑正在放的歌听下来（米洛自己的声音不算）。只在用户让它翻唱“正在放的这首”时听一次，听完就停。
final class SongRecorder: NSObject, SCStreamOutput, @unchecked Sendable {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("milo-song-\(UUID().uuidString).m4a")
    private var out: AVAudioFile?
    private let lock = NSLock()
    /// 听了多少秒、最近一次有声音是在第几秒（还没有就是 nil）。
    private var heard: (Double, Double?) = (0, nil)

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let d = sb.formatDescription else { return }
        let f = AVAudioFormat(cmAudioFormatDescription: d)
        try? sb.withAudioBufferList { list, _ in
            guard let b = AVAudioPCMBuffer(pcmFormat: f, bufferListNoCopy: list.unsafePointer), let x = b.floatChannelData else { return }
            let n = Int(b.frameLength)
            let loud = (0..<n).contains { abs(x[0][$0]) > 0.0005 }
            let now = lock.withLock { () -> (Double, Double?) in
                heard.0 += Double(n) / f.sampleRate
                if loud { heard.1 = heard.0 }
                return heard
            }
            guard now.1 != nil else { return }  // 开头没声音的不留
            if out == nil {
                out = try? AVAudioFile(forWriting: file, settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: f.channelCount, AVEncoderBitRateKey: 256_000,
                ])
            }
            try? out?.write(from: b)
        }
    }

    /// 听 `seconds` 秒；歌先放完了（静了 4 秒）就早点停。听完歌还在放，就按一下“暂停”，免得两边一起唱。
    static func record(_ seconds: Double) async throws -> Data {
        let r = SongRecorder()
        defer { try? FileManager.default.removeItem(at: r.file) }
        let c = SCStreamConfiguration()
        (c.capturesAudio, c.excludesCurrentProcessAudio, c.sampleRate, c.channelCount, c.width, c.height) = (true, true, 48_000, 2, 2, 2)
        let stream: SCStream
        do {
            guard let screen = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false).displays.first else { throw CancellationError() }
            stream = SCStream(filter: SCContentFilter(display: screen, excludingWindows: []), configuration: c, delegate: nil)
            try stream.addStreamOutput(r, type: .audio, sampleHandlerQueue: DispatchQueue(label: "milo.song.listen"))
            try await stream.startCapture()
        } catch { throw SongError(L("听不到电脑里的声音：要先在系统设置里允许录屏。")) }
        var playing = false
        do {
            while true {
                try await Task.sleep(for: .milliseconds(250))
                let (now, last) = r.lock.withLock { r.heard }
                guard let last else {
                    if now > 10 { throw SongError(L("没听到有歌在放。先放着歌，再说“翻唱正在放的这首”。")) }
                    continue
                }
                playing = now - last < 1
                if now >= seconds || now - last > 4 { break }
            }
        } catch {
            try? await stream.stopCapture()
            throw error
        }
        try? await stream.stopCapture()
        r.out = nil
        if playing { pausePlayer() }
        return try Data(contentsOf: r.file)
    }

    /// 键盘上的“播放/暂停”键。
    static func pausePlayer() {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 8, data1: 16 << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
