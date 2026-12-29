"""自动化任务（本机定制）：到点自己做的事。

用户说“每天早上八点……”“二十分钟后提醒我……”，模型用 `automation` 工具把它拆成步骤记下来，写进 `~/.freefall/automations.json`；
到点了就当成一件普通的事去做（付款、删除照样先问）。第一次自己做成以后，把真正走通的那条路写成一份“做法”（lessons.py）挂在上面，
以后照着做，又快又稳；照着做连着两次不成，就丢掉那份做法，下次做成了重新记。设置里能看、能停、能马上跑一次、能删。

  {"id","title","task","steps":[…],"say":"只是念一句话","at":"08:00","days":[0–6，周一是 0],"every":分钟,"next":到点的时间,
   "on":true,"run":false,"last","result","ok","runs","fails","lesson"}      没有 at 也没有 every 的是只做一次的
"""

from __future__ import annotations

import ctypes
import re
import sys
import time
import uuid
from collections.abc import Awaitable, Callable
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

from .helpers import Tool
from .jsonfile import JsonFile
from .long_memory import alike, clean, own_words
from .singing import said
from .words import say

MAX = 50
LATE_S = 30 * 60  # so long it waits for the computer to be free; after that this time is skipped
QUIET_S = 20  # the user's hands are off mouse and keyboard this long before it starts
LEAST_EVERY = 5
STEPS, STEP_CHARS, TASK_CHARS, TITLE_CHARS = 20, 300, 1_500, 40
DAYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")

ABOUT = (
    "Things you do by yourself at a set time, and ways of doing things worth keeping. add: the user wants something later or again and again (every morning, on "
    "Fridays, tomorrow at 8, in 20 minutes): do not do it now, call this once with title, when, and task with steps; for a mere reminder, say instead of task. list "
    "shows them; change, pause, resume, run (now) and delete take the id or the title. keep_method: the user wants the way the last thing was done kept for next "
    "time. as_done with add: it is the thing just done. Only when the user asks for it themself. Then finish with one short sentence that says when it will happen."
)
SCHEMA = {
    "type": "object",
    "properties": {
        "do": {"type": "string", "enum": ["add", "list", "change", "pause", "resume", "run", "delete", "keep_method"]},
        "title": {"type": "string", "description": "a few words in the user's language"},
        "task": {"type": "string", "description": "the whole request in the user's words, complete by itself, without the time"},
        "steps": {"type": "array", "items": {"type": "string"}, "description": "the task in 2 to 12 short steps in order, each with how to tell that it is done"},
        "say": {"type": "string", "description": "only for a reminder: the words spoken aloud then"},
        "at": {"type": "string", "description": "HH:MM, 24 hours"},
        "days": {"type": "array", "items": {"type": "string", "enum": list(DAYS)}, "description": "with at: these weekdays, every week"},
        "date": {"type": "string", "description": "with at: only once, today, tomorrow or YYYY-MM-DD"},
        "in_minutes": {"type": "integer", "description": "only once, so many minutes from now"},
        "every_minutes": {"type": "integer", "description": "again and again, 5 or more"},
        "as_done": {"type": "boolean"},
        "id": {"type": "string"},
    },
    "required": ["do"],
}


class Wrong(ValueError):
    """What the model has to put right."""


def next_at(at: str, days: list[int], now: datetime) -> float:
    h, m = map(int, at.split(":"))
    for n in range(8):
        t = (now + timedelta(days=n)).replace(hour=h, minute=m, second=0, microsecond=0)
        if t > now and (not days or t.weekday() in days):
            return t.timestamp()
    raise Wrong("no such day")


def when(args: dict[str, Any], now: datetime | None = None) -> dict[str, Any]:
    """The time as it is kept, from what the model gave."""
    now = now or datetime.now()

    def number(key: str, least: int, most: int) -> int | None:
        if args.get(key) in (None, "", 0):
            return None
        try:
            return min(most, max(least, int(args[key])))
        except (TypeError, ValueError):
            raise Wrong(f"{key} must be a number of minutes.") from None

    if (n := number("in_minutes", 1, 525_600)) is not None:
        return {"next": now.timestamp() + n * 60}
    at = str(args.get("at") or "").strip()
    if not at:
        if (n := number("every_minutes", LEAST_EVERY, 525_600)) is not None:
            return {"every": n, "next": now.timestamp() + n * 60}
        raise Wrong("Say when: at (HH:MM) with days or date, or in_minutes, or every_minutes.")
    m = re.fullmatch(r"(\d{1,2}):(\d{2})", at)
    if not m or int(m[1]) > 23 or int(m[2]) > 59:
        raise Wrong("at must be HH:MM, 24 hours.")
    at = f"{int(m[1]):02d}:{m[2]}"
    if date := str(args.get("date") or "").strip().lower():
        try:
            d = now + timedelta(days=date == "tomorrow") if date in ("today", "tomorrow") else datetime.strptime(date, "%Y-%m-%d")
        except ValueError:
            raise Wrong("date must be today, tomorrow or YYYY-MM-DD.") from None
        t = d.replace(hour=int(m[1]), minute=int(m[2]), second=0, microsecond=0)
        if t <= now:
            raise Wrong(f"That is over: it is {now:%Y-%m-%d %H:%M} now.")
        return {"next": t.timestamp()}
    given = args.get("days") or []
    given = re.split(r"[,\s]+", given) if isinstance(given, str) else given if isinstance(given, list) else []
    days = sorted({DAYS.index(k) for x in given if (k := str(x).strip().lower()[:3]) in DAYS})
    return {"at": at, "days": [] if len(days) == 7 else days, "next": next_at(at, days, now)}


def shown(a: dict[str, Any]) -> str:
    """When it runs, for the model."""
    if a.get("every"):
        return f"every {a['every']} minutes"
    if a.get("at"):
        return (", ".join(DAYS[d] for d in a.get("days") or []) or "every day") + f" at {a['at']}"
    return "once"


class Automations(JsonFile):
    NAME = "automations.json"

    def all(self) -> list[dict[str, Any]]:
        return self.rows(self.read(), "automations", "id", "title", "next")

    def get(self, name: str) -> dict[str, Any] | None:
        name = name.strip().lower()
        rows = self.all()
        same = [a for a in rows if a["id"] == name or a["title"].lower() == name]
        near = same or [a for a in rows if name and (name in a["title"].lower() or a["title"].lower() in name)]
        return near[0] if len(near) == 1 or same else None

    def add(self, a: dict[str, Any]) -> dict[str, Any]:
        a = {"id": uuid.uuid4().hex[:8], "on": True, "made": time.time(), "runs": 0, "fails": 0, **a}
        with self.locked():
            old = [x for x in self.all() if x["on"] or time.time() - x["next"] < 30 * 86_400]  # done once long ago: gone
            if len(old) >= MAX:
                raise Wrong(f"There are {MAX} already. Delete some first.")
            self.write({"automations": [a, *old]})
        return a

    def change(self, id: str, **new: Any) -> dict[str, Any] | None:
        with self.locked():
            rows = self.all()
            a = next((x for x in rows if x["id"] == id), None)
            if a is not None:
                a.update(new)
                self.write({"automations": rows})
        return a

    def delete(self, id: str) -> None:
        with self.locked():
            self.write({"automations": [x for x in self.all() if x["id"] != id]})

    def due(self, now: float) -> dict[str, Any] | None:
        for a in (rows := self.all()):
            if a.get("renew"):  # switched on again in Settings
                a.update(self.change(a["id"], renew=None, **self.later(a, now)) or {})
        rows = [a for a in rows if a.get("run") or (a["on"] and a["next"] <= now)]
        return min(rows, key=lambda a: (not a.get("run"), a["next"]), default=None)

    def later(self, a: dict[str, Any], now: float) -> dict[str, Any]:
        """Its next time; once is over."""
        if a.get("every"):
            return {"next": now + a["every"] * 60}
        if a.get("at"):
            return {"next": next_at(a["at"], a.get("days") or [], datetime.fromtimestamp(now))}
        return {"on": False}

    def began(self, a: dict[str, Any], now: float) -> None:
        """Asked for with run, its own time stays as it is."""
        self.change(a["id"], run=False, last=now, **(self.later(a, now) if a["on"] and a["next"] <= now else {}))

    def ended(self, id: str, ok: bool | None, result: str) -> dict[str, Any] | None:
        """ok None: nobody's fault (stopped, or it asks something)."""
        a = next((x for x in self.all() if x["id"] == id), None)
        if a is None:
            return None
        fails = 0 if ok else int(a.get("fails") or 0) + (ok is False)
        return self.change(id, ok=ok, result=clean(result, 300), runs=int(a.get("runs") or 0) + bool(ok), fails=fails)


def hint(a: dict[str, Any], lesson: str | None) -> str:
    text = (
        f"This is an automation the user set up earlier ({a['title']}). It is due and runs by itself now, so do it and set nothing up; the user may not be there. Do all of it without questions, and leave out "
        "only what needs their approval and does not get it. Finish with one or two sentences that say what came of it."
    )
    return text + (f"\nThis is how it worked last time. Follow it; go by the screen where it differs:\n{lesson}" if lesson else "")


def quiet_seconds() -> float:
    """How long the user has not touched mouse or keyboard."""
    try:
        if sys.platform == "darwin":
            f = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices").CGEventSourceSecondsSinceLastEventType
            f.restype, f.argtypes = ctypes.c_double, (ctypes.c_int32, ctypes.c_uint32)
            return float(f(1, 0xFFFFFFFF))
        if sys.platform == "win32":

            class Last(ctypes.Structure):
                _fields_ = (("size", ctypes.c_uint), ("time", ctypes.c_uint))

            x = Last(ctypes.sizeof(Last), 0)
            ctypes.windll.user32.GetLastInputInfo(ctypes.byref(x))
            return ((ctypes.windll.kernel32.GetTickCount() - x.time) & 0xFFFFFFFF) / 1000
    except (OSError, AttributeError):
        pass
    return 1e9


class Planner:
    """Looks like the session of a connected tool server (helpers.Belt.call)."""

    def __init__(self, book: Automations, heard: Callable[[], str | None], approve: Callable[[str], Awaitable[bool]], keep_method: Callable[[str | None], Awaitable[str]]) -> None:
        self.book, self.heard, self.approve, self.keep_method = book, heard, approve, keep_method

    async def call_tool(self, name: str, args: dict[str, Any]) -> Any:
        do = str(args.get("do") or "").strip().lower()
        if do == "list":
            rows = [self.row(a) for a in self.book.all()]
            return said("\n".join(rows) if rows else "There are no automations.")
        heard = self.heard()
        if heard is None:
            return said("Only the user sets these up. This task was not started by them.", True)
        try:
            if do == "keep_method":
                return said(await self.keep_method(None))
            return said(await (self.add(args, heard) if do == "add" else self.edit(do, args)))
        except Wrong as exc:
            return said(str(exc), True)

    @staticmethod
    def row(a: dict[str, Any]) -> str:
        state = f"next {time.strftime('%Y-%m-%d %H:%M', time.localtime(a['next']))}" if a["on"] else "off"
        last = f"; last time {'it worked' if a.get('ok') else 'it did not finish'}: {a.get('result') or '-'}" if a.get("last") else ""
        return f"- {a['id']} “{a['title']}”: {shown(a)}, {state}{last}"

    @staticmethod
    def what(args: dict[str, Any]) -> dict[str, Any]:
        out: dict[str, Any] = {}
        for key, limit in (("title", TITLE_CHARS), ("task", TASK_CHARS), ("say", STEP_CHARS)):
            if text := clean(args.get(key), limit):
                out[key] = text
        steps = args.get("steps")
        steps = steps.splitlines() if isinstance(steps, str) else steps if isinstance(steps, list) else []
        steps = [" → ".join(str(v) for v in x.values() if v) if isinstance(x, dict) else x for x in steps]
        if steps := [t for x in steps[:STEPS] if (t := re.sub(r"^\s*\d+[.、)）]\s*", "", clean(x, STEP_CHARS)))]:
            out["steps"] = steps
        return out

    async def add(self, args: dict[str, Any], heard: str) -> str:
        a = {**self.what(args), **when(args)}
        if a.get("say") and "steps" not in a:
            a.pop("task", None)  # a mere reminder, whatever else was filled in
        words = a.get("task") or a.get("say")
        if not words:
            raise Wrong("Say what to do, in task, or the words of the reminder, in say.")
        if a.get("task"):
            a.pop("say", None)
            if len(a["task"]) >= 10 and "steps" not in a:
                raise Wrong("Split it into steps too: 2 to 12, in order, each with how to tell that it is done.")
        a.setdefault("title", words[:TITLE_CHARS])
        if any(x["on"] and alike(x.get("task") or x.get("say") or "", words) and shown(x) == shown(a) and shown(a) != "once" for x in self.book.all()):
            raise Wrong("That automation is already there. Use change to alter it.")
        if not own_words(f"{a['title']} {words}", heard) and not await self.approve(say("以后到点就自动做“{0}”吗？", a["title"])):
            raise Wrong("The user does not want it. Go on.")
        a = self.book.add(a)
        if args.get("as_done") is True and a.get("task"):
            await self.keep_method(a["id"])
        now = datetime.now()
        return f"Set up: {self.row(a)[2:]}. (It is {now:%Y-%m-%d %H:%M}, {DAYS[now.weekday()]}, now.)"

    async def edit(self, do: str, args: dict[str, Any]) -> str:
        a = self.book.get(str(args.get("id") or args.get("title") or ""))
        if a is None:
            raise Wrong("Which one? These are there:\n" + ("\n".join(map(self.row, self.book.all())) or "none"))
        if do == "delete":
            self.book.delete(a["id"])
            return f"Deleted: “{a['title']}”."
        new: dict[str, Any]
        if do == "run":
            new = {"run": True}
        elif do == "pause":
            new = {"on": False}
        elif do == "resume":
            new = {"on": True, **self.book.later(a, time.time())} if a.get("at") or a.get("every") else when(args) | {"on": True}
        elif do == "change":
            new = self.what(args) if args.get("id") else {k: v for k, v in self.what(args).items() if k != "title"}
            if any(args.get(k) for k in ("at", "date", "days", "in_minutes", "every_minutes")):
                new |= {"at": None, "days": [], "every": None, "on": True} | when({"at": a.get("at"), **{k: v for k, v in args.items() if v}})
            if new.get("task") or new.get("steps"):
                new |= {"lesson": None, "fails": 0}  # another thing now: the old way of doing it does not count
            if not new:
                raise Wrong("Say what is to change.")
        else:
            raise Wrong("do must be one of: " + ", ".join(SCHEMA["properties"]["do"]["enum"]))
        a = self.book.change(a["id"], **new)
        return f"Done: {self.row(a)[2:]}" + (". It starts in a moment, once you have finished: finish now." if do == "run" else "")


def tools(planner: Planner) -> dict[str, Tool]:
    return {"automation": Tool("automation", "Milo", "automation", ABOUT, SCHEMA, True, planner)}
