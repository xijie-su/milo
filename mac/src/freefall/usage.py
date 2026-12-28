"""How many tokens each model used, by day (local change).

`usage.json` in the data folder: {"2026-12-25": {"qwen4-35b-a3b": {"input": 1, "output": 2, "requests": 3}}}, the same
shape the phone keeps. Only counts, never what was asked or answered. The app reads it for Settings > 用量.
Next to the counts: `role` ("expert", "voice"; absent for the model that does the work), and how long its requests took:
`first` and `took` are sums of milliseconds (until something came back, until all of it was there) over `timed` requests.
Nothing is written until the brain that serves the app calls `keep_in`.
"""

from __future__ import annotations

import json
import os
import tempfile
import time
from contextlib import contextmanager
from contextvars import ContextVar
from pathlib import Path

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None

FILE_NAME = "usage.json"
KEPT_DAYS = 400

_folder: Path | None = None
_role: ContextVar[str] = ContextVar("role", default="")


def keep_in(folder: str | os.PathLike | None) -> None:
    global _folder
    _folder = Path(folder).expanduser() if folder else None


@contextmanager
def as_role(name: str):
    """What the requests made meanwhile are for: "expert"."""
    token = _role.set(name)
    try:
        yield
    finally:
        _role.reset(token)


def role() -> str:
    return _role.get()


def read(event: dict) -> tuple[int, int]:
    """(tokens in, tokens out) told by one stream event of any vendor; zeros when it says nothing."""
    inner = event.get("response") or event.get("message")
    u = event.get("usage") or event.get("usageMetadata") or (inner.get("usage") if isinstance(inner, dict) else None)
    if not isinstance(u, dict):
        return 0, 0

    def first(*names: str) -> int:
        return next((v for n in names if isinstance(v := u.get(n), int)), 0)

    return (
        first("prompt_tokens", "input_tokens", "promptTokenCount"),
        first("completion_tokens", "output_tokens", "candidatesTokenCount") + first("thoughtsTokenCount"),
    )


def add(
    model: str, tokens_in: int, tokens_out: int, now: float | None = None, *, role: str = "", first: float = 0.0, took: float = 0.0
) -> None:
    """One request. Counting must never stop a task, so a file that cannot be written is left alone."""
    if _folder is None or tokens_in + tokens_out <= 0:
        return
    try:
        _write(model or "?", tokens_in, tokens_out, time.time() if now is None else now, role, first, took)
    except OSError:
        pass


def _write(model: str, tokens_in: int, tokens_out: int, now: float, role: str = "", first: float = 0.0, took: float = 0.0) -> None:
    path = _folder / FILE_NAME
    _folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(f"{path}.lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        if fcntl:
            fcntl.flock(fd, fcntl.LOCK_EX)
        try:
            days = json.loads(path.read_text("utf-8"))
        except (OSError, ValueError):
            days = {}
        if not isinstance(days, dict):
            days = {}
        use = days.setdefault(_day(now), {}).setdefault(model, {"input": 0, "output": 0, "requests": 0})
        use["input"] += tokens_in
        use["output"] += tokens_out
        use["requests"] += 1
        if role:
            use["role"] = role
        if took > 0:  # seconds in, milliseconds kept
            for name, more in (("first", round(first * 1000)), ("took", round(took * 1000)), ("timed", 1)):
                use[name] = use.get(name, 0) + more
        oldest = _day(now - KEPT_DAYS * 86_400)
        days = {d: m for d, m in days.items() if d >= oldest}
        out, name = tempfile.mkstemp(dir=_folder, prefix=".usage-")  # 0600
        with os.fdopen(out, "w", encoding="utf-8") as f:
            json.dump(days, f, ensure_ascii=False)
        os.replace(name, path)
    finally:
        os.close(fd)


def _day(t: float) -> str:
    return time.strftime("%Y-%m-%d", time.localtime(t))
