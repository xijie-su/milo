//! 米洛 for Windows. Two small windows (the chat and the floating secretary) drawn with the
//! system's WebView2 from `ui/`, and one thread that runs the brain and the session.
#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod names;
mod settings;

#[cfg(windows)]
mod app;
#[cfg(windows)]
mod daily;
#[cfg(windows)]
mod engine;
#[cfg(windows)]
mod keys;
#[cfg(windows)]
mod open;

fn main() {
    #[cfg(windows)]
    app::run();
    #[cfg(not(windows))]
    println!("Milo for Windows runs on Windows only. The pages in ui/ open in any browser.");
}
