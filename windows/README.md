# Milo for Windows

A preview: a chat window, a floating secretary and voice, on the same brain as the Mac app.

| | What it is |
|---|---|
| `src/app.rs` | The two windows and the messages between them and the rest |
| `src/engine.rs` | The session: starts the brain, sends the screen while a request runs, does what the brain says |
| `src/open.rs`, `names.rs` | Opens apps, folders and links by name |
| `src/setup.rs`, `unpack.rs` | `Milo-Setup.exe` and the uninstaller |
| `ui/` | The pages, plain HTML and JavaScript. `head.js` draws the 3D secretaries |
| `pack.py` | Builds `Milo-Setup.exe` on a Mac or Linux |
| [`../mac/clients`](../mac/clients) | Freefall's Rust client: the protocol, screenshots, mouse and keyboard, and the checks before each step |

```sh
rustup target add x86_64-pc-windows-gnu
brew install mingw-w64 uv        # Linux: apt install mingw-w64, and uv from astral.sh
python3.13 windows/pack.py out   # out/Milo-Setup.exe
cd windows && cargo test
```

How it behaves:

- It looks at the screen only while a request runs, and for six seconds after.
- It uses the mouse and keyboard only after you allow it once in the app. Before it sends, deletes or pays, it asks each time.
- Press Esc twice to stop it. Using the mouse or keyboard yourself also makes it wait.
- Its own windows step aside while it works and are left out of the pictures the AI gets.
- Settings are in `%APPDATA%\Milo`, keys in the Windows Credential Manager, the brain's files in `%USERPROFILE%\.freefall`.

Not there yet: learning mode, passing jobs between devices, signing in with a ChatGPT or Google subscription (use an API key),
and a Microsoft signature.

Text in the pages is Chinese and is looked up in `ui/words.js`; a word that is missing there shows in Chinese.
