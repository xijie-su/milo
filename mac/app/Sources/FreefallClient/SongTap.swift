import AVFoundation
import CoreAudio
import FreefallCore

/// 边放边唱时的耳朵：收下正在放歌的那几个程序的声音，同时让它们别出声，免得和米洛一起唱。
/// 只在用户让它翻唱“正在放的”时开着；停下、出错或者米洛退出，原来的声音就回来。
@available(macOS 14.4, *)
final class SongTap: @unchecked Sendable {
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), proc: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var got = Data(), convert: AVAudioConverter?
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 2, interleaved: true)!

    init() throws {
        do {
            let who = Self.playing()
            guard !who.isEmpty else { throw SongError(L("没听到有歌在放。先放着歌，再说“翻唱正在放的这首”。")) }
            let d = CATapDescription(stereoMixdownOfProcesses: who)
            d.isPrivate = true
            d.muteBehavior = .mutedWhenTapped
            try Self.ok(AudioHardwareCreateProcessTap(d, &tap))
            var at = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var f = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try Self.ok(AudioObjectGetPropertyData(tap, &at, 0, nil, &size, &f))
            guard let from = AVAudioFormat(streamDescription: &f) else { throw Unheard() }
            convert = AVAudioConverter(from: from, to: Self.format)
            let out = try Self.output()
            let all: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Milo", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceMainSubDeviceKey: out, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: out]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]],
            ]
            try Self.ok(AudioHardwareCreateAggregateDevice(all as CFDictionary, &device))
            try Self.ok(AudioDeviceCreateIOProcIDWithBlock(&proc, device, DispatchQueue(label: "milo.song.tap", qos: .userInitiated)) { [weak self] _, input, _, _, _ in
                self?.take(input, from)
            })
            try Self.ok(AudioDeviceStart(device, proc))
        } catch {
            stop()
            throw error
        }
    }

    private func take(_ list: UnsafePointer<AudioBufferList>, _ from: AVAudioFormat) {
        guard let convert, let b = AVAudioPCMBuffer(pcmFormat: from, bufferListNoCopy: list), b.frameLength > 0,
              let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 44_100 / from.sampleRate) + 32) else { return }
        var given = false
        convert.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : b
        }
        guard out.frameLength > 0, let x = out.int16ChannelData else { return }
        lock.withLock { got.append(UnsafeBufferPointer(start: x[0], count: Int(out.frameLength) * 2)) }
    }

    /// 上次拿走以后又听到的，44.1k 双声道 16 位。
    func heard() -> Data { lock.withLock { defer { got = Data() }; return got } }

    func stop() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        (proc, device, tap) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
    }

    deinit { stop() }

    /// 系统不让收：不是歌的事，改用老办法。
    struct Unheard: Error {}

    private static func ok(_ s: OSStatus) throws {
        if s != noErr { throw Unheard() }
    }

    private static func get<V>(_ o: AudioObjectID, _ what: AudioObjectPropertySelector, _ v: V) -> V? {
        var at = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v = v, size = UInt32(MemoryLayout<V>.size)
        return AudioObjectGetPropertyData(o, &at, 0, nil, &size, &v) == noErr ? v : nil
    }

    /// 现在正往外放声音的程序，米洛自己不算。
    static func playing() -> [AudioObjectID] {
        var at = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &at, 0, nil, &size) == noErr else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &at, 0, nil, &size, &all) == noErr else { return [] }
        return all.filter { get($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 && get($0, kAudioProcessPropertyPID, pid_t(0)) != getpid() }
    }

    private static func output() throws -> String {
        guard let d = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultSystemOutputDevice, AudioObjectID(0)),
              let uid = get(d, kAudioDevicePropertyDeviceUID, nil as CFString?) ?? nil else { throw Unheard() }
        return uid as String
    }
}

/// 一首正在放的歌，一小段一小段地给出来，直到放完。
@MainActor final class SongFeed {
    struct Piece { var pcm: Data, last: Bool }

    private let heard: () -> Data, end: () -> Void
    private var wait = Data(), loud = false, quiet = 0.0, long = 0.0, over = false
    /// 静了这么久就是放完了；一首最多唱这么长；开头等这么久还没声音就算了。
    static let gap = 5.0, patience = 12.0
    var most = 330.0
    var step: Duration = .milliseconds(500)

    init(heard: @escaping () -> Data, end: @escaping () -> Void) { (self.heard, self.end) = (heard, end) }

    /// 听不了（系统太旧、没给权限）就是 nil，改用先听一段再唱的老办法。
    static func open() throws -> SongFeed? {
        guard #available(macOS 14.4, *) else { return nil }
        let t = try SongTap()
        return SongFeed(heard: t.heard, end: t.stop)
    }

    /// 等到有一秒半新的声音。开头没声音的不要。
    func next() async throws -> Piece {
        var waited = 0.0
        while true {
            try await Task.sleep(for: step)
            let new = heard(), s = Double(new.count) / 4 / 44_100, slept = Double(step.components.seconds) + Double(step.components.attoseconds) / 1e18
            let sound = new.withUnsafeBytes { b in stride(from: 0, to: b.count - 1, by: 34).contains { abs(Int32(b.loadUnaligned(fromByteOffset: $0 & ~1, as: Int16.self))) > 40 } }
            (loud, quiet) = (loud || sound, sound ? 0 : quiet + max(s, slept))   // 播放的程序关了就什么也收不到，也算静
            if !loud {
                waited += slept
                if waited > Self.patience { throw SongError(L("没听到有歌在放。先放着歌再说一遍；系统要是问能不能听电脑里的声音，点“允许”。")) }
                continue
            }
            wait += new
            long += s
            let last = quiet >= Self.gap || long >= most
            guard last || wait.count >= 264_600 else { continue }
            defer { wait = Data() }
            if last { stop(pause: quiet < 1) }
            return Piece(pcm: wait, last: last)
        }
    }

    /// 原来的歌还在放就先按一下“暂停”再放开，不然它会突然响起来。
    func stop(pause: Bool? = nil) {
        guard !over else { return }
        over = true
        if pause ?? (loud && quiet < 1) {
            SongRecorder.pausePlayer()
            Task { [end] in
                try? await Task.sleep(for: .milliseconds(400))
                end()
            }
        } else { end() }
    }
}
