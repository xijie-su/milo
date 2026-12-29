"""唱歌（本机定制）：`sing` 是干活的模型写一首新歌，`cover` 是用助理的嗓子翻唱一首现成的歌。界面去请唱歌服务唱，唱好了自己放出来。

设置 › 模型 › 唱歌 打开时，helpers.json 里有 `"singing": {"url": "http://127.0.0.1:19131/v1", "voice": ""}`；没有就没有这两件工具。
这里只把要唱的歌发给界面（事件 `song`），嗓子由界面管。现成的歌只有三个来处：这台电脑里的声音文件、以前翻唱过的、正在放的（界面录下来）。
不上网找歌，也不拆音乐软件的加密下载。
"""

from __future__ import annotations

import asyncio
import json
import re
import subprocess
import urllib.parse
import urllib.request
from collections.abc import Awaitable, Callable
from pathlib import Path
from types import SimpleNamespace
from typing import Any

from .helpers import Tool, load

MIN_SECONDS, MAX_SECONDS = 20, 240
LYRICS_CHARS, STYLE_CHARS, TITLE_CHARS = 3_000, 400, 60

ABOUT = (
    "Sings a new song aloud, in the assistant's own voice. Use it when the user asks you to make a song or to sing something without naming a song "
    "that exists (for that there is cover); do not open a music app or a website for that. You write the words. It takes one to two minutes to make and is then played by itself: after this call, finish with one "
    "short sentence that you are writing the song and will sing it in a minute or two. Never say that it is sung or ready, and do not recite the words. It is your own new song: never call it a cover or "
    "the name of a song that exists. Asked how far it is, go by `song` in the client state; without it no song is being made."
)
SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string", "description": "short title"},
        "lyrics": {
            "type": "string",
            "description": "new words in the user's language, one short sung line per line, [Verse] and [Chorus] on lines of their own; 8 lines, up to 16 only for a long song",
        },
        "style": {"type": "string", "description": "in English: genre, mood, clear lead vocal, instruments, tempo"},
        "seconds": {"type": "integer", "description": "length, about 6 per sung line"},
        "language": {"type": "string", "description": "zh, en, ja, ko, es, fr, de or ru"},
    },
    "required": ["title", "lyrics", "style"],
}


COVER_ABOUT = (
    "Sings a song that already exists, in the assistant's own voice: the singer is replaced and the music stays. Use it when you are asked to "
    "sing a song that has a name, or to cover one (翻唱, 用你的声音唱), also when you do not know that name: it looks for the song itself, so never look for it on "
    "the screen first. Not for only playing or putting on music (放歌, 播放): for that use a music app. It takes a sound file on this computer, a song covered before, or, with playing true, what the "
    "computer is playing at this moment (it sings along, some 15 seconds behind). It starts by itself in a few seconds: after this call, finish with one "
    "short sentence. Never say that it is sung already."
)
COVER_SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string", "description": "the song's name only, complete and never translated; speech recognition may have misheard a known one (清华词 is 青花瓷)"},
        "artist": {"type": "string", "description": "the singer, if the user said one"},
        "playing": {"type": "boolean", "description": "true: take the song that is playing now"},
        "seconds": {"type": "integer", "description": "with playing: only when the user wants just a part of it"},
    },
    "required": ["title"],
}
LISTEN_MAX = 330
MAX_BYTES = 80 << 20
# What music apps keep in a form that only they can open.
LOCKED = (".ncm", ".mflac", ".mgg", ".qmcflac", ".qmcogg", ".qmc0", ".qmc3", ".kgm", ".kgma", ".kwm", ".vpr")


def plain(text: str) -> str:
    return "".join(c for c in text.casefold() if c.isalnum())


def find(title: str, artist: str = "") -> tuple[Path | None, Path | None]:
    """The sound file of that song on this computer, else a protected download of it. Asks Spotlight; opens nothing."""
    word = "*".join(re.sub(r'["\\*?]+', " ", title).split())     # “new song” is also new-song
    if not plain(word):
        return None, None
    named = f'(kMDItemFSName == "*{word}*"cd || kMDItemTitle == "*{word}*"cd)'
    kinds = " || ".join(['(kMDItemContentTypeTree == "public.audio" && kMDItemDurationSeconds > 15)', *(f'kMDItemFSName == "*{x}"c' for x in LOCKED)])
    try:
        out = subprocess.run(["/usr/bin/mdfind", "-0", f"{named} && ({kinds})"], capture_output=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return None, None
    want, singer = plain(word), plain(artist)
    best: dict[bool, tuple[tuple[int, int, int], Path]] = {}
    for p in (Path(x) for x in out.decode("utf-8", "replace").split("\0") if x):
        if "Library" in p.parts or any(x.endswith(".app") for x in p.parts):
            continue
        try:
            size = p.stat().st_size
        except OSError:
            continue
        locked = p.suffix.lower() in LOCKED
        if not size or (size > MAX_BYTES and not locked):
            continue
        # “周杰伦 - 稻香 (Live)”: the name itself counts for more than a longer name that has it inside.
        pieces = {plain(x) for x in re.split(r"\s+[-–—]\s+|[-_–—()（）\[\]【】《》.]", p.stem)}
        rank = (int(bool(singer) and singer in plain(str(p))), int(want in pieces), -len(p.stem))
        if locked not in best or rank > best[locked][0]:
            best[locked] = (rank, p)
    return tuple(best[k][1] if k in best else None for k in (False, True))  # type: ignore[return-value]


def sung_before(url: str, title: str) -> str:
    """The number of an earlier cover of that song at the singing server, "" when there is none."""
    if not re.match(r"https://|http://(127\.0\.0\.1|localhost|\[::1\])[:/]", url):
        return ""
    try:
        ask = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with ask.open(f"{url.rstrip('/')}/covers?title={urllib.parse.quote(title)}", timeout=5) as r:
            number = str(json.load(r).get("id") or "")
    except (OSError, ValueError, AttributeError):
        return ""
    return number if re.fullmatch(r"[0-9a-f]{12}", number) else ""


def said(text: str, error: bool = False) -> Any:
    return SimpleNamespace(content=[SimpleNamespace(text=text)], structuredContent=None, isError=error)


class Singer:
    """Looks like the session of a connected tool server (helpers.Belt.call)."""

    def __init__(self, emit: Callable[..., Awaitable[None]]) -> None:
        self.emit = emit

    async def call_tool(self, _name: str, args: dict[str, Any]) -> Any:
        lyrics = str(args.get("lyrics") or "").strip()[:LYRICS_CHARS]
        lines = [x for x in lyrics.splitlines() if x.strip() and not x.strip().startswith("[")]
        if not lines:
            return said("There are no lyrics. Write them and call it again.", True)
        try:
            seconds = float(args.get("seconds") or 0)
        except (TypeError, ValueError):
            seconds = 0
        # Measured: 4 seconds a line and half of the words cannot be made out, 6 and they are clear at the first try.
        seconds = min(MAX_SECONDS, max(MIN_SECONDS, seconds, 8 + 5.5 * len(lines)))
        title = " ".join(str(args.get("title") or "").split())[:TITLE_CHARS] or lines[0].strip()[:TITLE_CHARS]
        style = " ".join(str(args.get("style") or "").split())[:STYLE_CHARS]
        await self.emit("song", title=title, lyrics=lyrics, style=style, seconds=seconds, language=str(args.get("language") or "")[:8].lower())
        return said(
            f"The song “{title}” is being made. It is NOT sung yet: it will play by itself in one to two minutes. Do not wait for it. "
            "Finish now and tell the user that you are writing it and will sing it in a moment."
        )


class Coverer:
    """`cover`: an existing song in the assistant's voice."""

    def __init__(self, emit: Callable[..., Awaitable[None]], url: str) -> None:
        self.emit, self.url = emit, url

    async def call_tool(self, _name: str, args: dict[str, Any]) -> Any:
        title, artist = (" ".join(str(args.get(k) or "").split())[:TITLE_CHARS] for k in ("title", "artist"))
        if args.get("playing") is True or str(args.get("playing")).lower() == "true":
            try:
                seconds = float(args.get("seconds") or 0)
            except (TypeError, ValueError):
                seconds = 0
            seconds = min(LISTEN_MAX, max(MIN_SECONDS, seconds)) if seconds else 0  # 0: all of it
            await self.send(title, "playing", seconds)
            return said(
                "It sings along with what is playing now: in about 15 seconds the assistant's voice begins and goes on to the end of the song; the original is "
                "silent meanwhile. Leave the music playing, touch nothing and do not wait for it. Finish now and tell the user so in one short sentence."
            )
        if not title:
            return said("Which song? Give its title, or playing true for the one that is playing now.", True)
        file, locked = await asyncio.to_thread(find, title, artist)
        if file:
            await self.send(title, str(file), 0)
            return said(f"Found “{file.name}”. The cover starts by itself in a few seconds. Do not wait for it. Finish now and tell the user in one short sentence.")
        if number := await asyncio.to_thread(sung_before, self.url, title):
            await self.send(title, f"id:{number}", 0)
            return said(f"“{title}” was covered before; it plays by itself in a moment. Finish now with one short sentence.")
        why = f"“{locked.name}” is a protected download that only its own app can play" if locked else f"There is no sound file of “{title}” on this computer"
        return said(
            f"{why}, so nothing is being made yet. Do not download it and do not make up a song instead. If the user's music app is here, play the song in it "
            "(never buy anything for that) and, once it is heard, call cover again with playing true. Otherwise tell the user to play the song and say "
            "“翻唱正在放的这首” (cover what is playing), or to put its file into the Music folder.",
            True,
        )

    async def send(self, title: str, cover: str, seconds: float) -> None:
        await self.emit("song", title=title, lyrics="", style="", seconds=seconds, language="", cover=cover)


def tools(data_dir: str | Path, emit: Callable[..., Awaitable[None]]) -> dict[str, Tool]:
    on = load(data_dir).get("singing")
    if not isinstance(on, dict):
        return {}
    return {
        "sing": Tool("sing", "Milo", "sing", ABOUT, SCHEMA, True, Singer(emit)),
        "cover": Tool("cover", "Milo", "cover", COVER_ABOUT, COVER_SCHEMA, True, Coverer(emit, str(on.get("url") or ""))),
    }
