"""A whole task done by Google's Antigravity CLI (`agy`), on the user's own Google AI plan.

Google does not let other programs call its models with a plan's sign-in, one request at a time. It does let them start
its agent through the Agent Client Protocol (`agy acp`) and give that agent tools. So this is not a provider like the
others: `agy` plans the task itself, start to finish, and Milo is its eyes and hands (mcp/hands.py).

- `agy` is found and trusted as in accounts.py, runs with a trimmed environment in an empty folder, and signs in by
  itself. Milo never reads its credentials.
- Its own tools (terminal, files, browser) are refused. If the user's settings let one through without asking, the task stops.
- Every command line goes through Milo's safety gate, mode and confirmations, as with any other model.
- `agy` writes down its conversations, pictures of the screen included. What this task left there is deleted at the end.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import secrets
import shutil
import sys
import tempfile
from contextlib import suppress
from pathlib import Path
from typing import Any

from . import __version__, accounts, usage
from .brain.loop import RunResult
from .commands import Command, parse_line
from .providers.chatgpt import child_env

VENDOR = "antigravity"
MAX_LINES = 24
AFTER_ACT_S = 0.4  # how long the screen gets to change before the next picture
MIN_SECONDS = 900.0  # a step takes this agent about ten seconds
_ID = re.compile(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")
_OWN_WORK = {"execute", "edit", "delete", "move", "read"}

MISSING = "Milo could not find Google's Antigravity CLI (agy). Install it from antigravity.google and sign in, or pick another model."
SIGNED_OUT = "The Antigravity CLI is not signed in. Run `agy login` in Terminal, then try again."

HOW = """You are now Milo, not a coding assistant. You do one task on the user's computer with two tools of the MCP server "milo": `look` and `act`.
- The text below describes Milo's command lines. Where it says to reply with command lines, call `act` with them instead: one command per string, several sure steps in one call. Never write command lines in your reply.
- `act` returns the screen after the lines ran. Look at that picture; call `look` only when you need a newer one.
- Use nothing else: no terminal, no files, no browser or search tool, no sub-agents, no plan or notes. They are refused. Reading the pictures the two tools return is fine.
- Lines that send, delete or pay may wait for the user's yes. If one is refused, do not try another way round.
- When the task is done, stop and tell the user what came out of it in one or two short sentences in their language, as if spoken. If you need something from them, ask it as your last sentence.

"""


class Hands:
    """What the agent's tools reach, for one task: the session's screen and its brain."""

    def __init__(self, session, brain):
        self.s, self.brain = session, brain
        self.key = secrets.token_hex(24)
        self.turn = 0
        self.acting: asyncio.Task | None = None

    async def see(self) -> dict[str, str]:
        await self.s.fresh()
        frame = self.s.ring.newest()
        table = await self.brain.elements.wait_for(frame.seq, frame.width, frame.height) if self.brain.elements else None
        self.turn += 1
        self.prompt, text, _ = await self.brain.words_for(frame, table, self.turn)
        return {"text": text.rsplit("\n", 1)[0], "jpeg": frame.b64()}

    async def act(self, lines: Any) -> dict[str, str]:
        if not isinstance(lines, list) or not 0 < len(lines) <= MAX_LINES or not all(isinstance(x, str) for x in lines):
            raise ValueError(f"act takes 1 to {MAX_LINES} command lines")
        frame = self.s.ring.newest()
        table = await self.brain.elements.wait_for(frame.seq, frame.width, frame.height) if self.brain.elements else None
        for line in lines:
            parsed = parse_line(line, width=frame.width, height=frame.height, elements=table)
            if not isinstance(parsed, Command) or "\n" in line or "\r" in line:
                raise ValueError(f"not a command line: {line[:200]!r}. Nothing ran.")
        self.acting = asyncio.current_task()
        try:
            await self.brain.raw(lines)
        finally:
            self.acting = None
        done = self.s.clock.now()
        await self.s.ring.wait_for(lambda f: f.t > done + AFTER_ACT_S, 2.0)
        return await self.see()


def argv(agy: str) -> list[str]:
    return [agy, "acp", "--sandbox"]


def ours(call: dict, conversation: str) -> bool:
    """One of Milo's two tools, or the agent opening what they returned."""
    args = call.get("args") or call.get("rawInput") or {}
    if call.get("name") == "call_mcp_tool":
        return args.get("ServerName") == "milo"
    if call.get("kind") == "read":
        paths = [str(v) for k, v in args.items() if "path" in k.lower()]
        home = home_folder()
        kept = [home / "mcp/milo", home / "brain" / conversation]
        return bool(paths) and all(any(Path(p).is_relative_to(k) for k in kept) and ".." not in p for p in paths)
    return False


def home_folder() -> Path:
    return Path.home() / ".gemini/antigravity-cli"


def forget(conversation: str) -> None:
    """Delete what `agy` wrote down about this task. Only files named by its own id."""
    if not _ID.fullmatch(conversation):
        return
    home = home_folder()
    shutil.rmtree(home / "brain" / conversation, ignore_errors=True)
    for f in [*home.glob(f"conversations/{conversation}.*"), *home.glob(f"annotations/{conversation}.*")]:
        f.unlink(missing_ok=True)


class Failed(Exception):
    pass


class Agent:
    """One `agy acp` process: JSON-RPC, one object per line."""

    def __init__(self, process: asyncio.subprocess.Process):
        self.p, self.last, self.conversation = process, 0, ""
        self.said: list[str] = []
        self.tokens = (0, 0)

    async def send(self, **message) -> None:
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", **message}).encode() + b"\n")
        await self.p.stdin.drain()

    async def ask(self, method: str, **params) -> dict:
        self.last += 1
        mine = self.last
        await self.send(id=mine, method=method, params=params)
        while line := await self.p.stdout.readline():
            try:
                m = json.loads(line)
            except ValueError:
                continue
            if not isinstance(m, dict):
                continue
            if "method" in m:
                await self.told(m)
            elif m.get("id") == mine:
                if "error" in m:
                    raise Failed(str((m["error"] or {}).get("message") or "error")[:300])
                return m.get("result") or {}
        raise Failed("the Antigravity CLI stopped")

    async def told(self, m: dict) -> None:
        params = m.get("params") or {}
        if m["method"] == "session/request_permission":
            want = "allow_once" if ours(params.get("toolCall") or {}, self.conversation) else "reject_once"
            pick = next((o.get("optionId") for o in params.get("options", []) if o.get("kind") == want), None)
            answer = {"outcome": "selected", "optionId": pick} if pick else {"outcome": "cancelled"}
            await self.send(id=m.get("id"), result={"outcome": answer})
        elif m["method"] == "session/update":
            self.update(params.get("update") or {})
        elif "id" in m:
            await self.send(id=m["id"], error={"code": -32601, "message": "not available"})

    def update(self, u: dict) -> None:
        kind = u.get("sessionUpdate")
        if kind == "agent_message_chunk" and (u.get("content") or {}).get("type") == "text":
            self.said.append(u["content"]["text"])
        elif kind == "tool_call":
            self.said.clear()  # what it said on the way; the answer comes after the last tool
        if kind in ("tool_call", "tool_call_update") and u.get("status") == "completed":
            if u.get("kind") in _OWN_WORK and not ours(u, self.conversation):
                raise Failed("the Antigravity CLI used a tool of its own, so Milo stopped it")
        if turn := (((u.get("_meta") or {}).get("antigravity") or {}).get("turnUsage")):
            self.tokens = (turn.get("inputTokens") or 0) + (turn.get("cachedReadTokens") or 0), turn.get("outputTokens") or 0


async def start(agy: str, folder: str) -> asyncio.subprocess.Process:
    return await asyncio.create_subprocess_exec(
        *argv(agy),
        stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
        env=child_env(agy),
        cwd=folder,
        limit=32 << 20,
        start_new_session=True,
    )


def tools(key: str) -> dict:
    env = {"MILO_HANDS_KEY": key, "PYTHONPATH": os.pathsep.join(p for p in sys.path if p), "PYTHONDONTWRITEBYTECODE": "1"}
    if port := os.environ.get("FREEFALL_PORT"):
        env["FREEFALL_PORT"] = port
    return {
        "name": "milo",
        "command": sys.executable,
        "args": ["-m", "freefall.mcp.hands"],
        "env": [{"name": k, "value": v} for k, v in env.items()],
    }


async def run(session, brain, request: str, model: str = "") -> RunResult:
    """Hand `request` to the agent and wait until it is done. Cancelling this stops the agent."""
    cli = next(c for c in accounts.CLIS if c.id == VENDOR)
    agy = accounts.find(cli)
    if agy is None:
        return RunResult("error", error=MISSING)
    if await session.ring.wait_first() is None:
        return RunResult("error", error="no screen frame")
    brain.task = request
    hands = session.hands = Hands(session, brain)
    folder = tempfile.mkdtemp(prefix="milo-")
    process = agent = None
    try:
        first = await hands.see()
        process = await start(agy, folder)
        agent = Agent(process)
        await agent.ask(
            "initialize",
            protocolVersion=1,
            clientCapabilities={"fs": {"readTextFile": False, "writeTextFile": False}, "terminal": False},
            clientInfo={"name": "milo", "title": "Milo", "version": __version__},
        )
        about = {"antigravity": {"systemPrompt": {"append": HOW + hands.prompt}}}
        try:
            opened = await agent.ask("session/new", cwd=folder, mcpServers=[tools(hands.key)], _meta=about)
        except Failed as exc:
            return RunResult("error", error=SIGNED_OUT if "auth" in str(exc).lower() else str(exc))
        agent.conversation = opened["sessionId"]
        known = [m.get("modelId") for m in (opened.get("models") or {}).get("availableModels", [])]
        if model in known:  # else the one the user chose in agy
            await agent.ask("session/set_model", sessionId=agent.conversation, modelId=model)
        picture = {"type": "image", "mimeType": "image/jpeg", "data": first["jpeg"]}
        ended = await agent.ask(
            "session/prompt", sessionId=agent.conversation, prompt=[{"type": "text", "text": first["text"]}, picture]
        )
        answer = "".join(agent.said).strip()
        if ended.get("stopReason") != "end_turn":
            return RunResult("error", summary=answer, error=f"the Antigravity CLI ended with {ended.get('stopReason')}")
        asked = answer.endswith(("?", "？"))
        return RunResult("asked" if asked else "done", summary=answer or "done", turns=hands.turn, commands=len(brain.confirmed))
    except Failed as exc:
        return RunResult("error", error=str(exc))
    finally:
        session.hands = None
        if hands.acting is not None:
            hands.acting.cancel()  # Stop: the lines of the last call do not run on
        if process is not None and process.returncode is None:
            with suppress(ProcessLookupError):
                os.killpg(process.pid, 9)
            await asyncio.shield(process.wait())
        if agent is not None:
            usage.add(model or VENDOR, *agent.tokens, role=usage.role())
            forget(agent.conversation)
        shutil.rmtree(folder, ignore_errors=True)
