// 麦克风的声音切成 0.1 秒一块的 16 位整数，交给页面。
class Mic extends AudioWorkletProcessor {
  constructor() {
    super();
    this.out = new Int16Array(2400);
    this.n = 0;
    this.peak = 0;
  }
  process([input]) {
    for (const v of input[0] || []) {
      const s = Math.max(-1, Math.min(1, v));
      this.peak = Math.max(this.peak, Math.abs(s));
      this.out[this.n++] = s * 32767;
      if (this.n === this.out.length) {
        this.port.postMessage({ pcm: this.out.slice().buffer, peak: this.peak });
        this.n = this.peak = 0;
      }
    }
    return true;
  }
}
registerProcessor("mic", Mic);
