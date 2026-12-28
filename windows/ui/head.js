// 会说话、有表情的三维秘书。画法、动作和手机版 HeadGl.kt / HeadMotion.kt / HeadModel.kt 是同一套数。
const VERTEX = `#version 300 es
precision highp float;
uniform mat3 turn, gaze;
uniform vec4 pivot, eyeL, eyeR, box, clip, wrinkle, w0, w1, misc;
layout(location = 0) in vec4 p0;
layout(location = 1) in vec4 n0;
layout(location = 2) in vec2 t0;
layout(location = 3) in vec2 t1;
layout(location = 4) in vec4 c0;
layout(location = 5) in vec4 m0;
layout(location = 6) in vec4 d0;
layout(location = 7) in vec4 d1;
layout(location = 8) in vec4 d2;
layout(location = 9) in vec4 d3;
layout(location = 10) in vec4 d4;
layout(location = 11) in vec4 d5;
layout(location = 12) in vec4 d6;
out vec2 uv0, uv1, eye, xy;
out vec4 col;
out vec3 n, nr;
out float mask, front;
flat out int mode;
void main() {
vec3 p = p0.xyz + d0.xyz * w0.x + d1.xyz * w0.y + d2.xyz * w0.z + d3.xyz * w0.w + d4.xyz * w1.x + d5.xyz * w1.y + d6.xyz * w1.z;
p /= misc.z;
n = n0.xyz;
mode = int(m0.x + 0.5);
eye = vec2(0.0);
if (mode == 3 || mode == 4) {
vec4 c = mode == 3 ? eyeL : eyeR;
p = gaze * (p - c.xyz) + c.xyz;
n = gaze * n;
vec2 mid = c.xy + (gaze * vec3(0.0, 0.0, c.w * 2.05)).xy * 0.75;
eye = (p.xy - mid) / c.w;
p.z -= misc.y;
}
vec3 r = turn * (p - pivot.xyz) + pivot.xyz;
p = mix(p, r, n0.w);
nr = mix(n, turn * n, n0.w);
xy = p.xy;
gl_Position = vec4((p.x - box.x) / box.z, -(p.y - box.y) / box.z, -p.z / 3000.0, 1.0);
uv0 = t0;
uv1 = t1;
col = c0;
mask = m0.y / 255.0;
front = m0.z / 255.0;
}`;
const FRAGMENT = `#version 300 es
precision highp float;
uniform mat3 turn, gaze;
uniform vec4 pivot, eyeL, eyeR, box, clip, wrinkle, w0, w1, misc;
uniform sampler2D face, alpha, wrinkles, atlas;
in vec2 uv0, uv1, eye, xy;
in vec4 col;
in vec3 n, nr;
in float mask, front;
flat in int mode;
out vec4 result;
float lit(vec3 v) { return 0.62 + 0.38 * pow(clamp(dot(v, vec3(-0.35, -0.45, 0.82)) * 0.5 + 0.5, 0.0, 1.0), 1.2); }
void main() {
float soft = max(fwidth(xy.y), 0.001);
vec3 at = texture(atlas, uv1, -0.6).rgb;
vec3 base = texture(face, uv0, -0.6).rgb;
float hair = texture(alpha, uv0).r;
vec2 t = uv0 * misc.x - 0.5 - wrinkle.xy, z = wrinkle.zw, all4 = z * vec2(4.0, 2.0);
vec2 dx = dFdx(t) / all4, dy = dFdy(t) / all4;
float a = 1.0;
if (xy.y > clip.y) a = clamp((clip.z - distance(xy, clip.xy)) / soft + 0.5, 0.0, 1.0);
if (a <= 0.0) discard;
vec3 c;
if (mode == 2) {
c = at * col.a * w1.w;
} else if (mode == 3 || mode == 4) {
c = at * (1.0 - 0.35 * (1.0 - smoothstep(-1.15, -0.35, eye.y)));
float g = 0.92 * (1.0 - smoothstep(0.11, 0.2, distance(eye, vec2(0.12, -0.42)))) + 0.5 * (1.0 - smoothstep(0.05, 0.1, distance(eye, vec2(-0.33, -0.36))));
c = mix(c, vec3(1.0), clamp(g, 0.0, 1.0));
} else {
c = base;
if (mode != 5) {
if (t.x > 0.5 && t.y > 0.5 && t.x < z.x - 1.5 && t.y < z.y - 1.5) {
float w[7] = float[7](w0.x, w0.y, w0.z, w0.w, w1.x, w1.y, w1.z);
for (int k = 0; k < 7; k++) if (w[k] > 0.004)
c += w[k] * 2.0 * (textureGrad(wrinkles, (t + 0.5 + z * vec2(float(k % 4), float(k / 4))) / all4, dx, dy).rgb - 128.0 / 255.0);
}
c = mix(c, at, mask * w1.z) * col.a;
if (mode == 0) c = mix(col.rgb, c, front);
} else {
a *= hair * col.a;
}
}
if (mode != 2 && mode != 5) c *= clamp(lit(normalize(nr)) / lit(normalize(n)), 0.75, 1.25);
result = vec4(clamp(c, 0.0, 1.0) * a, a);
}`;

/** 头文件：四五十万个三角面，七种表情存成每个点的位移。 */
async function readHead(url) {
  const file = await (await fetch(url)).arrayBuffer();
  const view = new DataView(file), bytes = new Uint8Array(file);
  if (String.fromCharCode(...bytes.subarray(0, 4)) !== "TSH1") throw new Error("not a head");
  const n = view.getUint32(4, true);
  const h = JSON.parse(new TextDecoder().decode(bytes.subarray(8, 8 + n)));
  const part = (k) => bytes.subarray(8 + n + h.sections[k][0], 8 + n + h.sections[k][0] + h.sections[k][1]);
  const raw = new Uint8Array(await new Response(new Blob([part("mesh")]).stream().pipeThrough(new DecompressionStream("deflate-raw"))).arrayBuffer());
  if (raw.length !== h.raw) throw new Error("a cut head file");
  const count = h.verts, live = h.live, corners = (h.tris[0] + h.tris[1] + h.tris[2]) * 3;
  const points = new Uint8Array(count * 28), morphs = new Uint8Array(live * 56), index = new Uint32Array(corners);
  const p16 = new Int16Array(points.buffer), m16 = new Int16Array(morphs.buffer);
  let at = 0;
  const col16 = (c, out, from, stride) => {
    let v = 0;
    for (let i = 0, o = from; i < c; i++, o += stride) {
      const z = raw[at + i] | (raw[at + c + i] << 8);
      out[o] = v += (z >>> 1) ^ -(z & 1);
    }
    at += c * 2;
  };
  const col8 = (c, out, from, stride) => {
    let v = 0;
    for (let i = 0, o = from; i < c; i++, o += stride) out[o] = v += raw[at + i];
    at += c;
  };
  for (const k of [0, 2, 4, 12, 14, 16, 18]) col16(count, p16, k / 2, 14);
  for (let k = 0; k < 4; k++) col8(count, points, 8 + k, 28);
  for (let k = 0; k < 7; k++) col8(count, points, 20 + k, 28);
  for (let k = 0; k < 21; k++) col16(live, m16, Math.floor(k / 3) * 4 + (k % 3), 28);
  for (let i = 0, v = 0; i < corners; i++) {
    const z = (raw[at + i] | (raw[at + corners + i] << 8) | (raw[at + 2 * corners + i] << 16) | (raw[at + 3 * corners + i] << 24)) >>> 0;
    index[i] = v += (z >>> 1) ^ -(z & 1);
  }
  const picture = (k) => createImageBitmap(new Blob([part(k)]), { premultiplyAlpha: "none", colorSpaceConversion: "none" });
  const pictures = await Promise.all(["face", "alpha", "wrinkle", "atlas"].map(picture));
  return { h, points, morphs, index, pictures };
}

const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const between = (a, b) => a + Math.random() * (b - a);

/** 让头活起来：心情变成表情，声音变成口型，再加眨眼、点头、眼神。每个量都是一根弹簧。 */
class Motion {
  mood = "idle"; speaking = false; tone = 0; calm = false; lookX = 0; lookY = 0; mouth = null;
  x = new Float64Array(12); v = new Float64Array(12);
  last = NaN; shown = null; since = 0; blinkAt = NaN; blinkFrom = NaN; again = false;
  glanceAt = NaN; glanceEnd = 0; glanceX = 0; glanceY = 0; dartX = 0; dartY = 0; dartAt = 0; energy = 0; resting = false;

  step(now) {
    const dt = isNaN(this.last) ? 0 : clamp(now - this.last, 0, 0.05);
    this.last = now;
    if (this.shown !== this.mood) [this.shown, this.since] = [this.mood, now];
    const age = now - this.since, g = new Float64Array(12), mood = this.mood;
    const set = (o) => { for (const k in o) g[k] = o[k]; };
    switch (mood) {
      case "listening": set({ 3: 0.16, 4: 0.1, 8: 2, 9: 3.5 }); break;
      case "thinking": set({ 5: 0.2, 7: -7, 8: -2, 9: -2.5, 10: -11, 11: -9 }); break;
      case "working": set({ 5: 0.06, 8: 2, 11: 3 }); break;
      case "asking": set({ 3: 0.14, 4: 0.34, 8: 1.5, 9: 4 }); break;
      case "done": set({ 3: 0.8, 8: age < 0.22 ? 9 : age < 0.5 ? -1 : 0 }); break;
      case "error": set({ 5: 0.75, 8: 5, 9: -2 }); break;
      case "asleep": set({ 6: 1, 8: 5 }); break;
      default: set({ 3: 0.1 });
    }
    let m = [0, 0, 0];
    if (this.speaking) {
      m = (this.mouth && this.mouth(now)) || babble(now);
      this.energy += (m[0] + 0.6 * m[1] + 0.5 * m[2] - this.energy) * Math.min(1, dt * 8);
      g[3] = g[3] * 0.6 + Math.max(0, 0.16 + 0.45 * this.tone);
      g[5] = g[5] * 0.6 + Math.max(0, -0.6 * this.tone);
      g[4] += 0.16 * Math.max(0, this.energy - 0.3);
      if (!this.calm) {
        g[7] += 3.4 * Math.sin(now * 0.9) + 1.6 * Math.sin(now * 2.17 + 1);
        g[8] += 5 * (this.energy - 0.28) + 1.2 * Math.sin(now * 1.43);
        g[9] += 1.8 * Math.sin(now * 0.71 + 2);
      }
      g[3] *= 1 - 0.6 * Math.min(1, m[1]);
    } else this.energy = 0;
    [g[0], g[1], g[2]] = m;
    if (mood !== "asleep" && !this.calm) {
      g[10] += 15 * this.lookX; g[11] += 8 * this.lookY; g[7] += 7 * this.lookX; g[8] += 4 * this.lookY;
      if (isNaN(this.glanceAt)) this.glanceAt = now + between(3, 7);
      if (now >= this.glanceAt) {
        this.glanceX = between(-1, 1); this.glanceY = between(-0.6, 0.5);
        this.glanceEnd = now + between(0.9, 1.8); this.glanceAt = now + between(6, 12);
      }
      if (now < this.glanceEnd && mood === "idle" && !this.speaking) {
        g[10] += 9 * this.glanceX; g[7] += 4 * this.glanceX; g[8] += 3 * this.glanceY;
      }
      if (this.speaking || mood === "listening" || mood === "thinking") {
        if (now >= this.dartAt) {
          this.dartX = between(-2.6, 2.6); this.dartY = between(-1.4, 1.4); this.dartAt = now + between(0.7, 2.2);
        }
        g[10] += this.dartX; g[11] += this.dartY;
      }
    }
    if (isNaN(this.blinkAt)) this.blinkAt = now + between(1, 3);
    if (mood !== "asleep" && now >= this.blinkAt) {
      this.blinkFrom = now; this.again = !this.again;
      this.blinkAt = now + (this.again && Math.random() < 0.2 ? 0.34 : between(2.4, 6));
    }
    if (!isNaN(this.blinkFrom)) {
      const a = now - this.blinkFrom;
      if (a < 0.11) g[6] = 1; else if (a > 0.4) this.blinkFrom = NaN;
    }
    let still = true;
    const { x, v } = this;
    for (let i = 0; i < 12; i++) {
      const w = i === 6 && g[6] < x[6] ? 24 : SPEED[i];
      for (let left = dt; left > 1e-6; left -= 0.006) {
        const s = Math.min(left, 0.006);
        v[i] += (w * w * (g[i] - x[i]) - 2 * w * v[i]) * s;
        x[i] += v[i] * s;
      }
      if (Math.abs(v[i]) > (i < 7 ? 0.004 : 0.05) || Math.abs(g[i] - x[i]) > (i < 7 ? 0.003 : 0.04)) still = false;
    }
    this.resting = still && !this.speaking && isNaN(this.blinkFrom) && now >= this.glanceEnd;
    const at = (i, most) => clamp(x[i], -most, most);
    return { w: Array.from(x.subarray(0, 7), (a) => clamp(a, 0, 1.1)), yaw: at(7, 17), pitch: at(8, 12), roll: at(9, 90), gazeX: at(10, 20), gazeY: at(11, 11) };
  }
}
const SPEED = [30, 30, 30, 7, 9, 7, 60, 5, 6, 4.5, 20, 20];

/** 没有声音数据时编的口型：一秒四五个字，一字一个样，字间合一合。 */
function babble(t) {
  const beat = t * 4.6, k = Math.floor(beat);
  const r = (n) => { const s = Math.sin(k * 12.9898 + n * 78.233) * 43758.5453; return s - Math.floor(s); };
  const pick = r(1), g = Math.sin(Math.PI * (beat - k)) * (0.55 + 0.45 * r(2));
  const s = pick < 0.4 ? [0.7, 0, 0.1] : pick < 0.62 ? [0.1, 0.8, 0] : pick < 0.85 ? [0.12, 0, 0.65] : [0.35, 0.2, 0.2];
  return s.map((a) => a * g);
}

/** 按行排的 3×3 转动。 */
function turn(yaw, pitch, roll) {
  const [cy, sy, cp, sp, cr, sr] = [yaw, pitch, roll].flatMap((d) => [Math.cos((d * Math.PI) / 180), Math.sin((d * Math.PI) / 180)]);
  const y = [cy, 0, sy, 0, 1, 0, -sy, 0, cy], p = [1, 0, 0, 0, cp, sp, 0, -sp, cp], r = [cr, -sr, 0, sr, cr, 0, 0, 0, 1];
  const mul = (a, b) => Array.from({ length: 9 }, (_, i) => [0, 1, 2].reduce((s, k) => s + a[Math.floor(i / 3) * 3 + k] * b[k * 3 + (i % 3)], 0));
  return mul(mul(r, p), y);
}

/** 画布边长是圆圈直径的几倍：转头时头发不会被切掉。 */
const ROOMY = 1.48;

/** 圆圈里的一个头。画不了三维、或者这台电脑画得太慢，就一直是平面头像。 */
class Face {
  static flat = false; // 这台电脑只用平面的
  motion = new Motion();
  constructor(box) {
    this.box = box;
    box.classList.add("face");
    box.innerHTML = '<div class="ring"></div><div class="flat"><img class="base"><img class="blink"><img class="talk"></div><canvas></canvas>';
    this.canvas = box.querySelector("canvas");
    this.shown = true;
    this.slow = 0;
    this.timer = 0;
    this.flatTimer = setInterval(() => this.flatStep(), 90);
    new ResizeObserver(() => this.nudge()).observe(box);
  }

  async who(name) {
    if (this.name === name) return;
    this.name = name;
    for (const k of ["base", "blink", "talk"]) this.box.querySelector("." + k).src = `/secretaries/${name}_${k}.webp`;
    this.box.classList.remove("live");
    if (Face.flat) return;
    try {
      const model = await readHead(`/secretaries/${name}.head`);
      if (this.name !== name) return;
      this.load(model);
      this.nudge();
    } catch (e) {
      this.giveUp(e);
    }
  }

  giveUp(why) {
    console.warn("flat head:", why);
    this.loaded = null;
    this.box.classList.remove("live");
    Face.flat = true;
  }

  show(on) {
    this.shown = on;
    if (on) this.nudge();
  }

  /** 心情、说话这些变了：接着画。 */
  nudge() {
    clearTimeout(this.timer);
    this.timer = 0;
    if (!this.waiting && this.loaded && this.shown) this.waiting = requestAnimationFrame(() => this.frame());
  }

  gl() {
    if (this.context) return this.context;
    const gl = this.canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: true, depth: true, powerPreference: "low-power" });
    if (!gl) throw new Error("no WebGL 2");
    const part = (type, code) => {
      const s = gl.createShader(type);
      gl.shaderSource(s, code);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
      return s;
    };
    const p = gl.createProgram();
    gl.attachShader(p, part(gl.VERTEX_SHADER, VERTEX));
    gl.attachShader(p, part(gl.FRAGMENT_SHADER, FRAGMENT));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    this.program = p;
    this.at = {};
    for (const k of ["turn", "gaze", "pivot", "eyeL", "eyeR", "box", "clip", "wrinkle", "w0", "w1", "misc", "face", "alpha", "wrinkles", "atlas"]) this.at[k] = gl.getUniformLocation(p, k);
    this.canvas.addEventListener("webglcontextlost", (e) => { e.preventDefault(); this.giveUp("context lost"); });
    return (this.context = gl);
  }

  load({ h, points, morphs, index, pictures }) {
    const gl = this.gl(), old = this.loaded;
    if (old) {
      old.vao.forEach((v) => gl.deleteVertexArray(v));
      old.buffers.forEach((b) => gl.deleteBuffer(b));
      old.textures.forEach((t) => gl.deleteTexture(t));
    }
    const buffers = [0, 1, 2].map(() => gl.createBuffer()), vao = [0, 1].map(() => gl.createVertexArray());
    gl.bindVertexArray(null);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffers[0]);
    gl.bufferData(gl.ARRAY_BUFFER, points, gl.STATIC_DRAW);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffers[1]);
    gl.bufferData(gl.ARRAY_BUFFER, morphs, gl.STATIC_DRAW);
    // 两套接法：会动的那批面多接 7 列位移，其余的位移是 0。
    vao.forEach((v, k) => {
      gl.bindVertexArray(v);
      const col = (i, n, type, norm, stride, off) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, n, type, norm, stride, off); };
      gl.bindBuffer(gl.ARRAY_BUFFER, buffers[0]);
      col(0, 4, gl.SHORT, false, 28, 0);
      col(1, 4, gl.BYTE, true, 28, 8);
      col(2, 2, gl.UNSIGNED_SHORT, true, 28, 12);
      col(3, 2, gl.UNSIGNED_SHORT, true, 28, 16);
      col(4, 4, gl.UNSIGNED_BYTE, true, 28, 20);
      col(5, 4, gl.UNSIGNED_BYTE, false, 28, 24);
      if (k === 0) {
        gl.bindBuffer(gl.ARRAY_BUFFER, buffers[1]);
        for (let i = 0; i < 7; i++) col(6 + i, 4, gl.SHORT, false, 56, i * 8);
      }
      gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, buffers[2]);
      if (k === 0) gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, index, gl.STATIC_DRAW);
    });
    gl.bindVertexArray(null);
    for (let i = 0; i < 7; i++) gl.vertexAttrib4f(6 + i, 0, 0, 0, 0);
    const textures = pictures.map((b) => {
      const t = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, b);
      b.close();
      gl.generateMipmap(gl.TEXTURE_2D);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      return t;
    });
    const e = gl.getError();
    if (e) throw new Error("WebGL " + e);
    this.loaded = { h, vao, buffers, textures };
  }

  frame() {
    this.waiting = 0;
    if (!this.loaded || !this.shown) return;
    const px = Math.round(this.box.clientWidth * ROOMY * devicePixelRatio * (this.box.clientWidth < 200 ? 2 : 1));
    if (px < 16) return;
    if (this.canvas.width !== px) this.canvas.width = this.canvas.height = px;
    const from = performance.now(), now = from / 1000;
    this.draw(this.motion.step(now), px);
    if (!this.box.classList.contains("live")) {
      // 头几帧等显卡真的画完，量一量：没有显卡的电脑要几百毫秒一帧，那就用平面的。
      const one = new Uint8Array(4);
      this.context.readPixels(0, 0, 1, 1, this.context.RGBA, this.context.UNSIGNED_BYTE, one);
      const took = performance.now() - from;
      if (++this.slow > 2) {
        if (took > 70) return this.giveUp(`${Math.round(took)} ms a frame`);
        this.box.classList.add("live");
      }
    }
    const wait = this.motion.resting ? clamp((Math.min(this.motion.blinkAt, this.motion.calm ? Infinity : this.motion.glanceAt) - now) * 1000, 20, 3.6e6) : 30 - (performance.now() - from);
    if (this.motion.resting && this.motion.mood === "asleep") return;
    this.timer = setTimeout(() => this.nudge(), Math.max(1, wait));
  }

  draw(p, px) {
    const gl = this.context, at = this.at, { h, vao, textures } = this.loaded;
    gl.viewport(0, 0, px, px);
    gl.clearColor(0, 0, 0, 0);
    gl.depthMask(true);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.useProgram(this.program);
    const v4 = (k, a, b, c, d) => gl.uniform4f(at[k], a, b, c, d);
    gl.uniformMatrix3fv(at.turn, true, turn(p.yaw, p.pitch, p.roll));
    gl.uniformMatrix3fv(at.gaze, true, turn(p.gazeX, p.gazeY, 0));
    v4("pivot", ...h.pivot, 0);
    v4("eyeL", ...h.eyeL, h.irisRad[0]);
    v4("eyeR", ...h.eyeR, h.irisRad[1]);
    // 圆圈直径等于平面头像边长的 1/1.18：和平面头像严丝合缝。
    const circle = h.crop[2] / 1.18, cx = h.crop[0] + h.crop[2] / 2, cy = h.crop[1] + h.crop[2] / 2;
    v4("box", cx, cy, (circle * ROOMY) / 2, 0);
    v4("clip", cx, cy, circle * (0.5 - 0.028), 0);
    v4("wrinkle", ...h.wrinkle);
    const s = p.w, open = clamp((s[0] + 0.6 * s[2] + 0.3 * s[1]) / 0.3, 0, 1), shut = clamp(s[6], 0, 1);
    v4("w0", s[0], s[1], s[2], s[3]);
    v4("w1", s[4], s[5], s[6], 0.42 + 0.58 * open * open * (3 - 2 * open));
    v4("misc", h.size, 4 * shut + 12 * shut * (1 - shut), h.q, 0);
    ["face", "alpha", "wrinkles", "atlas"].forEach((k, i) => {
      gl.activeTexture(gl.TEXTURE0 + i);
      gl.bindTexture(gl.TEXTURE_2D, textures[i]);
      gl.uniform1i(at[k], i);
    });
    const tris = (from, count) => gl.drawElements(gl.TRIANGLES, count * 3, gl.UNSIGNED_INT, from * 12);
    gl.disable(gl.BLEND);
    gl.bindVertexArray(vao[0]);
    tris(0, h.tris[0]);
    gl.bindVertexArray(vao[1]);
    tris(h.tris[0], h.tris[1]);
    // 碎发最后画，半透明
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.depthMask(false);
    tris(h.tris[0] + h.tris[1], h.tris[2]);
    gl.bindVertexArray(null);
  }

  /** 平面头像：眨眼、动嘴只是三张图淡入淡出。 */
  flatStep() {
    if (!this.shown || this.box.classList.contains("live")) return;
    const now = performance.now() / 1000, m = this.motion;
    if (isNaN(m.blinkAt) || now > m.blinkAt + 0.16) m.blinkAt = now + between(2.4, 6);
    const shut = m.mood === "asleep" || now >= m.blinkAt;
    const open = m.speaking ? babble(now).reduce((a, b) => a + b) : 0;
    this.box.querySelector(".blink").style.opacity = shut ? 1 : 0;
    this.box.querySelector(".talk").style.opacity = open > 0.25 ? 1 : 0;
  }
}
