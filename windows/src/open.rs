//! `open "Name"`: a web address, one of the user's folders, a window that is already there, or an app
//! of the Start menu. Nothing else runs: no path to a program, no arguments.

use std::time::{Duration, Instant};

use freefall_windows::win::probe;
use windows::Win32::System::Com::CoTaskMemFree;
use windows::Win32::UI::Input::KeyboardAndMouse::{INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, SendInput, VIRTUAL_KEY};
use windows::Win32::UI::Shell::{
    BHID_EnumItems, IEnumShellItems, IShellItem, SHCreateItemFromParsingName, SIGDN, SIGDN_NORMALDISPLAY, SIGDN_PARENTRELATIVEPARSING,
    ShellExecuteW,
};
use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, IsIconic, SW_RESTORE, SW_SHOWNORMAL, SetForegroundWindow, ShowWindow};
use windows::core::{HSTRING, PCWSTR, w};

use crate::names;

pub fn open(name: &str) -> Result<(), String> {
    if let Some(url) = names::link(name) {
        return run_and_wait(url, Duration::from_millis(2500));
    }
    if let Some(folder) = names::folder(name) {
        let home = std::env::var("USERPROFILE").map_err(|_| "open_failed")?;
        return run_and_wait(&format!("{home}\\{folder}"), Duration::from_millis(2500));
    }
    if let Some(w) = window(name) {
        front(w);
        return Ok(());
    }
    let apps = apps().map_err(|e| format!("open_failed: {}", e.message()))?;
    let (_, id) = names::best(name, &apps).ok_or("open_not_found")?;
    run_and_wait(&format!("shell:AppsFolder\\{id}"), Duration::from_secs(5))
}

/// Opens it as a double click would, in front.
pub fn run(what: &str) -> Result<(), String> {
    nudge();
    // SAFETY: the strings outlive the call.
    let code = unsafe { ShellExecuteW(None, w!("open"), &HSTRING::from(what), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL) };
    if code.0 as usize > 32 { Ok(()) } else { Err(format!("open_failed: {}", code.0 as usize)) }
}

/// Windows lets a program bring a window to the front only right after input of its own: a key that means nothing.
fn nudge() {
    let key = |flags| INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VIRTUAL_KEY(0xE8), dwFlags: flags, dwExtraInfo: freefall_client_core::safety::EVENT_TAG as usize, ..Default::default() } },
    };
    // SAFETY: a well-formed array.
    unsafe { SendInput(&[key(Default::default()), key(KEYEVENTF_KEYUP)], size_of::<INPUT>() as i32) };
}

fn front(raw: isize) {
    let h = probe::hwnd(raw);
    nudge();
    // SAFETY: a stale handle only makes the calls fail.
    unsafe {
        if IsIconic(h).as_bool() {
            let _ = ShowWindow(h, SW_RESTORE);
        }
        if GetForegroundWindow() != h {
            let _ = SetForegroundWindow(h);
        }
    }
}

/// An open window of that app.
fn window(name: &str) -> Option<isize> {
    let me = std::process::id();
    let mut all = probe::windows().into_iter().filter(|(_, w)| w.owner.pid as u32 != me && w.on_screen);
    all.find(|(h, w)| names::same(name, &probe::image_path(w.owner.pid as u32).unwrap_or_default(), &probe::title(*h))).map(|(h, _)| h)
}

/// The window in front and its title.
fn in_front() -> (isize, String) {
    // SAFETY: no arguments; no window gives a null handle.
    let h = unsafe { GetForegroundWindow() }.0 as isize;
    (h, probe::title(h))
}

pub fn front_pid() -> u32 {
    // SAFETY: no arguments; a null handle has no process.
    probe::owner_of(unsafe { GetForegroundWindow() }).0
}

/// A program can take seconds to show its window. Waits for it, or the model does not see it and opens it twice.
fn run_and_wait(what: &str, most: Duration) -> Result<(), String> {
    let before = in_front();
    run(what)?;
    let end = Instant::now() + most;
    while Instant::now() < end {
        std::thread::sleep(Duration::from_millis(100));
        let now = in_front();
        if now.0 != 0 && now != before {
            break;
        }
    }
    Ok(())
}

/// Every app of the Start menu: the name it is shown under and its id.
fn apps() -> windows::core::Result<Vec<(String, String)>> {
    let text = |item: &IShellItem, kind: SIGDN| -> Option<String> {
        // SAFETY: the returned string is copied, then freed as the call asks.
        unsafe {
            let p = item.GetDisplayName(kind).ok()?;
            let s = p.to_string().ok();
            CoTaskMemFree(Some(p.0 as *const _));
            s
        }
    };
    let mut out = Vec::new();
    // SAFETY: plain COM calls on the session thread, where COM is started.
    unsafe {
        let folder: IShellItem = SHCreateItemFromParsingName(w!("shell:AppsFolder"), None)?;
        let all: IEnumShellItems = folder.BindToHandler(None, &BHID_EnumItems)?;
        loop {
            let mut one = [None];
            let mut n = 0;
            if all.Next(&mut one, Some(&mut n)).is_err() || n == 0 {
                break;
            }
            if let Some(item) = &one[0]
                && let (Some(name), Some(id)) = (text(item, SIGDN_NORMALDISPLAY), text(item, SIGDN_PARENTRELATIVEPARSING))
            {
                out.push((name, id));
            }
        }
    }
    Ok(out)
}
