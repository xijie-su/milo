import AVFoundation
import Observation

/// 从响度判断什么时候开口、什么时候说完。人声要明显高过周围的底噪；底噪一降就跟着降，升得很慢。
struct SpeechGate {
    static let frame = 0.03
    var pause = 1.0
    private(set) var heard = false, floor: Float = -50, elapsed = 0.0, lastVoice = 0.0, began = 0.0
    private var run = 0.0

    init(pause: Double = 1.0) { self.pause = pause }

    /// 说完了。
    var over: Bool { heard && elapsed - lastVoice >= pause }

    mutating func hear(_ db: Float) {
        elapsed += Self.frame
        floor = db < floor ? max(-75, floor + (db - floor) * 0.3) : min(-28, floor + 0.02)
        if db > max(floor + 11, -46) {
            run += Self.frame
            if run >= 0.12 {
                if !heard { (heard, began) = (true, max(0, elapsed - 0.5)) }
                lastVoice = elapsed
            }
        } else { run = 0 }
    }
}

/// 听：自己录音，交给自己服务器上的 Whisper 认字。边说边出字，说完再认一次整句。
@MainActor @Observable final class Ears {
    private(set) var listening = false
    private(set) var level = 0.0
    private(set) var partial = ""
    var trouble: String?
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var sound: [Int16] = []
    @ObservationIgnored private var gate = SpeechGate()
    @ObservationIgnored private var draft: Task<Void, Never>?
    @ObservationIgnored private var done: ((String?) -> Void)?
    @ObservationIgnored private var asked = 0.0

    /// 听一句。没人说话、被叫停或者认不出来就是 nil。
    func sentence(wait: Double = 12, pause: Double = 1.0) async -> String? {
        guard !listening else { return nil }
        #if DEBUG
        if let x = Rehearsal.sound() {
            (sound, gate, partial, asked, trouble, listening) = ([], SpeechGate(pause: pause), "", 0, nil, true)
            Task {
                for i in stride(from: 0, to: x.count, by: 480) where listening {
                    take(Array(x[i..<min(i + 480, x.count)]))
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
            return await withCheckedContinuation { k in done = { k.resume(returning: $0) } }
        }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else {
            trouble = L("没有麦克风权限。到系统设置里给米洛打开麦克风。")
            return nil
        }
        (sound, gate, partial, asked, trouble) = ([], SpeechGate(pause: pause), "", 0, nil)
        Sound.open()
        do { try open() } catch {
            trouble = L("麦克风打不开，可能别的程序正在用。")
            return nil
        }
        listening = true
        let text = await withCheckedContinuation { k in
            done = { k.resume(returning: $0) }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                if let self, self.listening, !self.gate.heard { self.finish(nil) }
            }
        }
        return text
    }

    /// 说完了：把已经听到的认出来。
    func stop() { if listening { gate.heard ? end() : finish(nil) } }
    func cancel() { if listening { finish(nil) } }

    private func open() throws {
        let input = engine.inputNode, from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let c = AVAudioConverter(from: from, to: to) else { throw BrainError("") }
        input.installTap(onBus: 0, bufferSize: 2_048, format: from) { [weak self] b, _ in
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16_000 / from.sampleRate) + 32) else { return }
            nonisolated(unsafe) var given = false
            nonisolated(unsafe) let b = b
            c.convert(to: out, error: nil) { _, s in
                s.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : b
            }
            let x = Array(UnsafeBufferPointer(start: out.int16ChannelData![0], count: Int(out.frameLength)))
            Task { @MainActor in self?.take(x) }
        }
        engine.prepare()
        try engine.start()
    }

    /// 收到一段 16k 单声道声音。测试时直接往这里喂。
    func take(_ x: [Int16]) {
        guard listening else { return }
        let step = Int(16_000 * SpeechGate.frame), from = sound.count / step
        sound += x
        for i in from..<sound.count / step where listening {
            let s = sound[i * step..<(i + 1) * step].reduce(0.0) { $0 + Double($1) * Double($1) }
            let db = Float(20 * log10(sqrt(s / Double(step)) / 32_768 + 1e-5))
            gate.hear(db)
            level += (Double(min(1, max(0, (db + 55) / 40))) - level) * 0.4
        }
        if gate.over || gate.elapsed > 60 { return end() }
        if gate.heard, gate.elapsed - asked > 0.9, draft == nil {
            asked = gate.elapsed
            let clip = clip()
            draft = Task { [weak self] in
                let t = await Self.write(clip)
                if let self, self.listening, let t, !t.isEmpty { self.partial = t }
                self?.draft = nil
            }
        }
    }

    private func clip() -> [Int16] { Array(sound[min(sound.count, Int(gate.began * 16_000))...]) }

    private func end() {
        let clip = clip(), last = partial
        close()
        Task {
            let t = await Self.write(clip)
            if t == nil { trouble = L("听到了，但是听写服务没有回答。") }
            let said = t ?? last
            partial = said
            report(said.isEmpty ? nil : said)
        }
    }

    private func finish(_ t: String?) { close(); report(t) }

    private func report(_ t: String?) {
        let d = done
        done = nil
        d?(t)
    }

    private func close() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        draft?.cancel()
        draft = nil
        (listening, level) = (false, 0)
    }

    // MARK: 认字

    nonisolated static func wav(_ x: [Int16]) -> Data {
        var d = Data("RIFF".utf8)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        u32(36 + x.count * 2); d += Data("WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
        d += Data("data".utf8); u32(x.count * 2)
        x.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }

    /// nil：服务没有回答。
    static func write(_ x: [Int16]) async -> String? {
        guard let s = Settings.shared.server else { return nil }
        var r = s.post("audio/transcriptions", timeout: 12)
        let mark = "milo-\(UUID().uuidString)"
        r.setValue("multipart/form-data; boundary=\(mark)", forHTTPHeaderField: "Content-Type")
        var b = Data()
        for (k, v) in [("model", "whisper-1"), ("response_format", "json"), ("language", Words.code)] {
            b += Data("--\(mark)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8)
        }
        b += Data("--\(mark)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        b += wav(x) + Data("\r\n--\(mark)--\r\n".utf8)
        r.httpBody = b
        guard let (d, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (j["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
