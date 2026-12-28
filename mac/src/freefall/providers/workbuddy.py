"""WorkBuddy（腾讯）的会员：米洛本机定制，不要 API 费用。

It runs the `codebuddy` program inside the WorkBuddy app the user installed, Tencent's own command line, one short run per turn
(`-p`, stream-json in and out). Same rules as the ChatGPT plan (chatgpt.py):

- The sign-in belongs to that program. Nothing here reads or copies it.
  `workbuddy-ai:` (the international app) uses the app's own sign-in. The Chinese app keeps its sign-in to itself, so for
  `workbuddy:` the user signs the program in once: `login()` starts Tencent's own sign-in page (WeChat) in the browser.
- All its tools are off and it starts in an empty folder. If it calls one all the same, it is stopped and the turn fails.
- Its lines go through the same parser, gate and mode as any other model's.

A start takes 3 to 5 seconds, so the next run is started as soon as one is used and waits for its question.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import secrets
import tempfile
from contextlib import suppress
from pathlib import Path
from typing import Any, AsyncIterator, Callable, Sequence

import httpx

from ..commands import NORM1000
from ..words import say
from .base import Frame, Message, ProviderError, StreamTiming, ToolSpec
from .chatgpt import child_env, ownership_issue, trusted_executable
from .openai_compatible import on_the_grid

APPS = {"workbuddy": "WorkBuddy", "workbuddy-ai": "WorkBuddy AI"}
DEFAULT_MODELS = {"workbuddy": "mimo-v2.6-pro", "workbuddy-ai": "fast-model"}
SYSTEM = (
    "You answer for the desktop assistant Milo. Its instructions and the state of the screen are in the message. "
    "You have no tools: answer with text only, exactly in the format the instructions ask for."
)
INTERNAL = {"CODEBUDDY_INTERNET_ENVIRONMENT": "internal", "CODEBUDDY_FORCE_LITE_WB_BUNDLE": "1"}  # the Chinese app
LOGIN_SECONDS = 300.0
TURN_SECONDS = 120.0
SPARE_SECONDS = 180.0  # a run nobody needed ends after this


def find(vendor: str, home: Path | None = None) -> tuple[str, str] | None:
    """The app's own program and the command line script in it."""
    if ownership_issue():
        return None
    for folder in ("/Applications", str((home or Path.home()) / "Applications")):
        inside = Path(folder) / f"{APPS[vendor]}.app" / "Contents"
        exe = trusted_executable(inside / "MacOS" / "Electron")
        script = inside / "Resources" / "app.asar.unpacked" / "cli" / "bin" / "codebuddy"
        if exe and trusted_executable(script):
            return exe, str(script)
    return None


def _env(exe: str, vendor: str) -> dict[str, str]:
    return child_env(exe) | {"ELECTRON_RUN_AS_NODE": "1"} | (INTERNAL if vendor == "workbuddy" else {})


def build_input(messages: Sequence[Message], images: Sequence[Frame]) -> dict:
    parts = [m.content if m.role in ("system", "user") else f"[{m.role}]\n{m.content}" for m in messages if m.content]
    content: list[dict] = [
        {"type": "image", "source": {"type": "base64", "media_type": f.mime, "data": f.b64()}} for f in images
    ]
    content.append({"type": "text", "text": "\n\n".join(parts) or "Look at the screen and choose the next commands."})
    return {"type": "user", "message": {"role": "user", "content": content}}


class _Run:
    """One start of the program: it reads one question and answers it."""

    def __init__(self, process: asyncio.subprocess.Process, folder: tempfile.TemporaryDirectory):
        self.process, self.folder = process, folder
        self.until: asyncio.TimerHandle | None = None

    def stop(self) -> None:
        if self.until is not None:
            self.until.cancel()
        with suppress(ProcessLookupError):
            self.process.kill()
        self.folder.cleanup()


# argv and key -> the run that waits for its question, on its event loop.
_SPARE: dict[tuple, tuple[asyncio.AbstractEventLoop, asyncio.Task]] = {}


class WorkBuddyProvider:
    supports_images = True
    supports_audio_in = False
    coordinate_space = NORM1000  # the picture goes out as 1000x1000, so pixels and grid are the same numbers

    def __init__(self, model: str = "", *, vendor: str = "workbuddy-ai", argv: list[str] | None = None):
        self.vendor = vendor
        self.model = DEFAULT_MODELS[vendor] if model in ("", "default", "auto") else model
        self.name = f"{vendor}:{self.model}"
        self.reasoning_effort = ""
        self._argv = argv
        self.timing = StreamTiming()

    # ------------------------------------------------------------ starting it

    def _command(self) -> list[str]:
        if self._argv is not None:
            return self._argv
        found = find(self.vendor)
        if found is None:
            raise ProviderError(say("这台电脑没装 {0}，请先装好并登录。", APPS[self.vendor]))
        return [
            *found, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages",
            "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--setting-sources", "local",
            "--system-prompt", SYSTEM, "--model", self.model,
            *(("--effort", "low") if self.vendor == "workbuddy" else ()),  # as sure of the place, and much faster
        ]  # fmt: skip

    async def _start(self, argv: list[str]) -> _Run:
        folder = tempfile.TemporaryDirectory(prefix="milo-")
        try:
            p = await asyncio.create_subprocess_exec(
                *argv, stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
                cwd=folder.name, env=_env(argv[0], self.vendor), limit=1 << 26,
            )  # fmt: skip
        except OSError as exc:
            folder.cleanup()
            raise ProviderError(f"WorkBuddy did not start ({type(exc).__name__})") from exc
        return _Run(p, folder)

    def _spare(self) -> asyncio.Task:
        """The run that waits, or a new one."""
        argv, loop = self._command(), asyncio.get_running_loop()
        key = tuple(argv)
        kept = _SPARE.get(key)
        if kept is not None and kept[0] is loop and not kept[1].cancelled():
            return kept[1]
        task = loop.create_task(self._start(argv))
        _SPARE[key] = (loop, task)

        def drop() -> None:
            if _SPARE.get(key, (None, None))[1] is task:
                del _SPARE[key]
                if task.done() and not task.cancelled() and task.exception() is None:
                    task.result().stop()

        def timed(t: asyncio.Task) -> None:
            if not t.cancelled() and t.exception() is None:
                t.result().until = loop.call_later(SPARE_SECONDS, drop)

        task.add_done_callback(timed)
        return task

    async def _take(self) -> _Run:
        while True:
            task = self._spare()
            for key in [k for k, v in _SPARE.items() if v[1] is task]:
                del _SPARE[key]
            run = await task
            if run.until is not None:
                run.until.cancel()
            if run.process.returncode is None:
                return run
            run.stop()  # it ended while it waited
            await asyncio.sleep(0.2)

    async def warm(self) -> None:
        await asyncio.shield(self._spare())

    # ------------------------------------------------------------ one turn

    async def stream(
        self,
        messages: list[Message],
        *,
        images: Sequence[Frame] = (),
        tools: Sequence[ToolSpec] = (),
        max_tokens: int = 800,
    ) -> AsyncIterator[str]:
        self.timing = StreamTiming()
        messages, images = on_the_grid(messages, images)
        run = await self._take()
        wrote = False
        try:
            assert run.process.stdin and run.process.stdout
            with suppress(ConnectionError):
                run.process.stdin.write(json.dumps(build_input(messages, images)).encode() + b"\n")
                await run.process.stdin.drain()
            self.timing.mark_headers()
            self._spare()  # starts while this one thinks: the next turn finds it ready
            deadline = asyncio.get_running_loop().time() + TURN_SECONDS
            while True:
                async with asyncio.timeout_at(deadline):  # around the read, never around a yield
                    row = await run.process.stdout.readline()
                if not row:
                    raise ProviderError("WorkBuddy stopped in the middle of its answer")
                try:
                    m: dict[str, Any] = json.loads(row)
                except ValueError:
                    continue
                kind = m.get("type")
                event = (m.get("event") or {}) if kind == "stream_event" else {}
                if (event.get("content_block") or {}).get("type") == "tool_use" or kind == "control_request":
                    raise ProviderError("WorkBuddy started a tool, which Milo does not allow; the step was stopped")
                text = (event.get("delta") or {}).get("text")
                if text:
                    self.timing.mark_token()
                    wrote = True
                    yield text
                if event.get("type") == "message_delta" and event.get("usage"):
                    usage = event["usage"]
                    self.timing.input_tokens, self.timing.output_tokens = usage.get("input_tokens"), usage.get("output_tokens")
                    self.timing.truncated = (event.get("delta") or {}).get("stop_reason") == "max_tokens"
                if wrote and event.get("type") == "message_stop":
                    break  # its "result" comes two seconds later and says nothing new
                if kind != "result":
                    continue
                if m.get("is_error"):
                    raise self._refused(" ".join(str(e) for e in m.get("errors") or [m.get("result") or "error"]))
                if not wrote and m.get("result"):
                    self.timing.mark_token()
                    yield str(m["result"])
                break
            self.timing.mark_done()
        except TimeoutError as exc:
            raise ProviderError("WorkBuddy did not answer in time", status=504) from exc
        finally:
            run.stop()

    def _refused(self, why: str) -> ProviderError:
        if "Authentication required" in why or why.startswith("401"):
            if self.vendor == "workbuddy":
                return ProviderError(say("WorkBuddy 还没登录：在 设置 › 模型 里点“登录 WorkBuddy”。"), status=401)
            return ProviderError(say("请先打开 WorkBuddy 国际版登录。"), status=401)
        if "not allowed for user type" in why:
            return ProviderError(say("你的 WorkBuddy 账号用不了“{0}”这个模型，请换一个。", self.model), status=403)
        return ProviderError(f"WorkBuddy: {why[:240]}", status=429 if why.startswith("429") else None)


async def close_all() -> None:
    """Stop the runs that wait (tests, shutdown)."""
    for key, (_, task) in list(_SPARE.items()):
        _SPARE.pop(key, None)
        with suppress(Exception):
            (await task).stop()


def create(model: str, config: Any, vendor: str = "workbuddy") -> WorkBuddyProvider:
    return WorkBuddyProvider(model, vendor=vendor)


# ---------------------------------------------------------------- signing in


async def login(line: Callable[[str], None]) -> None:
    """The Chinese app's program signs in: its page opens in the browser and it keeps the sign-in itself.

    `line` gets "page URL" for a browser that did not open. Raises ProviderError when it did not work."""
    found = find("workbuddy")
    if found is None:
        raise ProviderError(say("这台电脑没装 {0}，请先装好并登录。", APPS["workbuddy"]))
    password = secrets.token_hex(16)  # its server answers on this computer only, and only to this
    with tempfile.TemporaryDirectory(prefix="milo-") as folder:
        p = await asyncio.create_subprocess_exec(
            *found, "--serve", "--host", "127.0.0.1", "--port", "0", "--no-session-persistence", "--setting-sources", "local",
            "--strict-mcp-config", "--tools", "",
            stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
            cwd=folder, env=_env(found[0], "workbuddy") | {"CODEBUDDY_GATEWAY_PASSWORD": password},
        )  # fmt: skip
        try:
            async with asyncio.timeout(LOGIN_SECONDS):
                await _sign_in(p, password, folder, line)
        except TimeoutError as exc:
            raise ProviderError(say("登录超时，请再点一次。"), status=504) from exc
        except httpx.HTTPError as exc:
            raise ProviderError(f"WorkBuddy: {type(exc).__name__}") from exc
        finally:
            with suppress(ProcessLookupError):
                p.kill()


async def _sign_in(p: asyncio.subprocess.Process, password: str, folder: str, line: Callable[[str], None]) -> None:
    assert p.stdout
    while True:
        row = (await p.stdout.readline()).decode("utf-8", "replace")
        if not row:
            raise ProviderError("WorkBuddy did not start")
        if at := re.search(r"http://127\.0\.0\.1:\d+", row):
            break
    reading = asyncio.create_task(p.stdout.read())  # so that it never waits for a reader
    headers = {"Authorization": f"Bearer {password}", "X-CodeBuddy-Request": "1", "Accept": "application/json, text/event-stream"}
    async with httpx.AsyncClient(base_url=at[0], headers=headers, timeout=None, trust_env=False) as web:
        web.headers["acp-connection-id"] = (await web.post("/api/v1/acp/connect", json={})).raise_for_status().json()["connectionId"]

        async def call(number: int, method: str, params: dict) -> dict:
            body = {"jsonrpc": "2.0", "id": number, "method": method, "params": params}
            async with web.stream("POST", "/api/v1/acp", json=body) as r:
                async for m in _events(r):
                    url = (m.get("params") or {}).get("authUrl")
                    if isinstance(url, str) and url.startswith("https://"):
                        line(f"page {url}")
                    if m.get("id") == number:
                        return m
            return {}

        try:
            await call(1, "initialize", {"protocolVersion": 1, "clientInfo": {"name": "Milo", "version": "1"}, "clientCapabilities": {}})
            # `authenticate` signs out first, and the WorkBuddy app shares this sign-in: never when there is one.
            if "result" in await call(2, "session/new", {"cwd": folder, "mcpServers": []}):
                return
            if "result" not in await call(3, "authenticate", {"methodId": "internal"}):  # "Login with WeChat"
                raise ProviderError(say("没登录成功，请再点一次。"), status=401)
        finally:
            reading.cancel()


async def _events(r: httpx.Response) -> AsyncIterator[dict]:
    async for row in r.aiter_lines():
        with suppress(ValueError):
            m = json.loads(row.removeprefix("data:"))
            if isinstance(m, dict):
                yield m
