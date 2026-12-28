import AVFoundation
import Observation

/// 秘书开口：自己的服务器一边合成一边放，嘴型跟着声音走；服务器不会说话时用系统自带的声音。
@MainActor @Observable final class Mouth: NSObject {
    private(set) var speaking = false
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let node = AVAudioPlayerNode()
    @ObservationIgnored private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var until = Date.distantPast
    @ObservationIgnored private let system = AVSpeechSynthesizer()
    /// 服务器没有念话的口，这次运行里就不再试了。
    @ObservationIgnored private var mute: URL?

    func say(_ text: String) {
        let t = Self.plain(text)
        guard !t.isEmpty else { return }
        lines.append(t)
        speaking = true
        if worker == nil { worker = Task { await self.drain() } }
    }

    func stop() {
        worker?.cancel()
        worker = nil
        lines = []
        if ready { node.stop() }
        system.stopSpeaking(at: .immediate)
        MouthTrack.shared.clear()
        until = .distantPast
        speaking = false
    }

    private func drain() async {
        while !lines.isEmpty, !Task.isCancelled {
            let t = lines.removeFirst()
            if let s = Settings.shared.server, s.url != mute {
                do { try await stream(t, s); continue } catch {
                    if Task.isCancelled { return }
                    if error is BrainError { mute = s.url }
                }
            }
            await fallback(t)
        }
        while !Task.isCancelled, until > Date() { try? await Task.sleep(for: .milliseconds(60)) }
        guard !Task.isCancelled else { return }
        worker = nil
        if lines.isEmpty { speaking = false } else { worker = Task { await self.drain() } }
    }

    private func stream(_ text: String, _ s: Server) async throws {
        let body: [String: Any] = ["model": "voxcpm2", "input": text, "voice": Settings.shared.voice, "response_format": "pcm"]
        let (bytes, r) = try await URLSession.shared.bytes(for: s.json("audio/speech", body, timeout: 20))
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw BrainError(L("这台服务器不会念话。")) }
        var chunk = Data()
        for try await b in bytes {
            chunk.append(b)
            if chunk.count == 9_600 { play(chunk); chunk.removeAll(keepingCapacity: true) }
        }
        play(chunk)
    }

    private func play(_ pcm: Data) {
        let n = pcm.count / 2
        guard n > 0, !Task.isCancelled, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        let samples = pcm.withUnsafeBytes { p in (0..<n).map { Int16(littleEndian: p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) } }
        for i in 0..<n { buf.floatChannelData![0][i] = Float(samples[i]) / 32768 }
        if !ready {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = Rehearsal.silent ? 0 : 1
            ready = true
        }
        if !engine.isRunning {
            Sound.open()
            do { try engine.start() } catch { return }
        }
        if !node.isPlaying { node.play() }
        let from = max(until, Date().addingTimeInterval(engine.outputNode.presentationLatency + 0.03))
        until = from.addingTimeInterval(Double(n) / format.sampleRate)
        MouthTrack.shared.feed(samples, rate: format.sampleRate, at: from)
        node.scheduleBuffer(buf)
    }

    private func fallback(_ t: String) async {
        Sound.open()
        let u = AVSpeechUtterance(string: t)
        u.volume = Rehearsal.silent ? 0 : 1
        u.voice = AVSpeechSynthesisVoice(language: Words.speech)
        system.speak(u)
        repeat { try? await Task.sleep(for: .milliseconds(120)) } while system.isSpeaking && !Task.isCancelled
    }

    /// 念出来的话里不要星号、井号、网址和代码。
    nonisolated static func plain(_ s: String) -> String {
        var t = s.replacing(#/```[\s\S]*?(```|$)/#, with: "").replacing(#/!?\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }
        t = t.replacing(#/https?:\/\/\S+/#, with: "").replacing(#/(?m)^\s*(#{1,6}|[-*•]|>)\s+/#, with: "").replacing(#/[*_`|]/#, with: "")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 从 `from` 起已经写完整的几句；还没写完的留着。
    nonisolated static func ready(_ text: String, from: String.Index, end: Bool) -> (String, String.Index)? {
        let rest = text[from...]
        if end { return rest.isEmpty ? nil : (String(rest), text.endIndex) }
        guard let cut = rest.lastIndex(where: { "。！？!?；\n".contains($0) }) else { return nil }
        let next = text.index(after: cut)
        return text.distance(from: from, to: next) >= 6 ? (String(text[from..<next]), next) : nil
    }
}

/// 声音的进出口：边听边放，走扬声器，有耳机就走耳机。
@MainActor enum Sound {
    static func open() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        try? s.setActive(true)
    }

    static func close() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
}
