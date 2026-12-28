//! The session thread: starts the brain that ships with Milo, talks to it, sends the screen while a
//! request runs, and does what the brain says. The windows only see [`Ui`] messages.

use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::net::{SocketAddr, TcpListener};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::rc::Rc;
use std::sync::Arc;
use std::sync::mpsc::{Receiver, RecvTimeoutError, TryRecvError};
use std::time::{Duration, Instant};

use freefall_client_core::backend::{Accessibility, AxAction, Front, Input};
use freefall_client_core::plan::PlannedEvent;
use freefall_client_core::privacy::{AxNode, TargetBinding};
use freefall_client_core::protocol::{AxElement, AxFocus, BrainEvent, Mode, Point};
use freefall_client_core::safety::ConfirmPolicy;
use freefall_client_core::transport::WsTransport;
use freefall_client_core::{Client, ClientConfig, owner};
use freefall_windows::brain::{self, StartedBrain};
use freefall_windows::win::monitor::Monitor;
use freefall_windows::win::probe;
use serde_json::{Value, json};
use windows::Win32::Foundation::{HWND, POINT, RECT};
use windows::Win32::UI::WindowsAndMessaging::{
    FindWindowW, GWL_EXSTYLE, GetCursorPos, GetWindowLongPtrW, GetWindowRect, IsIconic, IsWindowVisible, SetWindowLongPtrW,
    WS_EX_LAYERED, WS_EX_TRANSPARENT,
};
use windows_core::{PCWSTR, w};

use crate::daily::NO_WINDOW;
use crate::settings::{SPEECH_MODELS, Settings};
use crate::{keys, open};

/// Asked of the session thread.
pub enum Cmd {
    /// New settings: the brain starts again when they matter to it.
    Settings(Box<Settings>),
    Send(String),
    Stop,
    Confirm { id: String, ok: bool },
    Audio(Vec<u8>),
    AudioEnd,
    Live(bool),
    /// Ask the chosen model for one word.
    Check,
    Speech { install: bool, model: String },
    SpeechStatus,
    Quit,
}

/// What the session tells the windows.
#[derive(Clone)]
pub struct Ui {
    /// A message for both pages.
    pub tell: Arc<dyn Fn(Value) + Send + Sync>,
    /// Milo is about to use the mouse and keyboard: returns once its own windows are out of the way.
    pub step_aside: Arc<dyn Fn() + Send + Sync>,
    /// The screen is being looked at (true) or not any more.
    pub watching: Arc<dyn Fn(bool) + Send + Sync>,
}

/// No request for this long: no more screenshots until the next one.
const REST_AFTER: Duration = Duration::from_secs(6);
const FRAME_EVERY: Duration = Duration::from_millis(350);
/// What has the keyboard focus, for the brain's safety gate.
const STATE_EVERY: Duration = Duration::from_millis(150);
const RESTING: &str = "resting: nothing was asked";

/// Keeps Milo's own windows out of the way of what it clicks and types.
struct Polite {
    inner: Box<dyn Input>,
    aside: Rc<Cell<bool>>,
    ui: Ui,
}

fn shown(class: PCWSTR) -> Option<HWND> {
    // SAFETY: plain window calls.
    unsafe {
        let w = FindWindowW(class, None).ok()?;
        (IsWindowVisible(w).as_bool() && !IsIconic(w).as_bool()).then_some(w)
    }
}

/// The floating Milo, while Milo itself uses the mouse where it stands: clicks go through it to what is under it.
/// All other times the user can click it, also during a request.
struct Through(HWND, isize);

impl Through {
    fn new(events: &[PlannedEvent]) -> Option<Through> {
        let w = shown(w!("MiloFloat"))?;
        let (mut r, mut p) = (RECT::default(), POINT::default());
        // SAFETY: writes the two structs; the style is changed as tao's `set_ignore_cursor_events` does, and put back.
        unsafe {
            GetWindowRect(w, &mut r).ok()?;
            let _ = GetCursorPos(&mut p);
            let on = |x: f64, y: f64| x >= r.left as f64 - 2.0 && x <= r.right as f64 + 2.0 && y >= r.top as f64 - 2.0 && y <= r.bottom as f64 + 2.0;
            let mouse = |e: &PlannedEvent| match e {
                PlannedEvent::MouseMove { x, y } => on(*x, *y),
                PlannedEvent::MouseDown { .. } | PlannedEvent::MouseUp { .. } | PlannedEvent::Scroll { .. } => on(p.x as f64, p.y as f64),
                _ => false,
            };
            if !events.iter().any(mouse) {
                return None;
            }
            let was = GetWindowLongPtrW(w, GWL_EXSTYLE);
            SetWindowLongPtrW(w, GWL_EXSTYLE, was | (WS_EX_LAYERED | WS_EX_TRANSPARENT).0 as isize);
            Some(Through(w, was))
        }
    }
}

impl Drop for Through {
    fn drop(&mut self) {
        std::thread::sleep(Duration::from_millis(60)); // the last click has been delivered by then
        // SAFETY: our own window.
        unsafe { SetWindowLongPtrW(self.0, GWL_EXSTYLE, self.1) };
    }
}

/// The app in front goes by the name the brain opened it with ("Calculator"), not by its program's ("CalculatorApp").
struct Named {
    inner: Box<dyn Accessibility>,
    opened: Rc<RefCell<Option<(String, u32)>>>,
}

impl Accessibility for Named {
    fn front(&mut self) -> Option<Front> {
        let mut f = self.inner.front()?;
        if let Some((name, pid)) = &*self.opened.borrow()
            && *pid == f.target.pid
        {
            f.name = name.clone();
        }
        Some(f)
    }
    fn focus(&mut self, target: TargetBinding) -> Option<AxFocus> {
        self.inner.focus(target)
    }
    fn tree(&mut self, target: TargetBinding, region: [f64; 4], frame: [u32; 2]) -> Result<Vec<AxNode>, String> {
        self.inner.tree(target, region, frame)
    }
    fn act(&mut self, target: TargetBinding, element: &AxElement, action: &AxAction) -> Result<&'static str, String> {
        self.inner.act(target, element, action)
    }
}

impl Input for Polite {
    fn name(&self) -> &'static str {
        self.inner.name()
    }
    fn post(&mut self, events: &[PlannedEvent], mode: Mode, target: Option<TargetBinding>) -> Result<&'static str, String> {
        if !self.aside.replace(true) || shown(w!("MiloChat")).is_some() {
            (self.ui.step_aside)();
        }
        probe::give_back_focus();
        let _through = Through::new(events);
        self.inner.post(events, mode, target)
    }
    fn held(&self) -> Vec<String> {
        self.inner.held()
    }
    fn release_all(&mut self) -> Result<Vec<String>, String> {
        self.inner.release_all()
    }
    fn let_go(&mut self) -> Result<Vec<String>, String> {
        self.inner.let_go()
    }
}

struct Session {
    // Dropped in this order: the client lets go of the keys, then the brain ends.
    c: Client<WsTransport>,
    brain: StartedBrain,
    aside: Rc<Cell<bool>>,
    /// Requests the brain has open, and its last label.
    open: Vec<String>,
    label: String,
    asked: Instant,
    last_frame: Option<Instant>,
    /// How long the last picture took, with the controls read for it.
    frame_cost: Duration,
    last_state: Option<Instant>,
    resting: bool,
    live: bool,
    /// Said while something else was being done: that is stopped first, then this is asked.
    next: Option<String>,
    log: Vec<String>,
}

pub struct Engine {
    ui: Ui,
    settings: Settings,
    install: PathBuf,
    s: Option<Session>,
    /// When a brain that would not start may be tried again by itself.
    failed: bool,
}

/// `<install>\brain\python\python.exe`, next to Milo.exe.
fn python(install: &Path) -> PathBuf {
    install.join("brain").join("python").join("python.exe")
}

impl Engine {
    pub fn run(ui: Ui, settings: Settings, install: PathBuf, rx: Receiver<Cmd>) {
        if let Err(e) = freefall_windows::win::init() {
            (ui.tell)(json!({"e": "brain", "state": "error", "why": e}));
            return;
        }
        let mut me = Engine { ui, settings, install, s: None, failed: false };
        loop {
            if me.s.is_none() && !me.failed {
                me.connect();
            }
            // With a session the brain's messages set the pace; without one, wait for the user.
            let next = match me.s {
                Some(_) => rx.try_recv().map_err(|e| e == TryRecvError::Disconnected),
                None => rx.recv_timeout(Duration::from_secs(3600)).map_err(|e| e == RecvTimeoutError::Disconnected),
            };
            match next {
                Ok(Cmd::Quit) | Err(true) => break,
                Ok(cmd) => {
                    if let Err(e) = me.obey(cmd) {
                        me.lost(e);
                    }
                    continue; // everything waiting first: audio comes in quick pieces
                }
                Err(false) => {}
            }
            if me.s.is_some()
                && let Err(e) = me.turn()
            {
                me.lost(e);
            }
        }
    }

    fn tell(&self, v: Value) {
        (self.ui.tell)(v);
    }

    /// The session ended by itself: say why, and start again at the next request.
    fn lost(&mut self, e: String) {
        let mut why = e;
        if let Some(mut s) = self.s.take()
            && let Some(more) = s.brain.exited()
        {
            why = more;
        }
        (self.ui.watching)(false);
        self.failed = true;
        self.tell(json!({"e": "brain", "state": "error", "why": last_line(&why)}));
    }

    fn command(&self, args: &[String]) -> Command {
        let mut cmd = Command::new(python(&self.install));
        cmd.args(["-I", "-B", "-u", "-m", "freefall.cli"]).args(args);
        self.surround(&mut cmd);
        cmd
    }

    /// The environment of every brain process: only the key of the chosen company, the language, no window.
    fn surround(&self, cmd: &mut Command) {
        for (k, _) in std::env::vars() {
            if k.to_uppercase().ends_with("_API_KEY") {
                cmd.env_remove(k);
            }
        }
        let mut given = BTreeMap::new();
        let wanted = self.settings.provider().map(|p| p.key).into_iter().chain((self.settings.stt == "openai").then_some("OPENAI_API_KEY"));
        for name in wanted.filter(|k| !k.is_empty()) {
            if let Some(key) = keys::get(name) {
                given.insert(name, key);
            }
        }
        cmd.env("FREEFALL_APP_KEYS", given.keys().copied().collect::<Vec<_>>().join(","));
        cmd.envs(given);
        cmd.envs(self.settings.brain_env());
        cmd.env("MILO_LANG", &self.settings.lang).env("FREEFALL_SPEECH_LANGUAGE", &self.settings.lang);
        cmd.creation_flags(NO_WINDOW);
    }

    fn connect(&mut self) {
        if let Some(what) = self.settings.missing(|k| keys::get(k).is_some()) {
            self.failed = true;
            self.tell(json!({"e": "brain", "state": "missing", "what": what}));
            return;
        }
        self.tell(json!({"e": "brain", "state": "starting"}));
        match self.start() {
            Ok(s) => {
                self.s = Some(s);
                self.tell(json!({"e": "brain", "state": "ready"}));
            }
            Err(e) => self.lost(e),
        }
    }

    fn start(&self) -> Result<Session, String> {
        let py = python(&self.install);
        if !py.is_file() {
            return Err("no brain: install Milo again".into());
        }
        let addr: SocketAddr = TcpListener::bind("127.0.0.1:0").and_then(|l| l.local_addr()).map_err(|e| e.to_string())?;
        let token = owner::random_hex()?;
        let mut cmd = brain::command(&py, addr, &token);
        cmd.args(self.settings.brain_args());
        self.surround(&mut cmd);
        let started = StartedBrain::start(cmd, addr, brain::START_WAIT)?;

        let mut cfg = ClientConfig::new("milo-windows/1.0");
        cfg.platform = Some("windows".into());
        cfg.owner_token = Some(token);
        cfg.drive_consent = self.settings.consent;
        cfg.mode = if self.settings.consent && self.settings.act { Mode::Drive } else { Mode::Guide };
        cfg.confirm = ConfirmPolicy::Ask;
        cfg.capabilities = vec!["live".into(), "voice.out".into()];
        cfg.reads_front = true;
        let mut b = freefall_windows::win::backends(None, false)?;
        let opened = Rc::new(RefCell::new(None));
        b.ax = Box::new(Named { inner: b.ax, opened: opened.clone() });
        let aside = Rc::new(Cell::new(false));
        b.input = Box::new(Polite { inner: b.input, aside: aside.clone(), ui: self.ui.clone() });
        let (gone, ui) = (aside.clone(), self.ui.clone());
        b.open = Some(Box::new(move |name| {
            if !gone.replace(true) {
                (ui.step_aside)();
            }
            open::open(name)?;
            if crate::names::link(name).is_none() {
                *opened.borrow_mut() = Some((name.trim().to_string(), open::front_pid()));
            }
            Ok(())
        }));
        let t = WsTransport::connect(&owner::url(addr), Duration::from_secs(10))?;
        let mut c = Client::new(cfg, t, b);
        c.start(Duration::from_secs(20))?;
        let now = Instant::now();
        let mut s = Session {
            c,
            brain: started,
            aside,
            open: Vec::new(),
            label: String::new(),
            asked: now.checked_sub(REST_AFTER).unwrap_or(now),
            last_frame: None,
            frame_cost: Duration::ZERO,
            last_state: None,
            resting: false,
            live: false,
            next: None,
            log: Vec::new(),
        };
        // The brain wants one picture to know the screen's size; then it is told that none come for now.
        s.c.capture_once()?;
        s.c.rest();
        s.state(Some(RESTING))?;
        s.resting = true;
        Ok(s)
    }

    fn obey(&mut self, cmd: Cmd) -> Result<(), String> {
        match cmd {
            Cmd::Settings(new) => {
                let old = std::mem::replace(&mut self.settings, *new);
                let (a, b) = (&old, &self.settings);
                let same = a.brain_args() == b.brain_args()
                    && a.brain_env() == b.brain_env()
                    && (a.consent, a.act, &a.lang, &a.stt) == (b.consent, b.act, &b.lang, &b.stt);
                if !same || self.failed {
                    self.s = None;
                    (self.ui.watching)(false);
                    self.failed = false;
                }
                return Ok(());
            }
            Cmd::Check => {
                self.check();
                return Ok(());
            }
            Cmd::SpeechStatus => {
                self.speech_status();
                return Ok(());
            }
            Cmd::Speech { install, model } => {
                self.speech(install, &model);
                return Ok(());
            }
            Cmd::Quit => return Ok(()),
            _ => {}
        }
        // Connecting takes a second or two: Esc twice pressed meanwhile counts too.
        let watch = if self.s.is_none() && matches!(cmd, Cmd::Send(_)) { Monitor::start().ok() } else { None };
        if self.s.is_none() {
            match cmd {
                // A new request tries again.
                Cmd::Send(_) | Cmd::Live(true) => self.connect(),
                _ => return Ok(()),
            }
        }
        let ui = self.ui.clone();
        let Some(s) = &mut self.s else { return Ok(()) };
        match cmd {
            Cmd::Send(text) => {
                s.wake_with(&ui, watch)?;
                s.c.poll_user()?;
                if s.c.stopped() {
                    s.c.carry_on();
                    (ui.tell)(json!({"e": "stopped"}));
                    return Ok(());
                }
                if s.busy() && !s.live {
                    s.c.stop_task()?;
                    s.c.carry_on();
                    s.next = Some(text);
                    return Ok(());
                }
                s.c.send_text(&text)
            }
            Cmd::Stop => {
                s.next = None;
                s.c.stop_task()?;
                s.c.carry_on();
                Ok(())
            }
            Cmd::Confirm { id, ok } => s.c.reply_confirm(&id, ok),
            Cmd::Audio(pcm) => {
                if !s.live && s.resting {
                    s.wake(&ui)?; // the user is speaking: have a fresh picture ready
                }
                s.c.send_audio(&pcm)
            }
            Cmd::AudioEnd => {
                s.wake(&ui)?;
                s.c.end_audio()
            }
            Cmd::Live(on) => {
                s.live = on;
                if on { s.c.start_live(Some("local:voice"), false) } else { s.c.stop_live() }
            }
            _ => Ok(()),
        }
    }

    /// One step: a message of the brain, a picture when it is time, and rest when nothing is asked.
    fn turn(&mut self) -> Result<(), String> {
        let ui = self.ui.clone();
        let Some(s) = &mut self.s else { return Ok(()) };
        // Also while the brain thinks and nothing is queued: Esc twice works then too, and a mouse moved then
        // is over by the next command, not a takeover of it.
        s.c.poll_user()?;
        let event = s.c.pump(Duration::from_millis(20))?;
        s.log.extend(s.c.log.drain(..));
        if s.log.len() > 200 {
            s.log.drain(..100);
        }
        for pcm in s.c.voice.drain(..) {
            (ui.tell)(json!({"e": "voice", "pcm": base64(&pcm)}));
        }
        s.c.said.clear();
        s.c.labels.clear();
        s.c.results.clear();
        if s.c.stopped() {
            s.c.carry_on(); // Esc twice stopped this request, not Milo
            (ui.tell)(json!({"e": "stopped"}));
        } else if s.c.took_over() && s.next.is_none() {
            (ui.tell)(json!({"e": "taken"}));
        }
        if let Some(event) = event {
            s.heard(&event, &ui)?;
        }
        if s.busy() {
            s.wake(&ui)?; // asked hands-free, nothing here saw it begin
        } else if let Some(text) = s.next.take() {
            s.wake(&ui)?;
            s.c.send_text(&text)?;
        }
        if s.resting {
            return Ok(());
        }
        if s.asked.elapsed() > REST_AFTER {
            s.resting = true;
            s.aside.set(false);
            s.c.set_user_monitor(Box::new(Vec::new));
            s.c.rest();
            (ui.watching)(false);
            return s.state(Some(RESTING));
        }
        if s.last_state.is_none_or(|t| t.elapsed() >= STATE_EVERY) {
            s.state(None)?;
            s.last_state = Some(Instant::now());
        }
        // A big window takes long to read: then fewer pictures, so commands are not kept waiting.
        if s.last_frame.is_none_or(|t| t.elapsed() >= FRAME_EVERY.max(2 * s.frame_cost)) {
            let start = Instant::now();
            s.c.capture_once()?;
            s.frame_cost = start.elapsed();
            s.last_frame = Some(Instant::now());
        }
        Ok(())
    }

    /// `freefall doctor --ping`: does the chosen model answer?
    fn check(&self) {
        if let Some(what) = self.settings.missing(|k| keys::get(k).is_some()) {
            return self.tell(json!({"e": "check", "ok": false, "what": what}));
        }
        let Some(p) = self.settings.provider() else { return };
        let spec = format!("{}:{}", p.vendor, self.settings.model());
        let mut cmd = self.command(&["doctor".into(), "--ping".into(), "--ping-spec".into(), spec]);
        let ui = self.ui.clone();
        std::thread::spawn(move || {
            let out = cmd.stdin(Stdio::null()).output();
            let (ok, why) = match out {
                Ok(o) => {
                    let text = String::from_utf8_lossy(&o.stdout) + String::from_utf8_lossy(&o.stderr);
                    // One line of the report is about the model: "… ok  first token 300 ms, …" or "… FAIL why".
                    let line = |mark: &str| text.lines().find_map(|l| l.find(mark).map(|i| l[i..].to_string()));
                    match line("ok  first token") {
                        Some(l) => (true, l),
                        None => (false, line("FAIL ").map(|l| l[5..].to_string()).unwrap_or_else(|| last_line(&text))),
                    }
                }
                Err(e) => (false, e.to_string()),
            };
            (ui.tell)(json!({"e": "check", "ok": ok, "why": why}));
        });
    }

    fn speech_status(&self) {
        let mut cmd = self.command(&["speech-model".into(), "status".into()]);
        let ui = self.ui.clone();
        std::thread::spawn(move || {
            let Ok(o) = cmd.stdin(Stdio::null()).output() else { return };
            let text = String::from_utf8_lossy(&o.stdout).to_string();
            let ready: Vec<&str> = text.lines().filter_map(|l| l.strip_suffix(" ready")).collect();
            (ui.tell)(json!({"e": "speech", "ready": ready}));
        });
    }

    /// Downloads or removes a speech model; the page shows how far it is.
    fn speech(&self, install: bool, model: &str) {
        if !SPEECH_MODELS.contains(&model) {
            return;
        }
        let model = model.to_string();
        let mut cmd = self.command(&["speech-model".into(), if install { "install" } else { "remove" }.into(), model.clone()]);
        let ui = self.ui.clone();
        std::thread::spawn(move || {
            use std::io::{BufRead, BufReader};
            let tell = |v: Value| (ui.tell)(v);
            let child = cmd.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn();
            let Ok(mut child) = child else { return tell(json!({"e": "speech", "model": model, "error": "cannot start"})) };
            let mut last = String::new();
            if let Some(out) = child.stdout.take() {
                for line in BufReader::new(out).lines().map_while(Result::ok) {
                    if let Some(p) = line.strip_prefix("progress ") {
                        tell(json!({"e": "speech", "model": model, "progress": p.trim().parse::<f64>().unwrap_or(0.0)}));
                    }
                    last = line;
                }
            }
            let _ = child.wait();
            let error = last.strip_prefix("error ").map(str::to_string);
            tell(json!({"e": "speech", "model": model, "done": last, "error": error}));
        });
    }
}

impl Session {
    /// Work is under way: the brain has a request open or says it is busy.
    fn busy(&self) -> bool {
        !self.open.is_empty() || !self.c.asks.is_empty() || matches!(self.label.as_str(), "Thinking" | "Working" | "Waiting for you")
    }

    /// Pictures again, starting now.
    fn wake(&mut self, ui: &Ui) -> Result<(), String> {
        self.wake_with(ui, None)
    }

    fn wake_with(&mut self, ui: &Ui, watch: Option<Monitor>) -> Result<(), String> {
        self.asked = Instant::now();
        if !self.resting {
            return Ok(());
        }
        self.resting = false;
        (ui.watching)(true);
        match watch.map_or_else(Monitor::start, Ok) {
            Ok(m) => self.c.set_user_monitor(Box::new(move || m.drain())),
            Err(e) => self.log.push(e),
        }
        self.state(None)?;
        self.last_frame = Some(Instant::now());
        self.c.capture_once().map(|_| ())
    }

    fn state(&mut self, frames_held: Option<&str>) -> Result<(), String> {
        let mut p = POINT::default();
        // SAFETY: writes the point only.
        let _ = unsafe { GetCursorPos(&mut p) };
        self.c.send_state(Vec::new(), Point { x: p.x as f64, y: p.y as f64 }, None, frames_held)
    }

    fn heard(&mut self, event: &BrainEvent, ui: &Ui) -> Result<(), String> {
        let v = match event {
            BrainEvent::Label(l) => {
                self.label = l.label.clone();
                json!({"e": "label", "label": l.label})
            }
            BrainEvent::Say(s) => json!({"e": "say", "text": s.text}),
            BrainEvent::Error(e) => json!({"e": "error", "code": e.code, "text": e.message}),
            BrainEvent::ConfirmRequest(r) => json!({"e": "ask", "id": r.confirm_id, "text": r.summary, "seconds": r.countdown_s}),
            BrainEvent::TaskUpdated(t) => {
                let id = t.task_id.to_string();
                self.open.retain(|x| *x != id);
                if matches!(t.state.as_str(), "active" | "queued") {
                    self.open.push(id.clone());
                }
                json!({"e": "task", "id": id, "state": t.state, "title": t.title})
            }
            BrainEvent::Other(kind, data) => {
                match kind.as_str() {
                    "screen.wanted" => return self.wake(ui),
                    "live.state" => self.live = data["on"] == json!(true),
                    "live.transcript" | "live.activity" | "learn.state" => {}
                    _ => return Ok(()),
                }
                json!({"e": kind, "data": data})
            }
            _ => return Ok(()),
        };
        (ui.tell)(v);
        Ok(())
    }
}

/// The last line that says something, short enough for a bubble.
fn last_line(text: &str) -> String {
    let line = text.lines().map(str::trim).rfind(|l| !l.is_empty()).unwrap_or_default();
    line.trim_start_matches("brain: ").chars().take(300).collect()
}

/// For the page, which has `atob`.
pub fn base64(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for c in data.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        for i in 0..4 {
            out.push(if i <= c.len() { T[(n >> (18 - 6 * i)) as usize & 63] as char } else { '=' });
        }
    }
    out
}

/// From the page's `btoa`.
pub fn unbase64(text: &str) -> Vec<u8> {
    let (mut out, mut n, mut bits) = (Vec::with_capacity(text.len() * 3 / 4), 0u32, 0);
    for c in text.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            _ => continue,
        };
        n = n << 6 | v as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((n >> bits) as u8);
            n &= (1 << bits) - 1;
        }
    }
    out
}
