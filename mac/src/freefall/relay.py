"""Other computers of the same user (local change).

Each computer runs a small relay next to its Freefall (scripts/relay_service.py). This is the brain's side:
it knows which other computers there are, and hands one of them a whole task. That computer's own Freefall
plans it, acts and asks for its confirmations; only the confirmation cards come back here.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
from collections.abc import Awaitable, Callable
from pathlib import Path

from .words import say

HOME = Path("~/.freefall").expanduser()
HOUSE = "米家"  # not a computer: the home's appliances behind the same relay (scripts/mijia)
WAIT_S = 25  # how long one question to the relay may stay open
RELAYED_HINT = (
    "The user gave this task from another device and cannot see this screen. "
    "Finish it without asking back when you can, and put the answer itself in done."
)


class RelayError(Exception):
    """In the user's language: it may be read aloud."""


def devices() -> list[str]:
    """The other computers, and the user's phone, this one can hand a task to."""
    try:
        conf = json.loads((HOME / "relay.json").read_text(encoding="utf-8"))
        return [name for name in [*conf.get("next", {}), conf.get("phone"), *conf.get("up", {}).get("names", [])] if isinstance(name, str) and name.strip()]
    except (OSError, ValueError, AttributeError):
        return []


def hint(names: list[str]) -> str:
    """One line of the prompt. tool_dialect.py rewrites it for models that answer with tool calls."""
    line = (
        f"Other devices: {', '.join(names)}. Each has its own screen, apps and its own Freefall. When the user names one "
        "of them, do not look for it on this screen: hand it the whole task, in the user's words. "
        f'Write remote "{names[0]}: TASK" as the only line of the turn; its answer comes with the next screenshot.'
    )
    return line + HOUSE_HINT if HOUSE in names else line


HOUSE_HINT = (
    f" {HOUSE} is the user's home, not a computer: lights, air conditioners, curtains, purifiers, the TV, the clothes airer, room "
    f"temperature, air quality and the home's scenes (回家, 晚安) all go to {HOUSE}, in the user's own words with the room, "
    "even when the user does not say its name."
)


def split(text: str, names: list[str]) -> tuple[str, str]:
    """("台式机", "打开计算器") from "台式机: 打开计算器". With one other computer the name may be missing."""
    head, _, rest = re.sub("：", ":", text, count=1).partition(":")
    for name in names:
        if name in head and rest.strip():
            return name, rest.strip()
    if len(names) == 1 and text.strip():
        return names[0], text.strip()
    raise RelayError(say("没有叫“{0}”的设备，现在能派活的有：{1}", head.strip()[:20], "、".join(names) or say("没有")))


async def ask(request: dict, path: str | None = None) -> dict:
    """One request to the relay on this computer, one line of JSON each way."""
    try:
        reader, writer = await asyncio.open_unix_connection(path or os.fspath(HOME / "relay.sock"), limit=1 << 20)
    except OSError:
        raise RelayError(say("传话程序没有在运行")) from None
    try:
        writer.write(json.dumps(request).encode() + b"\n")
        await writer.drain()
        async with asyncio.timeout(WAIT_S + 60):  # opening Freefall over there takes a while
            answer = json.loads(await reader.readline() or b"{}")
    except (OSError, ValueError, TimeoutError):
        raise RelayError(say("传话中断了，那边做没做完不清楚")) from None
    finally:
        writer.close()
    if answer.get("error") or not answer:
        raise RelayError(str(answer.get("error") or say("传话程序没有回话"))[:300])
    return answer


async def run(device: str, task: str, confirm: Callable[[str], Awaitable[bool]]) -> dict:
    """The finished task: {"state": "done" | "needs_input" | "stopped", "result": ...}. Stopping this stops it there too."""
    try:
        answer = await ask({"op": "run", "device": device, "task": task, "wait": WAIT_S})
        while answer.get("state") in ("running", "confirm"):
            if answer["state"] == "confirm":
                ok = await confirm(f"{device}：{answer['confirm']['summary']}")
                await ask({"op": "answer", "device": device, "confirm_id": answer["confirm"]["id"], "approved": ok is True})
            answer = await ask({"op": "wait", "device": device, "id": answer["id"], "wait": WAIT_S})
        return answer
    except asyncio.CancelledError:
        # The user stopped this task: nothing may go on over there.
        await asyncio.shield(_stop(device))
        raise


async def _stop(device: str) -> None:
    try:
        async with asyncio.timeout(5):
            await ask({"op": "stop", "device": device})
    except (RelayError, TimeoutError):
        pass
