# Connect Milo to other things

[简体中文](integrate.zh-CN.md)

There are five ways in.

| You want | Use | Works on |
|---|---|---|
| Milo to use your service instead of tapping through its screens | [Your tools (MCP)](#1-give-milo-your-tools-mcp) | Android, Mac |
| Claude Code, Codex or a script of yours to give Milo jobs | [Milo as an MCP server](#2-let-another-ai-give-milo-jobs) | Mac |
| Phones and computers to pass each other jobs | [The relay](#3-pass-jobs-between-devices) | Android, Mac, iPhone |
| A stronger model for the hard parts | [Who to ask when it's hard](#4-who-to-ask-when-its-hard) | Android, Mac |
| Milo to know one app better | [Notes for an app](#5-write-notes-for-an-app) | Android, Mac |

Only want another AI? See [Connect an AI](connect-ai.md).

## 1. Give Milo your tools (MCP)

[MCP](https://modelcontextprotocol.io) is the common way to hand tools to an AI. Once a tool is connected Milo uses it when it fits,
and asks before it runs one that changes something.

- **Mac:** Settings › Models › Connected tools (MCP) › Add. Enter a command or an `https` address.
- **Android:** Settings › Connectors › MCP server address. `https` only; a browser opens if the server wants you to sign in.

The smallest tool there is, saved as `clinic.py`:

```python
from mcp.server.fastmcp import FastMCP

m = FastMCP("clinic")

@m.tool()
def opening_hours(day: str) -> str:
    """When the clinic is open on a given day."""
    return "Closed" if day == "Sunday" else "9:00-18:00"

m.run()
```

On a Mac, add it as `/usr/bin/env uv run --with mcp /path/to/clinic.py`, then ask Milo when the clinic is open on Saturday.

The command runs on your computer. Add only what you trust.

## 2. Let another AI give Milo jobs

The brain of the Mac app is an MCP server too. While Milo is open, another AI can see the screen, start a job, follow it and stop it.

Claude Code:

```sh
claude mcp add milo -- /Applications/Milo.app/Contents/Resources/brain/python/bin/python3 -m freefall mcp
```

Codex, in `~/.codex/config.toml`:

```toml
[mcp_servers.milo]
command = "/Applications/Milo.app/Contents/Resources/brain/python/bin/python3"
args = ["-m", "freefall", "mcp"]
```

| Tool | What it does |
|---|---|
| `freefall_run_task` | Starts a job. `text` is the job, `mode` one of `background`, `drive`, `guide`, `dry-run` |
| `freefall_task_status`, `freefall_tasks` | How one job, or all of them, are doing |
| `freefall_observe` | The latest picture of the screen |
| `freefall_act` | Runs a few action lines directly |
| `freefall_point` | Clicks one button described in words |
| `freefall_decide` | Answers questions about the screen without touching anything |
| `freefall_stop` | Stops |
| `freefall_set_mode` | Changes the mode. `drive` has to be allowed in Milo first |

Over HTTP: set `FREEFALL_MCP_TOKEN` (32 characters or more), run `… -m freefall mcp --http 127.0.0.1:8766` and send
`Authorization: Bearer <token>`.

Paying, sending and deleting still ask you inside Milo. Another AI cannot say yes for you.

## 3. Pass jobs between devices

[`mac/scripts/relay_service.py`](../mac/scripts/relay_service.py) is a small program that needs nothing but the Python that comes with
Apple's developer tools. Run one on each Mac. Its messages are in Chinese for now.

**One Mac** only needs `~/.freefall/relay.json`:

```json
{"name": "laptop"}
```

```sh
python3 mac/scripts/relay_service.py
```

Give it a job from another terminal:

```sh
echo '{"op":"run","task":"Open the calculator and work out 36 times 25","wait":40}' | nc -U -w 45 ~/.freefall/relay.sock
```

One line of JSON comes back:

```json
{"device": "laptop", "id": 1526972673900001, "state": "running", "result": "…"}
```

| Request | Meaning |
|---|---|
| `{"op":"devices"}` | Which devices there are, and which are on |
| `{"op":"run","task":"…","device":"desktop","wait":40}` | Start a job; it answers after 45 seconds at most |
| `{"op":"wait","id":…,"wait":40}` | Keep waiting |
| `{"op":"answer","confirm_id":"…","approved":true}` | Answer its question |
| `{"op":"stop"}` | Stop |

`state` is `running`, `confirm` (it needs a yes; the question is in `confirm.summary`), `done`, `stopped` and a few more.

**A second Mac:** bring its `relay.sock` over SSH and name it in `next`:

```sh
ssh -N -L ~/.freefall/desktop.sock:/Users/you/.freefall/relay.sock you@second-mac
```

```json
{"name": "laptop", "next": {"desktop": "/Users/you/.freefall/desktop.sock"}}
```

**A phone** comes in over HTTPS:

1. Add `"phone": "phone"` and `"key_sha256"` to `relay.json`: the SHA-256 of a key you made up, not the key.
2. On a web server with a certificate, forward `<your AI address>/computers` to `~/.freefall/relay-net.sock`.
3. On the phone, enter that address and the key as your own server.

Requests look the same, sent with `POST` and `Authorization: Bearer <key>`.

Whoever has the key can operate your computer. Make it long and random, and never open this to the internet without TLS.

## 4. Who to ask when it's hard

Reading a screen should be quick; thinking something through is slow. Milo can use two models: a fast one that does the work, and a
stronger one it asks when it is stuck.

- **Mac:** Settings › Models › Who to ask when it's hard.
- **Android:** Settings › AI models › Ask a smarter AI.

Pick another AI you have connected, or your own server (an OpenAI-compatible `https` address and a model name). It gets the question and
sometimes text from the screen, never the picture.

## 5. Write notes for an app

Some apps have buttons with nothing but an icon, and an AI guesses wrong. A few lines fix that.

- **Android:** add `android/app/src/main/assets/guides/<package name>.txt`.
- **Mac:** `… -m freefall notes add Mail "Sign emails with Best, Sam"`.

Say what a button is called, what it looks like and what it does. **Never where it is in pixels**: that breaks on the next screen size.

```
There are five icons at the bottom. The plus, third from the left, is "Post".
The magnifying glass at the top right is search. Press Search on the keyboard; results don't appear by themselves.
```

## 6. Build a client of your own

What the app and the brain say to each other is written down in [`mac/protocol`](../mac/protocol) and travels over a local WebSocket. Milo
for Windows is a second client written from it in Rust: [`windows/`](../windows). Start with [How it works](how-it-works.md).
