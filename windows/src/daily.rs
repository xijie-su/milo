//! Milo's own server: how many people use Milo each day (one request a day with the platform, the version and the
//! language, and nothing else), and notes to the developer. Same as `DailyCount.swift` and `DeveloperNote.swift`;
//! the server is in `../server`.

use std::io::Write;
use std::os::windows::process::CommandExt;
use std::process::{Command, Stdio};

use serde_json::json;
use windows::Win32::System::SystemInformation::{GetLocalTime, GetSystemTime};
use windows::Win32::System::Time::{GetDynamicTimeZoneInformation, DYNAMIC_TIME_ZONE_INFORMATION};

pub const NO_WINDOW: u32 = 0x0800_0000;
const LONGEST: usize = 500;
const LONGEST_CONTACT: usize = 100;

/// Today in UTC.
pub fn today() -> String {
    // SAFETY: only reads the clock.
    let t = unsafe { GetSystemTime() };
    format!("{}-{}-{}", t.wYear, t.wMonth, t.wDay)
}

/// Today where the user is.
pub fn local_day() -> String {
    // SAFETY: only reads the clock.
    let t = unsafe { GetLocalTime() };
    format!("{}-{}-{}", t.wYear, t.wMonth, t.wDay)
}

/// People in mainland China reach the server in Beijing, everybody else the one in Tokyo.
fn in_china() -> bool {
    let mut zone = DYNAMIC_TIME_ZONE_INFORMATION::default();
    // SAFETY: writes to a local only.
    unsafe { GetDynamicTimeZoneInformation(&mut zone) };
    let end = zone.TimeZoneKeyName.iter().position(|c| *c == 0).unwrap_or(0);
    String::from_utf16_lossy(&zone.TimeZoneKeyName[..end]) == "China Standard Time"
}

/// Sends with the curl of Windows, on a thread of its own; the answer's status, 0 when there was none. The text goes
/// through a pipe, so it is not in the list of processes.
fn post(url: &'static str, body: String, done: impl FnOnce(u16) + Send + 'static) {
    std::thread::spawn(move || {
        let root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        let status = Command::new(format!(r"{root}\System32\curl.exe"))
            .args(["-s", "-m", "15", "-A", "Milo", "-H", "Content-Type: application/json", "--data-binary", "@-", "-o", "NUL", "-w", "%{http_code}", url])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .creation_flags(NO_WINDOW)
            .spawn()
            .and_then(|mut c| {
                if let Some(mut to) = c.stdin.take() {
                    to.write_all(body.as_bytes())?;
                }
                c.wait_with_output()
            })
            .ok()
            .and_then(|o| String::from_utf8_lossy(&o.stdout).trim().parse().ok())
            .unwrap_or(0);
        done(status);
    });
}

/// Says "one more today"; `done` when it was heard.
pub fn used(lang: &str, done: impl FnOnce() + Send + 'static) {
    if cfg!(debug_assertions) {
        return;
    }
    let url = if in_china() { "https://81.70.243.47/milo/v1/used" } else { "https://milo.43-165-166-145.sslip.io/v1/used" };
    let body = json!({"p": "windows", "v": env!("CARGO_PKG_VERSION"), "l": lang}).to_string();
    post(url, body, |status| {
        if (200..300).contains(&status) {
            done();
        }
    });
}

/// A note to the developer, straight to the project's server.
pub fn note(lang: &str, text: &str, contact: &str, done: impl FnOnce(u16) + Send + 'static) {
    let url = if in_china() { "https://81.70.243.47/milo/v1/note" } else { "https://milo-note.43-165-166-145.sslip.io/v1/note" };
    let cut = |s: &str, most: usize| s.trim().chars().take(most).collect::<String>();
    let body = json!({"p": "windows", "v": env!("CARGO_PKG_VERSION"), "l": lang, "t": cut(text, LONGEST), "c": cut(contact, LONGEST_CONTACT)}).to_string();
    post(url, body, done);
}
