// 听：麦克风 → 24 kHz 单声道。念：用 Windows 自带的声音，在这台电脑上念，不联网。

const Ears = {
  on: false,
  level: 0,
  /** 开麦克风，每 0.1 秒给 send 一块声音。用户不让用、没有麦克风时抛错。 */
  async open(send) {
    if (this.on) return;
    this.on = true;
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true } });
      this.context = new AudioContext({ sampleRate: 24000 });
      await this.context.audioWorklet.addModule("mic.js");
      const mic = new AudioWorkletNode(this.context, "mic");
      mic.port.onmessage = ({ data }) => {
        this.level = data.peak;
        if (!this.on || Mouth.busy) return; // 自己在念的时候不听，免得听到自己
        const bytes = new Uint8Array(data.pcm);
        let s = "";
        for (let i = 0; i < bytes.length; i += 4096) s += String.fromCharCode(...bytes.subarray(i, i + 4096));
        send(btoa(s));
      };
      this.context.createMediaStreamSource(this.stream).connect(mic);
      if (!this.on) this.close(); // 还没开好就松手了
    } catch (e) {
      this.close();
      throw e;
    }
  },
  close() {
    this.on = false;
    this.level = 0;
    this.stream?.getTracks().forEach((t) => t.stop());
    this.context?.close();
    this.stream = this.context = null;
  },
};

const Mouth = {
  busy: false,
  onchange: () => {},
  /** 这个语言能用的声音。 */
  voices(lang) {
    return speechSynthesis.getVoices().filter((v) => v.lang.toLowerCase().startsWith(lang));
  },
  /** 念出来。标记、网址念着难听，去掉。 */
  say(text, lang, name) {
    const plain = text.replace(/```[\s\S]*?```/g, " ").replace(/https?:\/\/\S+/g, " ").replace(/[*_#`>|]+/g, " ").trim();
    if (!plain) return;
    const all = this.voices(lang);
    if (!all.length) return;
    const u = new SpeechSynthesisUtterance(plain);
    u.voice = all.find((v) => v.name === name) || all[0];
    u.lang = u.voice.lang;
    u.onstart = () => this.set(true, plain);
    u.onend = u.onerror = () => this.set(speechSynthesis.pending, plain);
    speechSynthesis.speak(u);
  },
  hush() {
    speechSynthesis.cancel();
    this.set(false, "");
  },
  set(on, text) {
    this.busy = on;
    this.onchange(on, text);
  },
};
