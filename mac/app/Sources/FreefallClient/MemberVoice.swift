import AppKit
import os
import WebKit

/// 本机定制：用 ChatGPT 会员的声音朗读，不要密钥。
///
/// OpenAI's own Codex program, signed in with the user's plan, sets the call up (`codex app-server`, its
/// `realtime_conversation` feature); the sound comes over WebRTC, which macOS has only inside a web view, so an unseen one
/// holds it. The app never sees the sign-in. OpenAI marks this feature as experimental: anything that goes wrong throws,
/// and `OpenAISpeech` reads the line with its fallback voice.
public final class MemberVoice: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    public static let shared = MemberVoice()
    /// The trusted `codex` on this Mac and its environment. Set by the app.
    public static var launch: () -> (codex: String, env: [String: String])? = { nil }

    static let server = OpenAISpeech.Server(url: URL(string: "codex://realtime")!, model: "realtime", sampleRate: 48_000, timeout: 20)

    enum Failure: Error { case noCodex, codex(String), silent, busy, slow }

    private struct Line { let id: Int, text: String, voice: String, out: AsyncThrowingStream<Data, Error>.Continuation }

    // Main thread only.
    private var line: Line?
    private var count = 0
    private var web: WKWebView?
    private var window: NSWindow?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var waiting: [Int: ([String: Any]) -> Void] = [:]
    private var calls = 0
    private var thread = ""
    private var voice = ""
    private var ready = false
    private var alarm: DispatchWorkItem?
    private var restUntil = Date.distantPast
    private var patient = false
    private var began = Date()
    private let log = Logger(subsystem: "ai.freefall.app", category: "voice")
    /// Setting the call up takes 5 to 15 seconds. A line waits this long for it, then the fallback voice reads it, and the
    /// call is there for the next one.
    static let patience = 8.0

    /// What `OpenAISpeech` calls for each line: the sound, PCM16 at 48 kHz.
    public static func fetch(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { out in
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let text = body?["input"] as? String ?? "", voice = body?["voice"] as? String ?? ""
            DispatchQueue.main.async {
                let id = shared.read(text, voice: voice, out)
                out.onTermination = { why in
                    if case .cancelled = why { DispatchQueue.main.async { if shared.line?.id == id { shared.close() } } }
                }
            }
        }
    }

    /// The call takes some seconds to set up: made as soon as the user asks for something, it is there when the answer comes.
    public static func warm(_ voice: String) {
        DispatchQueue.main.async {
            let m = shared
            if m.line == nil, Date() >= m.restUntil, !(m.web != nil && m.voice == voice) { m.open(voice) }
        }
    }

    /// 播放测试回复: try at once, also when it failed a moment ago, and wait for this voice rather than play another.
    public func retry() { (restUntil, patient) = (.distantPast, true) }

    private func read(_ text: String, voice: String, _ out: AsyncThrowingStream<Data, Error>.Continuation) -> Int {
        count += 1
        if line != nil { close(Failure.busy) }
        line = Line(id: count, text: text, voice: voice, out: out)
        if Date() < restUntil {
            fail(Failure.busy, rest: false)
        } else {
            if web == nil || voice != self.voice { open(voice) }
            if ready { say() } else { giveUp(count, after: patient ? 35 : Self.patience) }
        }
        patient = false
        return count
    }

    private func giveUp(_ id: Int, after seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, let line = self.line, line.id == id, !self.ready else { return }
            self.line = nil
            line.out.finish(throwing: Failure.slow)
        }
    }

    /// How far the call got, for Console: no text, no sign-in.
    private func mark(_ stage: String) {
        log.notice("ChatGPT plan voice: \(stage, privacy: .public) \(Date().timeIntervalSince(self.began), format: .fixed(precision: 1), privacy: .public) s")
    }

    // MARK: - The call

    private func open(_ voice: String) {
        hangUp()
        guard let found = Self.launch() else { return fail(Failure.noCodex) }
        self.voice = voice
        began = Date()
        expect(40)
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = URL(fileURLWithPath: found.codex)
        p.arguments = ["app-server", "--enable", "realtime_conversation", "--disable", "apps", "--disable", "plugins"]
        p.environment = found.env
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        (p.standardInput, p.standardOutput, p.standardError) = (stdin, stdout, FileHandle.nullDevice)
        stdout.fileHandleForReading.readabilityHandler = { [weak self, weak p] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, let p, self.process === p else { return }
                if d.isEmpty { self.fail(Failure.codex("ended")) } else { self.received(d) }
            }
        }
        do { try p.run() } catch { return fail(Failure.codex("did not start")) }
        fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        (process, input) = (p, stdin.fileHandleForWriting)
        call("initialize", ["clientInfo": ["name": "milo", "version": "1"], "capabilities": ["experimentalApi": true]]) { [weak self] _ in
            self?.send(["method": "initialized"])
            self?.call("config/read", ["includeLayers": false]) { r in
                // A voice needs none of the tools the user connected to Codex, and starting them takes seconds.
                let tools = ((r["config"] as? [String: Any])?["mcp_servers"] as? [String: Any] ?? [:]).keys
                let off = Dictionary(uniqueKeysWithValues: tools.map { ("mcp_servers.\($0).enabled", false) })
                self?.call("thread/start", ["cwd": FileManager.default.temporaryDirectory.path, "sandbox": "read-only",
                                            "approvalPolicy": "never", "ephemeral": true, "config": off]) { r in
                    self?.thread = (r["thread"] as? [String: Any])?["id"] as? String ?? ""
                    self?.startWhenOffered()
                }
            }
        }
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.mediaTypesRequiringUserActionForPlayback = []
        c.preferences.inactiveSchedulingPolicy = .none  // it is never on screen
        c.userContentController.add(Weakly(self), name: "milo")
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 4, height: 4), configuration: c)
        w.navigationDelegate = self
        web = w
        // In no window at all WebKit never starts the sound: one beyond the edge of the screen will do.
        let holder = NSWindow(contentRect: NSRect(x: -9000, y: 0, width: 4, height: 4), styleMask: .borderless, backing: .buffered, defer: false)
        holder.isReleasedWhenClosed = false
        holder.contentView = w
        holder.ignoresMouseEvents = true
        holder.sharingType = .none
        holder.collectionBehavior = [.stationary, .ignoresCycle]
        holder.orderBack(nil)
        window = holder
        w.loadHTMLString(Self.page, baseURL: nil)
    }

    private var offer = ""

    private func startWhenOffered() {
        guard !thread.isEmpty, !offer.isEmpty else { return }
        mark("asked")
        call("thread/realtime/start", [
            "threadId": thread, "outputModality": "audio", "voice": voice, "version": "v3", "clientManagedHandoffs": true,
            "includeStartupContext": false, "transport": ["type": "webrtc", "sdp": offer],
            "prompt": "You are a text-to-speech voice. Say exactly the text you are given, word for word, in its language. Add nothing.",
        ]) { _ in }
    }

    private func say() {
        guard let line else { return }
        alarm?.cancel()
        expect(10)
        web?.evaluateJavaScript("listen()")
        call("thread/realtime/appendText", ["threadId": thread, "role": "user",
                                            "text": "请把下面这句话原样念出来，一个字也不要加：" + line.text]) { _ in }
    }

    /// Something has to happen within `seconds`, or the line goes to the fallback voice.
    private func expect(_ seconds: Double) {
        alarm?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.fail(Failure.silent) }
        alarm = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private func finished() {
        line?.out.finish()
        line = nil
        alarm?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.hangUp() }  // a call is not kept open for nothing
        alarm = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: w)
    }

    private func fail(_ why: Error, rest: Bool = true) {
        if rest { restUntil = Date().addingTimeInterval(60) }  // the next lines do not each wait for it
        mark("failed (\(why))")
        close(why)
    }

    private func close(_ why: Error? = nil) {
        let out = line?.out
        line = nil
        hangUp()
        out?.finish(throwing: why)
    }

    private func hangUp() {
        alarm?.cancel()
        ready = false
        (thread, offer) = ("", "")
        waiting.removeAll()
        buffer.removeAll()
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web = nil
        window?.close()
        window = nil
        try? input?.close()
        input = nil
        if let p = process, p.isRunning { p.terminate() }
        process = nil
    }

    // MARK: - Codex: one JSON object a line

    private func send(_ message: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: message) else { return }
        try? input?.write(contentsOf: d + Data([10]))
    }

    private func call(_ method: String, _ params: [String: Any], then: @escaping ([String: Any]) -> Void) {
        calls += 1
        waiting[calls] = then
        send(["id": calls, "method": method, "params": params])
    }

    private func received(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let row = buffer[buffer.startIndex..<end]
            buffer = Data(buffer[buffer.index(after: end)...])
            guard let m = try? JSONSerialization.jsonObject(with: Data(row)) as? [String: Any] else { continue }
            let params = m["params"] as? [String: Any] ?? [:]
            if let id = m["id"] as? Int, m["method"] == nil {
                let then = waiting.removeValue(forKey: id)
                if let e = m["error"] as? [String: Any] { return fail(Failure.codex(e["message"] as? String ?? "refused")) }
                then?(m["result"] as? [String: Any] ?? [:])
            } else if m["method"] as? String == "thread/realtime/sdp", let sdp = params["sdp"] as? String {
                mark("answered")
                web?.callAsyncJavaScript("await answer(sdp)", arguments: ["sdp": sdp], in: nil, in: .page)
            } else if m["method"] as? String == "thread/realtime/error" {
                return fail(Failure.codex(params["message"] as? String ?? "error"))
            } else if m["method"] as? String == "thread/realtime/closed" {
                if line != nil { fail(Failure.codex("closed")) } else { hangUp() }
                return
            }
        }
    }

    // MARK: - The page

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.callAsyncJavaScript("await call()", arguments: [:], in: nil, in: .page) { [weak self] r in
            if case .failure = r, let self, self.web === webView { self.fail(Failure.codex("no WebRTC")) }
        }
    }

    public func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === web, let m = message.body as? [String], m.count == 2 else { return }
        switch m[0] {
        case "offer":
            offer = m[1]
            startWhenOffered()
        case "ready":
            ready = true
            mark("ready")
            if line == nil { finished() } else { say() }
        case "sound":
            guard let line, let pcm = Data(base64Encoded: m[1]) else { return }
            expect(6)
            line.out.yield(pcm)
        case "over":
            finished()
        default:
            fail(Failure.codex(m[1]))
        }
    }

    /// A silent microphone track goes out (the call wants one), the voice comes in. Its sound is handed over from the first
    /// tone until the turn is done and it has been quiet for a moment: "done" arrives before the last words are heard.
    static let page = """
    <!doctype html><script>
    const tell=(k,v='')=>webkit.messageHandlers.milo.postMessage([k,v]);
    let pc,dc,ac,on=false,heard=false,done=false,quiet=0,held=[];
    function listen(){on=true;heard=done=false;quiet=0;held=[]}
    async function answer(sdp){await pc.setRemoteDescription({type:'answer',sdp})}
    function pass(x){let s='';const b=new Uint8Array(x.buffer);for(let i=0;i<b.length;i++)s+=String.fromCharCode(b[i]);tell('sound',btoa(s))}
    function sound(f){
      if(!on)return; let top=0; const x=new Int16Array(f.length);
      for(let i=0;i<f.length;i++){const v=Math.max(-1,Math.min(1,f[i]));top=Math.max(top,Math.abs(v));x[i]=v*32767}
      quiet=top<.004?quiet+f.length:0;
      if(!heard){if(quiet)return;heard=true}
      if(held){held.push(x);if(held.length<4&&!done)return;const h=held;held=null;h.forEach(pass)}else pass(x);
      if(done&&quiet>ac.sampleRate*.5){on=false;tell('over')}
    }
    async function call(){
      pc=new RTCPeerConnection();dc=pc.createDataChannel('oai-events');ac=new AudioContext({sampleRate:48000});await Promise.race([ac.resume(),new Promise(r=>setTimeout(r,1000))]);
      const o=ac.createOscillator(),g=ac.createGain(),mic=ac.createMediaStreamDestination();
      g.gain.value=0;o.connect(g).connect(mic);o.start();pc.addTrack(mic.stream.getAudioTracks()[0],mic.stream);
      pc.ontrack=e=>{const s=e.streams[0]||new MediaStream([e.track]),a=new Audio();a.muted=true;a.srcObject=s;a.play().catch(()=>{});
        const p=ac.createScriptProcessor(2048,1,1);ac.createMediaStreamSource(s).connect(p);p.connect(ac.destination);
        p.onaudioprocess=x=>sound(x.inputBuffer.getChannelData(0));window.keep=[a,p]};
      pc.onconnectionstatechange=()=>{if(pc.connectionState=='failed')tell('error','connection')};
      dc.onmessage=e=>{const m=JSON.parse(e.data);if(m.type=='turn.done')done=true};
      dc.onopen=()=>tell('ready');
      await pc.setLocalDescription(await pc.createOffer());
      await new Promise(r=>{const c=()=>pc.iceGatheringState=='complete'&&r();pc.onicegatheringstatechange=c;c();setTimeout(r,1500)});
      tell('offer',pc.localDescription.sdp);
    }
    </script>
    """
}

/// The web view keeps its message handler; this one lets go.
private final class Weakly: NSObject, WKScriptMessageHandler {
    weak var to: MemberVoice?
    init(_ to: MemberVoice) { self.to = to }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) }
}
