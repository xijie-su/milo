// 米洛的两张页面：chat 是对话和设置，float 是桌面上的小头像。只管显示，事情都由 src/ 里的程序做。

const PAGE = new URLSearchParams(location.search).get("page") || "chat";
const host = (m) => (window.ipc ? window.ipc.postMessage(JSON.stringify(m)) : window.demo?.(m));
const $ = (q, from = document) => from.querySelector(q);

const SECRETARIES = [
  ["yaoguang", "安娜", "温婉周到"], ["tianxuan", "艾琳", "干练利落"], ["kaiyang", "里昂", "沉稳可靠"], ["yuheng", "伊森", "儒雅细致"],
  ["freya", "芙蕾雅", "明快开朗"], ["clara", "克拉拉", "从容优雅"], ["oscar", "奥斯卡", "稳重绅士"], ["felix", "菲利克斯", "随和温暖"],
];
const PROVIDERS = [
  { id: "openrouter", name: "OpenRouter", key: "OPENROUTER_API_KEY", get: "openrouter.ai/keys", about: "一个密钥用很多模型" },
  { id: "openai", name: "OpenAI", key: "OPENAI_API_KEY", get: "platform.openai.com/api-keys" },
  { id: "anthropic", name: "Anthropic", key: "ANTHROPIC_API_KEY", get: "console.anthropic.com/settings/keys" },
  { id: "gemini", name: "Gemini", key: "GEMINI_API_KEY", get: "aistudio.google.com/apikey" },
  { id: "deepseek", name: "DeepSeek", key: "DEEPSEEK_API_KEY", get: "platform.deepseek.com/api_keys" },
  { id: "ollama", name: "Ollama", about: "模型在这台电脑上跑，不用密钥" },
  { id: "own", name: "自己的服务", key: "OPENAI_COMPATIBLE_API_KEY", about: "任何兼容 OpenAI 接口的地址" },
];
const LANGUAGES = [["zh", "简体中文"], ["en", "English"], ["ja", "日本語"], ["ko", "한국어"], ["es", "Español"], ["fr", "Français"], ["de", "Deutsch"], ["ru", "Русский"]];
const SPEECH = [["whisper:small", "Whisper Small", "250 MB"], ["whisper:turbo", "Whisper Turbo", "1.1 GB"]];
/** 这两个只认欧洲语言。 */

/** 小东西，字和图标分开放，不拼接别人的内容进 HTML。 */
function el(tag, attrs = {}, ...inside) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else if (k === "class") e.className = v;
    else if (v === true) e.setAttribute(k, "");
    else if (v !== false && v != null) e.setAttribute(k, v);
  }
  e.append(...inside.flat().filter((x) => x != null && x !== false));
  return e;
}
const ICONS = {
  mic: "M12 3a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3Zm-6 8a6 6 0 0 0 12 0M12 17v4M9 21h6",
  live: "M4 10v4M8 7v10M12 4v16M16 7v10M20 10v4",
  send: "M12 20V5M5.500 11.500 12 5l6.500 6.500",
  stop: "M8 8h8v8H8z",
  back: "M15 5l-7 7 7 7",
  small: "M9 4v5H4M15 20v-5h5M4 4l5 5M20 20l-5-5",
  check: "M5 12.500 10 17.500 19 7",
  open: "M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5",
};
ICONS.gear = "M4 7h10M18 7h2M4 17h2M10 17h10M14 7a2 2 0 1 0 4 0 2 2 0 0 0-4 0ZM6 17a2 2 0 1 0 4 0 2 2 0 0 0-4 0Z";
function icon(name) {
  const s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  s.setAttribute("viewBox", "0 0 24 24");
  const p = document.createElementNS("http://www.w3.org/2000/svg", "path");
  p.setAttribute("d", ICONS[name]);
  s.append(p);
  return s;
}
/** 换掉里面的东西，但内容没变就不动：正按着的按钮换掉了，点击就丢了。 */
function fill(node, key, make) {
  key = JSON.stringify(key);
  if (node.key === key) return false;
  node.key = key;
  node.replaceChildren(...make().flat().filter(Boolean));
  return true;
}
const button = (cls, name, label, onclick) => el("button", { class: cls, title: label, "aria-label": label, onclick }, icon(name));

const S = {
  settings: null, keys: [], models: {}, version: "", brain: "starting", why: "", missing: "",
  label: "", tasks: new Map(), asks: [], live: false, talking: false, mood: "idle", moodUntil: 0, seen: PAGE === "chat",
  speech: { ready: null, busy: null, progress: 0, error: "" }, check: null, said: [], voice: false,
};
const set = (patch) => host({ t: "set", patch });
const busy = () => S.asks.length > 0 || S.tasks.size > 0 || ["Thinking", "Working", "Waiting for you"].includes(S.label);

let face;
function mood() {
  if (S.asks.length) return "asking";
  if (S.talking || Ears.on) return "listening";
  if (performance.now() < S.moodUntil) return S.mood;
  if (S.label === "Working") return "working";
  if (busy()) return "thinking";
  return S.brain === "error" ? "error" : "idle";
}
function feel() {
  if (!face || !S.settings) return;
  face.who(S.settings.who);
  Object.assign(face.motion, { mood: mood(), speaking: Mouth.busy, calm: matchMedia("(prefers-reduced-motion: reduce)").matches });
  face.show(S.seen);
  face.box.dataset.mood = mood();
  document.body.dataset.who = S.settings.who;
}
function flash(m, seconds = 2.4) {
  S.mood = m;
  S.moodUntil = performance.now() + seconds * 1000;
  setTimeout(feel, seconds * 1000 + 50);
}
Mouth.onchange = (on, text) => {
  if (face) face.motion.tone = on ? toneOf(text) : 0;
  feel();
};

function status() {
  if (S.brain === "starting") return T("正在启动…");
  if (S.brain === "missing") return T("还没接上 AI");
  if (S.brain === "error") return T("没连上");
  if (S.asks.length) return T("等你确认");
  if (S.talking) return T("在听");
  if (S.label === "Working") return T("正在操作");
  if (busy()) return T("在想");
  if (S.live) return T("在听，先叫一声“米洛”");
  return T("就绪");
}

/** 大脑报的错，换成看得懂的一句。 */
function plain(text) {
  const t = String(text || "");
  if (/No key|missing_key|401|Unauthorized|invalid.*api key|API key/i.test(t)) return T("密钥不对，或者没有填。到设置里看看。");
  if (/was not confirmed/.test(t)) return T("好，那就不做了。");
  if (/time limit|timed? ?out/i.test(t)) return T("等得太久，先停下了。");
  if (/Stopped after \d+ turn/.test(t)) return T("试了好几步还没做完，先停下了。");
  if (/Connect|getaddrinfo|Network|unreachable|refused/i.test(t)) return T("连不上 AI，看看网络和地址。");
  if (/no brain/.test(t)) return T("程序不完整，请重新安装米洛。");
  if (/^Task stopped|failed|Invalid event/.test(t)) return T("这一步没做成，先停下了。你再说一遍试试。") + (/: (\w+_\w+)$/.test(t) ? ` (${RegExp.$1})` : "");
  return t;
}

// ---- 听到的事 ----
window.milo = {
  hear(m) {
    const f = HEAR[m.e];
    if (!f) return;
    f(m);
    if (S.settings) draw();
  },
};
const HEAR = {
  state(m) {
    const first = !S.settings, lang = S.settings?.lang;
    Object.assign(S, { settings: m.settings, keys: m.keys, models: m.models, version: m.version });
    setLanguage(m.settings.lang);
    if (first || lang !== m.settings.lang) build();
  },
  brain(m) {
    Object.assign(S, { brain: m.state, why: plain(m.why), missing: m.what || "", label: "", asks: [], live: false });
    S.tasks.clear();
    if (m.state !== "ready") Ears.close();
    if (m.state === "error") say("note", S.why);
  },
  label(m) { S.label = m.label; },
  say(m) {
    say("milo", m.text);
    if (S.seen && S.settings.speak) Mouth.say(m.text, S.settings.lang, S.settings.voice);
  },
  error(m) {
    flash("error");
    if (S.said.at(-1)?.text !== T("没等到你点头，这一步没做。")) say("note", plain(m.text));
  },
  stopped() { say("note", T("好，停下了。")); },
  taken() { say("note", T("你动了鼠标或键盘，我先停下，让你来。要接着做，再跟我说一声。")); },
  ask(m) {
    S.asks.push({ id: m.id, text: m.text, until: performance.now() + m.seconds * 1000 });
    setTimeout(() => {
      if (!S.asks.some((a) => a.id === m.id)) return;
      S.asks = S.asks.filter((a) => a.id !== m.id);
      say("note", T("没等到你点头，这一步没做。"));
    }, m.seconds * 1000);
  },
  task(m) {
    if (m.state === "active" || m.state === "queued") {
      if (!S.tasks.has(m.id) && S.typed !== m.title) say("me", m.title);
      S.tasks.set(m.id, m.title);
      S.typed = null;
    } else {
      S.tasks.delete(m.id);
      S.asks = [];
      if (m.state === "done") flash("done");
    }
  },
  "live.state"(m) {
    S.live = m.data.on;
    if (!S.live && !S.talking) Ears.close();
    if (m.data.error) say("note", plain(m.data.error));
  },
  seen(m) {
    S.seen = m.page === PAGE;
    if (!S.seen) {
      Mouth.hush();
      if (S.live || S.talking) Ears.close();
    } else if (S.live) listen().catch(() => {});
  },
  check(m) { S.check = m; },
  speech(m) {
    const s = S.speech;
    if (m.ready) s.ready = m.ready;
    if (m.progress != null) [s.busy, s.progress, s.error] = [m.model, m.progress, ""];
    if (m.done != null) {
      s.busy = null;
      s.error = m.error ? T("没下载成，稍后再试一次。") : "";
      s.ready = (s.ready || []).filter((x) => x !== m.model).concat(m.done === "ready" ? [m.model] : []);
      if (m.done === "ready" && PAGE === "chat") set({ stt: m.model });
      if (m.done === "missing" && PAGE === "chat" && S.settings.stt === m.model) set({ stt: "" });
    }
  },
  usage(m) { S.book = m.book; },
  note(m) { S.letter = m.state === "sent" ? { state: "sent" } : { ...S.letter, state: m.state }; },
};

function say(who, text) {
  if (!text) return;
  S.said.push({ who, text });
  if (S.said.length > 200) S.said.shift();
}

// ---- 说话 ----
function listen() {
  return Ears.open((pcm) => host({ t: "audio", pcm })).catch((e) => {
    S.talking = S.live = false;
    say("note", T("用不了麦克风。到 Windows 设置 > 隐私和安全性 > 麦克风，打开“让桌面应用访问麦克风”。"));
    draw();
    throw e;
  });
}
const canHear = () => {
  if (S.settings.stt) return true;
  host({ t: "chat" });
  open("hear");
  return false;
};
/** 按住说话，松手就发；轻点一下就一直听到再点一下。 */
function talkButton(b) {
  const start = () => {
    if (S.talking) return endTalk();
    if (!canHear()) return;
    S.talkFrom = performance.now();
    Mouth.hush();
    S.talking = true;
    listen().catch(() => {});
    draw();
  };
  b.addEventListener("pointerdown", start);
  b.addEventListener("keydown", (e) => { if ((e.key === "Enter" || e.key === " ") && !e.repeat) { e.preventDefault(); start(); } });
  return b;
}
function endTalk() {
  if (!S.talking) return;
  S.talking = false;
  setTimeout(() => { Ears.close(); host({ t: "audio_end" }); draw(); }, 150); // 最后一个字的尾音
  draw();
}
for (const up of ["pointerup", "pointercancel"]) addEventListener(up, () => { if (S.talking && performance.now() - S.talkFrom > 400) endTalk(); });
function toggleLive() {
  if (S.live) {
    host({ t: "live", on: false });
    S.live = false;
    Ears.close();
  } else if (canHear()) {
    host({ t: "live", on: true });
    listen().catch(() => host({ t: "live", on: false }));
  }
  draw();
}

function send(text) {
  text = text.trim();
  if (!text) return;
  Mouth.hush();
  S.typed = text;
  host({ t: "both", say: { e: "typed", text } });
  host({ t: "send", text });
}
HEAR.typed = (m) => { S.typed = m.text; say("me", m.text); };
const answer = (id, ok) => {
  host({ t: "confirm", id, ok });
  host({ t: "both", say: { e: "answered", id } });
};
HEAR.answered = (m) => { S.asks = S.asks.filter((a) => a.id !== m.id); };

// ---- 画面 ----
let build, draw = () => {}, open = () => {};

// 大脑问的是它自己的写法：press return (button "Send" in dialog "…")。说成人话；认不出的照原样。
function plainAsk(text) {
  const m = /^(press|hold|type|click|double|right|open)\s+(?:"((?:[^"\\]|\\.)*)"|([^("]*))\s*(?:\((.*)\))?/s.exec(text);
  if (!m) return text;
  const whole = /\(task "(.*)"\)/s.exec(text)?.[1];
  if (whole) return T("这件事要动到重要的东西：“{x}”。允许后，后面的步骤大多不再问你；真正删除、发送的那一下还会再问。").replace("{x}", () => whole);
  const [, verb, quoted, bare, what = ""] = m;
  const put = (zh, x) => T(zh).replace("{x}", () => (x.length > 120 ? x.slice(0, 120) + "…" : x));
  const name = (verb === "press" || verb === "hold" // Enter in a text is not a click on it
    ? /(?:button|link|menuitem|tab|row|cell|checkbox|radio|image|group)\s+"([^"]+)"/
    : /(?:button|link|menuitem|tab|row|cell|field|checkbox|radio|combobox|document|text|image|group)\s+"([^"]+)"/).exec(what)?.[1];
  const inside = /in dialog "([^"]+)"/.exec(what)?.[1];
  const said = (quoted ?? "").replace(/\\n/g, " ⏎ ").replace(/\\(.)/g, "$1");
  const keys = (bare ?? "").trim();
  const first = verb === "type" ? put("要输入“{x}”。", said)
    : verb === "open" ? put("要打开“{x}”。", said || keys)
    : verb === "press" && /^(.*\+)?(del|delete|backspace)$/i.test(keys) ? T("要按删除键，选中的东西会被删掉。")
    : name ? put("要点“{x}”。", name)
    : verb === "press" || verb === "hold" ? put("要按 {x}。", keys.split("+").map((k) => ({ return: "Enter", enter: "Enter", esc: "Esc" }[k] || (k.startsWith("#") ? k : k[0]?.toUpperCase() + k.slice(1)))).join("+"))
    : T("要点一下屏幕。");
  const enter = /return|enter|\\n/.test(keys + (quoted ?? "")) ? T("按 Enter 可能会把内容发出去。") : "";
  const all = what.includes("replaces all the text there") ? T("原来写的文字会全部没了。") : "";
  return [first, all, inside && put("在“{x}”里。", inside), all ? "" : enter].filter(Boolean).join(" ");
}

function askCard(a) {
  return el("div", { class: "ask" },
    el("b", {}, T("这一步要你点头")), el("p", {}, plainAsk(a.text)),
    el("div", { class: "row" },
      el("button", { class: "soft", onclick: () => answer(a.id, false) }, T("不要")),
      el("button", { class: "main", onclick: () => answer(a.id, true) }, T("允许"))));
}

if (PAGE === "float") {
  document.body.className = "float";
  build = () => {
    const box = el("div");
    $("#app").replaceChildren(el("div", { id: "bubble" }), el("div", { id: "pet" }, box, el("div", { id: "tools" })));
    face = new Face(box);
    let down = null;
    box.addEventListener("pointerdown", (e) => { down = [e.screenX, e.screenY, e.clientX, e.clientY]; box.setPointerCapture(e.pointerId); }); // 手快滑出头像也算
    box.addEventListener("pointermove", (e) => {
      if (down && Math.hypot(e.screenX - down[0], e.screenY - down[1]) > 4) { host({ t: "drag", x: down[2], y: down[3] }); down = null; }
    });
    box.addEventListener("pointerup", () => { if (down) { down = null; host({ t: "chat" }); } });
    box.title = T("点一下打开对话，按住可以拖走");
  };
  let hideAt = 0, shown = 0, size = "";
  draw = () => {
    const last = S.said[S.said.length - 1];
    if (S.said.length !== shown) { shown = S.said.length; hideAt = performance.now() + 6000 + (last?.text.length || 0) * 120; }
    const show = S.asks.length ? askCard(S.asks[0])
      : busy() ? el("p", {}, S.tasks.size ? [...S.tasks.values()][0] : status(), el("i", {}, status() + " · " + T("连按两次 Esc 停下")))
      : last && last.who !== "me" && performance.now() < hideAt ? el("p", {}, last.text) : null;
    fill($("#bubble"), show?.outerHTML, () => [show]);
    $("#bubble").hidden = !show;
    fill($("#tools"), [busy(), S.talking, S.settings.lang], () => [busy() ? button("", "stop", T("停下"), () => host({ t: "stop" })) : talkButton(button(S.talking ? "on" : "", "mic", T("说话"), null))]);
    feel();
    const r = $("#app").getBoundingClientRect(), want = Math.ceil(r.width) + "x" + Math.ceil(r.height);
    if (want !== size) { size = want; host({ t: "size", w: Math.ceil(r.width), h: Math.ceil(r.height) }); }
    clearTimeout(draw.timer);
    if (show && !busy()) draw.timer = setTimeout(draw, Math.max(200, hideAt - performance.now() + 50));
  };
} else {
  let page = "home";
  build = () => {
    const input = el("textarea", { rows: 1, placeholder: T("交代一件事"), onkeydown: (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); go(); } } });
    input.addEventListener("input", () => { draw(); input.style.height = "auto"; const h = input.scrollHeight; input.style.height = Math.min(h, 120) + "px"; input.style.overflowY = h > 120 ? "auto" : "hidden"; });
    const go = () => { if (S.brain === "missing") return open("ai"); send(input.value); input.value = ""; input.style.height = "auto"; };
    const box = el("div");
    $("#app").replaceChildren(
      el("div", { id: "home" },
        el("header", {}, el("div", { id: "who" }, el("b"), el("span")), button("tool", "small", T("缩成桌面头像"), () => host({ t: "float" })), button("tool", "gear", T("设置"), () => open("settings"))),
        el("div", { id: "stage" }, box, el("h1"), el("div", { id: "ideas" })),
        el("div", { id: "talk", "aria-live": "polite" }, el("div", { id: "now" })),
        el("footer", {}, input, el("div", { id: "act" }))),
      el("div", { id: "page", hidden: true }));
    face = new Face(box);
    build.go = go;
    drawn = undefined;
    open(page);
  };
  let drawn; // 最后画出来的那句
  draw = () => {
    const [, name] = SECRETARIES.find(([id]) => id === S.settings.who) || SECRETARIES[0];
    $("#who b").textContent = T(name);
    $("#who span").textContent = status();
    const empty = !S.said.length && !S.asks.length;
    $("#home").classList.toggle("empty", empty);
    $("#stage h1").textContent = greeting();
    fill($("#ideas"), [empty, S.brain === "missing", S.settings.setup_done], () => (empty ? starters() : []));
    const talk = $("#talk"), now = $("#now"), last = S.said.at(-1);
    let more = last !== drawn;
    for (const said of S.said.slice(S.said.indexOf(drawn) + 1)) now.before(el("div", { class: "say " + said.who }, said.text));
    drawn = last;
    more = fill(now, [S.asks, busy()], () => (S.asks.length ? S.asks.map(askCard) : busy() ? [el("div", { class: "busy" }, el("i"), el("i"), el("i"))] : [])) || more;
    if (more) talk.scrollTop = talk.scrollHeight;
    const words = !!$("textarea").value.trim();
    fill($("#act"), [busy(), words, S.live, S.talking], () =>
      busy() ? [button("round danger", "stop", T("停下"), () => host({ t: "stop" }))]
        : words ? [button("round main", "send", T("发送"), build.go)]
        : [button("round " + (S.live ? "on" : ""), "live", S.live ? T("别听了") : T("免手对话：说“米洛”就行"), toggleLive),
           talkButton(button("round main " + (S.talking ? "on" : ""), "mic", T("按住说话"), null))]);
    feel();
    if (page !== "home") PAGES[page]?.redraw?.();
  };
  const greeting = () => {
    const h = new Date().getHours();
    return T(h < 5 || h >= 22 ? "夜深了" : h < 11 ? "早上好" : h < 13 ? "中午好" : h < 18 ? "下午好" : "晚上好") + T("，要我做什么？");
  };
  /** 空白时：先把该接的接上，再给几句能照着说的。 */
  const starters = () => {
    if (S.brain === "missing") return [card(T("先接上一个 AI"), T("填一个密钥就行，也可以用自己电脑上的模型。"), T("去接上"), () => open("ai"))];
    if (!S.settings.setup_done) {
      return [card(T("让米洛操作这台电脑？"),
        T("你交代事情时，它会看屏幕截图，替你点鼠标、打字。截图只发给你选的 AI。发送、删除、付款之前都会先问你。连按两次 Esc 随时停下。"),
        T("允许"), () => set({ consent: true, act: true, setup_done: true }), T("只看，不动手"), () => set({ act: false, setup_done: true }))];
    }
    return [T("打开计算器，算 128 乘 36"), T("看看我屏幕上是什么"), T("打开浏览器，查一下明天的天气")].map((t) => el("button", { class: "idea", onclick: () => send(t) }, t));
  };
  const card = (title, text, yes, onyes, no, onno) => el("div", { class: "card first" }, el("b", {}, title), el("p", {}, text),
    el("div", { class: "row" }, no && el("button", { class: "soft", onclick: onno }, no), el("button", { class: "main", onclick: onyes }, yes)));

  // ---- 设置 ----
  open = (name) => {
    page = name === "home" ? "home" : name;
    S.check = null;
    const p = $("#page");
    $("#home").hidden = page !== "home";
    p.hidden = page === "home";
    if (page === "home") return draw();
    const { title, body, back = "settings" } = PAGES[page];
    p.replaceChildren(el("header", {}, button("tool", "back", T("返回"), () => open(back)), el("h2", {}, T(title))), el("div", { class: "scroll" }));
    PAGES[page].redraw = () => {
      const scroll = $(".scroll", p), at = scroll.scrollTop, active = document.activeElement?.id;
      if (active && $("#" + active, scroll)) return PAGES[page].soft?.(scroll); // 正在填字，别把它换掉
      if (fill(scroll, [S.settings, S.keys, S.speech, S.check, S.book, speechSynthesis.getVoices().length], body)) scroll.scrollTop = at;
    };
    PAGES[page].redraw();
  };
  const row = (title, note, onclick) => el("button", { class: "line", onclick }, el("span", {}, title), el("em", {}, note || ""));
  const group = (...inside) => el("div", { class: "card" }, ...inside);
  const hint = (t) => el("p", { class: "hint" }, t);
  const toggle = (title, on, onclick, note) => el("button", { class: "line switch", role: "switch", "aria-checked": String(on), onclick }, el("span", {}, title, note && el("small", {}, note)), el("i"));
  const pick = (title, on, onclick, note) => el("button", { class: "line pick", role: "radio", "aria-checked": String(on), onclick }, el("span", {}, title, note && el("small", {}, note)), on && icon("check"));
  const link = (text, url) => el("button", { class: "link", onclick: () => host({ t: "link", url }) }, text, icon("open"));
  const provider = () => PROVIDERS.find((p) => p.id === S.settings.provider);

  const PAGES = {
    settings: {
      title: "设置", back: "home",
      body: () => {
        const s = S.settings;
        return [
          group(row(T("AI 模型"), provider() ? T(provider().name) : T("还没接上"), () => open("ai")),
            row(T("你的秘书"), T(SECRETARIES.find(([id]) => id === s.who)[1]), () => open("who")),
            row(T("语言"), LANGUAGES.find(([id]) => id === s.lang)?.[1], () => open("lang"))),
          group(toggle(T("让米洛操作这台电脑"), s.consent && s.act, () => set(s.consent && s.act ? { act: false } : { consent: true, act: true, setup_done: true }), T("关掉后只看、只说，不动鼠标键盘"))),
          group(toggle(T("念出回复"), s.speak, () => { Mouth.hush(); set({ speak: !s.speak }); }),
            s.speak && row(T("用哪个声音"), "", () => open("voice")),
            row(T("听你说话"), s.stt ? (SPEECH.find(([id]) => id === s.stt)?.[1] || "OpenAI") : T("还没选"), () => open("hear"))),
          group(row(T("用量"), "", () => { host({ t: "usage" }); open("usage"); }), row(T("隐私"), "", () => open("privacy")), row(T("关于"), S.version, () => open("about"))),
          group(row(T("退出米洛"), "", () => host({ t: "quit" }))),
        ];
      },
    },
    ai: {
      title: "AI 模型",
      soft: (scroll) => $("#checked", scroll)?.replaceChildren(...checked()),
      body: () => {
        const p = provider(), s = S.settings;
        const list = group(...PROVIDERS.map((x) => pick(T(x.name), x.id === s.provider, () => { S.check = null; set({ provider: x.id }); }, x.about && T(x.about))));
        if (!p) return [hint(T("米洛要接一个能看图的 AI 才能干活。选一家：")), list];
        const field = (id, title, value, holder, type = "text") => el("label", { class: "field" }, title, el("input", { id, type, value, placeholder: holder, autocomplete: "off", spellcheck: "false" }));
        const have = p.key && S.keys.includes(p.key);
        const save = () => {
          const v = (id) => $("#" + id)?.value.trim();
          const patch = { models: { ...s.models, [p.id]: v("model") || "" } };
          if (p.id === "own") patch.url = v("url");
          document.activeElement?.blur();
          if (v("key")) host({ t: "key", name: p.key, value: v("key") });
          set(patch);
          S.check = { waiting: true };
          host({ t: "check" });
          draw();
        };
        return [list, group(
          p.id === "own" && field("url", T("地址"), s.url, "http://192.168.1.10:8000/v1", "url"),
          p.key && field("key", p.id === "own" ? T("密钥（没有就空着）") : T("密钥"), "", have ? T("已保存，要换就粘贴新的") : T("粘贴到这里"), "password"),
          field("model", T("模型"), s.models[p.id] || "", S.models[p.id] || T("模型名称")),
          el("div", { class: "row" }, p.get ? link(T("去拿密钥"), "https://" + p.get) : el("span"), el("button", { class: "main", onclick: save }, T("保存并试一下"))),
          el("div", { id: "checked" }, ...checked())),
          hint(p.id === "ollama" ? T("先装好 Ollama，再在终端运行 ollama pull，把模型下载到这台电脑。") : T("密钥存在 Windows 凭据管理器里，只交给米洛自己的程序，用来连你选的这一家。"))];
      },
    },
    who: {
      title: "你的秘书",
      body: () => [el("div", { class: "people" }, SECRETARIES.map(([id, name, about]) => el("button", { class: "person", "aria-pressed": String(id === S.settings.who), "data-who": id, onclick: () => set({ who: id }) },
        el("img", { src: `/secretaries/${id}_base.webp`, alt: "" }), el("b", {}, T(name)), el("small", {}, T(about)))))],
    },
    lang: { title: "语言", body: () => [group(...LANGUAGES.map(([id, name]) => pick(name, id === S.settings.lang, () => set({ lang: id, voice: "" }))))] },
    voice: {
      title: "用哪个声音",
      body: () => {
        const all = Mouth.voices(S.settings.lang);
        const use = S.settings.voice || all[0]?.name;
        const sample = T("你好，我是米洛。有什么事，交给我就好。");
        return [all.length ? group(...all.map((v) => pick(v.name.replace(/^Microsoft /, ""), v.name === use, () => { Mouth.hush(); set({ voice: v.name }); Mouth.say(sample, S.settings.lang, v.name); })))
          : hint(T("Windows 里还没有这种语言的声音。")),
          hint(T("声音是 Windows 自带的，在这台电脑上念。想多几个：Windows 设置 > 时间和语言 > 语音 > 添加语音。"))];
      },
    },
    hear: {
      title: "听你说话",
      body: () => {
        const { ready, busy: loading, progress, error } = S.speech, s = S.settings;
        return [hint(T("把说的话变成字的模型。在这台电脑上听，声音不出门；第一次用要下载。")),
          group(...SPEECH.map(([id, name, size], i) => {
            const have = ready?.includes(id), doing = loading === id;
            const note = doing ? T("正在下载") + ` ${Math.round(progress * 100)}%` : have ? T("已下载") : T("要下载") + ` ${size}` + (i === 0 ? " · " + T("推荐") : "");
            return el("div", { class: "model" }, pick(name, s.stt === id, () => (have ? set({ stt: id }) : !loading && (Object.assign(S.speech, { busy: id, progress: 0, error: "" }), host({ t: "speech", install: true, model: id }), draw())), note),
              doing && el("progress", { value: progress, max: 1 }), have && !doing && el("button", { class: "link", onclick: () => host({ t: "speech", install: false, model: id }) }, T("删掉")));
          }), S.keys.includes("OPENAI_API_KEY") && pick("OpenAI", s.stt === "openai", () => set({ stt: "openai" }), T("声音会发给 OpenAI"))),
          error && el("p", { class: "bad" }, error)];
      },
    },
    usage: {
      title: "用量",
      body: () => {
        const book = S.book || {}, day = (n) => { const d = new Date(Date.now() - n * 864e5); return [d, `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`]; };
        const sum = (o) => Object.values(o || {}).reduce((a, u) => [a[0] + u.input, a[1] + u.output, a[2] + u.requests], [0, 0, 0]);
        const week = [6, 5, 4, 3, 2, 1, 0].map((n) => { const [d, k] = day(n); return { d, use: sum(book[k]), today: !n }; });
        const most = Math.max(1, ...week.map((w) => w.use[0] + w.use[1])), now = week[6].use, models = {};
        for (let n = 0; n < 7; n++) for (const [m, u] of Object.entries(book[day(n)[1]] || {})) models[m] = (models[m] || 0) + u.input + u.output;
        const short = new Intl.NumberFormat(S.settings.lang, { notation: "compact", maximumFractionDigits: 1 });
        const weekday = new Intl.DateTimeFormat(S.settings.lang, { weekday: "short" });
        return [group(el("b", {}, T("今天")), el("div", { class: "big" }, short.format(now[0] + now[1]), el("small", {}, "token")),
          el("div", { class: "three" }, [["读入", now[0]], ["写出", now[1]], ["问了", now[2]]].map(([t, n]) => el("div", {}, el("small", {}, T(t)), el("b", {}, short.format(n)))))),
          group(el("b", {}, T("最近 7 天")), el("div", { class: "bars" }, week.map((w) => el("div", { class: w.today ? "today" : "" }, el("small", {}, w.use[0] + w.use[1] ? short.format(w.use[0] + w.use[1]) : ""), el("i", { style: `height:${Math.max(3, (110 * (w.use[0] + w.use[1])) / most)}px` }), el("span", {}, weekday.format(w.d)))))),
          Object.keys(models).length > 0 && group(...Object.entries(models).sort((a, b) => b[1] - a[1]).map(([m, n]) => el("div", { class: "line" }, el("span", {}, m), el("em", {}, short.format(n))))),
          hint(T("只算这台电脑问模型用掉的，记在本机，只有数字，没有说过的话。"))];
      },
    },
    privacy: {
      title: "隐私",
      body: () => [group(el("p", {}, T("你交代事情时，米洛把屏幕截图和你说的话发给你选的 AI，不经过我们。没有事的时候不截屏。")), el("p", {}, T("说过的话不上传，关掉米洛就没有了。"))),
        group(toggle(T("每天报一次“今天有人在用”"), !S.settings.count_off, () => set({ count_off: !S.settings.count_off }), T("只有系统、版本和语言三样，没有编号，认不出是谁。"))),
        group(link(T("看完整的隐私说明"), "https://github.com/xijie-su/milo/blob/main/PRIVACY.md"))],
    },
    about: {
      title: "关于",
      body: () => [group(el("b", {}, "米洛 Milo " + S.version), el("p", {}, T("Windows 预览版。纯开源免费（个人及年营收 100 万美元以下团队）；年营收超 100 万美元需邮件协商商业授权（请通过下方留言或 GitHub 联系）。上游 Freefall 保留 MIT 许可。"))),
        group(link("github.com/xijie-su/milo", "https://github.com/xijie-su/milo")),
        letter()],
    },
  };
  /** 留言给开发者。敲字时不重画，免得光标跑掉。 */
  const letter = () => {
    const l = (S.letter ||= {}), left = (e, most) => (e.value = [...e.value].slice(0, most).join(""));
    const say = { sent: "收到了，谢谢你。明天可以再写一条。", many: "今天已经写过了，明天再来。", failed: "没发出去。检查一下网络，再点一次“发送”。" }[l.state] || "直接送到开发者的服务器，一起带上的只有设备种类、版本号和界面语言。每天一条，最多 500 字。别写密码和病情。";
    const send = el("button", { class: "main", disabled: l.state === "sending" || !l.text?.trim(), onclick: () => { host({ t: "note", text: l.text, contact: l.contact || "" }); l.state = "sending"; draw(); } }, T(l.state === "sending" ? "正在发…" : "发送"));
    const size = el("small", {}, `${[...(l.text || "")].length} / 500`);
    const text = el("textarea", { id: "letter", rows: 5, placeholder: T("哪里好用，哪里不好用，还想要什么"), oninput: (e) => { l.text = left(e.target, 500); size.textContent = `${[...l.text].length} / 500`; send.disabled = !l.text.trim(); } });
    text.value = l.text || "";
    return group(el("b", {}, T("留言给开发者")), el("label", { class: "field" }, T("留言"), text),
      el("label", { class: "field" }, T("联系方式"), el("input", { id: "reach", value: l.contact || "", placeholder: T("想要回复就留一个，微信、邮箱都行，可以不填"), autocomplete: "off", oninput: (e) => { l.contact = left(e.target, 100); } })),
      el("div", { class: "row" }, size, send), el("p", { class: l.state === "sent" ? "good" : l.state === "failed" ? "bad" : "hint" }, T(say)));
  };
  const checked = () => {
    const c = S.check;
    if (!c) return [];
    if (c.waiting) return [el("p", { class: "hint" }, T("正在问它一句话…"))];
    if (c.ok) return [el("p", { class: "good" }, T("通了，可以用。"))];
    return [el("p", { class: "bad" }, c.what === "key" ? T("还没填密钥。") : c.what === "url" ? T("地址要以 http:// 或 https:// 开头。") : c.what === "model" ? T("还没填模型名称。") : plain(c.why))];
  };
  addEventListener("keydown", (e) => { if (e.key === "Escape" && page !== "home") open(PAGES[page].back || "settings"); });
}

/** 这句话该笑着说还是抱歉地说。 */
function toneOf(text) {
  const has = (w) => w.some((x) => text.toLowerCase().includes(x));
  if (has(["抱歉", "对不起", "失败", "没成功", "没找到", "找不到", "打不开", "不行", "没能", "sorry", "couldn't", "can't", "ごめん", "すみません", "失敗", "죄송", "실패", "lo siento", "no pude", "désolé", "leider", "к сожалению", "не удалось"])) return -0.8;
  if (has(["好了", "完成", "搞定", "你好", "谢谢", "！", "done", "great", "hello", "thank", "できました", "こんにちは", "됐어요", "안녕", "listo", "hola", "bonjour", "merci", "fertig", "hallo", "готово", "привет"])) return 0.8;
  return 0.1;
}

setInterval(() => { if (S.seen && face && (Ears.on || Mouth.busy)) face.nudge(); }, 200);
speechSynthesis.onvoiceschanged = () => { if (S.settings) draw(); };
host({ t: "ready" });
