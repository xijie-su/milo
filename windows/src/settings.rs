//! What the user chose, in `%APPDATA%\Milo\settings.json`. Keys are never in this file: they are in
//! the Windows Credential Manager (`keys.rs`).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

/// An AI company or server the brain can use.
pub struct Provider {
    pub id: &'static str,
    /// The brain's name for it.
    pub vendor: &'static str,
    /// The environment name of its key, "" when it needs none.
    pub key: &'static str,
    pub model: &'static str,
}

const fn p(id: &'static str, vendor: &'static str, key: &'static str, model: &'static str) -> Provider {
    Provider { id, vendor, key, model }
}

/// The same companies and first models as on the Mac (BrainLaunch.swift), and `own`: any server that
/// speaks the OpenAI protocol.
pub const PROVIDERS: [Provider; 7] = [
    p("openrouter", "openrouter", "OPENROUTER_API_KEY", "anthropic/claude-haiku-5.5"),
    p("openai", "openai", "OPENAI_API_KEY", "gpt-6-luna"),
    p("anthropic", "anthropic", "ANTHROPIC_API_KEY", "claude-haiku-5-5"),
    p("gemini", "gemini", "GEMINI_API_KEY", "gemini-3.1-flash-lite"),
    p("deepseek", "deepseek", "DEEPSEEK_API_KEY", "deepseek-flash"),
    p("ollama", "ollama", "", "qwen3-vl:4b-instruct"),
    p("own", "openai-compatible", "OPENAI_COMPATIBLE_API_KEY", ""),
];

/// Speech models the brain runs on this computer (`freefall speech-model`).
pub const SPEECH_MODELS: [&str; 2] = ["whisper:small", "whisper:turbo"];
pub const LANGUAGES: [&str; 8] = ["en", "zh", "ja", "ko", "es", "fr", "de", "ru"];

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Settings {
    /// "" follows Windows.
    pub lang: String,
    pub who: String,
    pub provider: String,
    /// The model chosen for each provider; missing: its first model.
    pub models: BTreeMap<String, String>,
    /// The address of `own`.
    pub url: String,
    /// The user allowed Milo to use the mouse and keyboard.
    pub consent: bool,
    /// false: only look, explain and point out.
    pub act: bool,
    pub speak: bool,
    /// The system voice for the answers, "" = the first of the language.
    pub voice: String,
    /// "" = not set up, a SPEECH_MODELS name, or "openai".
    pub stt: String,
    pub count_off: bool,
    pub count_day: String,
    pub note_day: String,
    /// The lower right corner of the floating secretary where it was left (physical pixels).
    pub float: Option<[i32; 2]>,
    pub setup_done: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            lang: String::new(),
            who: "yaoguang".into(),
            provider: String::new(),
            models: BTreeMap::new(),
            url: String::new(),
            consent: false,
            act: true,
            speak: true,
            voice: String::new(),
            stt: String::new(),
            count_off: false,
            count_day: String::new(),
            note_day: String::new(),
            float: None,
            setup_done: false,
        }
    }
}

impl Settings {
    pub fn read(file: &Path) -> Settings {
        std::fs::read(file).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
    }

    /// Written next to the file first, so a crash half way never loses the old one.
    pub fn write(&self, file: &Path) -> std::io::Result<()> {
        if let Some(dir) = file.parent() {
            std::fs::create_dir_all(dir)?;
        }
        let new = file.with_extension("new");
        std::fs::write(&new, serde_json::to_vec_pretty(self)?)?;
        std::fs::rename(new, file)
    }

    /// The fields the page sent, over the ones we have. A field of the wrong kind changes nothing.
    pub fn patched(&self, patch: &serde_json::Value) -> Option<Settings> {
        let mut all = serde_json::to_value(self).ok()?;
        for (k, v) in patch.as_object()? {
            *all.get_mut(k)? = v.clone();
        }
        serde_json::from_value(all).ok()
    }

    pub fn provider(&self) -> Option<&'static Provider> {
        PROVIDERS.iter().find(|p| p.id == self.provider)
    }

    pub fn model(&self) -> String {
        let chosen = self.models.get(&self.provider).map(|m| m.trim()).unwrap_or_default();
        if chosen.is_empty() { self.provider().map(|p| p.model).unwrap_or_default().into() } else { chosen.into() }
    }

    /// `serve` arguments for the brain.
    pub fn brain_args(&self) -> Vec<String> {
        let mut out = Vec::new();
        if let Some(p) = self.provider() {
            out.extend(["--app-provider".into(), format!("{}:{}", p.vendor, self.model())]);
        }
        if SPEECH_MODELS.contains(&self.stt.as_str()) {
            out.extend(["--stt".into(), self.stt.clone()]);
        }
        if !self.stt.is_empty() && LANGUAGES.contains(&self.lang.as_str()) {
            out.extend(["--stt-language".into(), self.lang.clone()]);
        }
        out
    }

    /// Addresses the brain needs in its environment. Plain http is allowed only inside the home network.
    pub fn brain_env(&self) -> Vec<(&'static str, String)> {
        if self.provider != "own" {
            return Vec::new();
        }
        let url = self.url.trim().trim_end_matches('/').to_string();
        let mut out = vec![("FREEFALL_OPENAI_COMPATIBLE_BASE_URL", url.clone())];
        if at_home(&url) {
            out.push(("FREEFALL_ALLOW_CLEARTEXT_BASE_URL", "1".into()));
        }
        out
    }

    /// What is still missing before the brain can start: "provider", "key", "url", "model" or None.
    pub fn missing(&self, has_key: impl Fn(&str) -> bool) -> Option<&'static str> {
        let Some(p) = self.provider() else { return Some("provider") };
        if p.id == "own" {
            let url = self.url.trim();
            if !(url.starts_with("http://") || url.starts_with("https://")) {
                return Some("url");
            }
            return self.model().is_empty().then_some("model");
        }
        (!p.key.is_empty() && !has_key(p.key)).then_some("key")
    }
}

/// An http address in the user's own network.
fn at_home(url: &str) -> bool {
    let Some(rest) = url.strip_prefix("http://") else { return false };
    let host = rest.split(['/', ':']).next().unwrap_or_default();
    host.parse::<std::net::Ipv4Addr>().is_ok_and(|ip| ip.is_private())
}

/// `%APPDATA%\Milo` and `%LOCALAPPDATA%\Milo`.
pub fn folder(variable: &str) -> PathBuf {
    std::env::var_os(variable).map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("Milo")
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_patch_changes_known_fields_only() {
        let s = Settings::default();
        let t = s.patched(&json!({"lang": "ja", "consent": true})).unwrap();
        assert_eq!((t.lang.as_str(), t.consent, t.speak), ("ja", true, true));
        assert_eq!(s.patched(&json!({"nope": 1})), None);
        assert_eq!(s.patched(&json!({"consent": "yes"})), None);
    }

    #[test]
    fn it_says_what_is_missing() {
        let mut s = Settings::default();
        assert_eq!(s.missing(|_| true), Some("provider"));
        s.provider = "openai".into();
        assert_eq!(s.missing(|_| false), Some("key"));
        assert_eq!(s.missing(|k| k == "OPENAI_API_KEY"), None);
        s.provider = "ollama".into();
        assert_eq!(s.missing(|_| false), None);
        s.provider = "own".into();
        assert_eq!(s.missing(|_| false), Some("url"));
        s.url = "http://192.168.1.9:8000/v1/".into();
        assert_eq!(s.missing(|_| false), Some("model"));
        s.models.insert("own".into(), " qwen ".into());
        assert_eq!(s.missing(|_| false), None);
        assert_eq!(s.brain_args()[..2], ["--app-provider", "openai-compatible:qwen"]);
        assert_eq!(s.brain_env()[0].1, "http://192.168.1.9:8000/v1");
    }

    #[test]
    fn plain_http_leaves_the_home_only_never() {
        assert!(at_home("http://192.168.1.9:8000/v1") && at_home("http://10.0.0.2"));
        assert!(!at_home("http://example.com/v1") && !at_home("http://8.8.8.8") && !at_home("https://10.0.0.2"));
    }

    #[test]
    fn the_file_round_trips_and_a_broken_one_is_the_default() {
        let f = std::env::temp_dir().join(format!("milo-settings-{}.json", std::process::id()));
        let s = Settings { who: "clara".into(), float: Some([5, -6]), ..Settings::default() };
        s.write(&f).unwrap();
        assert_eq!(Settings::read(&f), s);
        std::fs::write(&f, "{").unwrap();
        assert_eq!(Settings::read(&f), Settings::default());
        std::fs::remove_file(f).unwrap();
    }
}
