"""画图和做视频（本机定制）：`picture` 生一张图或改一张图，`film` 做一段带声音的短视频。界面去请会员或者自己的创作服务做，做好了存进“图片/米洛”并打开给用户看。

设置里“创作”打开时，helpers.json 里有 `"studio": {"url": "http://127.0.0.1:19132/v1"}`；没有就没有这两件工具。
这里只把要做的东西发给界面（事件 `work`）。成品的位置先说好，用户接着说“发给谁”时模型知道去哪找。
"""

from __future__ import annotations

import re
import time
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Any

from .helpers import Tool, load
from .singing import said

FOLDER = Path("~/Pictures/米洛")
PROMPT_CHARS, TITLE_CHARS = 5_000, 30
SHAPES = ("square", "wide", "tall")
PICTURES = (".png", ".jpg", ".jpeg", ".webp", ".heic")

_SHAPE = {"type": "string", "enum": list(SHAPES), "description": "wide for a landscape or a computer, tall for a phone or a poster, else square"}
_TITLE = {"type": "string", "description": "short name in the user's language"}
ABOUT = (
    "Makes a picture (photo, painting, poster, logo, with written words if wanted) or, with change, edits one. Use it whenever the user asks you to draw, design "
    "or make a picture or to alter one; do not open a drawing app or a website for that. It takes about a minute and then opens by itself: after this call, "
    "finish with one short sentence. Never say that it is ready."
)
SCHEMA = {
    "type": "object",
    "properties": {
        "title": _TITLE,
        "prompt": {
            "type": "string",
            "description": "in English, 40 to 120 words: subject, setting, light, style, camera or medium, composition. Words to be written in the picture stay in their own "
            "language, in quotes, with their place. With change: only what is to be different, and what must stay",
        },
        "shape": _SHAPE,
        "large": {"type": "boolean", "description": "true for a wallpaper or for print; takes three times as long"},
        "change": {"type": "string", "description": "the picture to edit: last for the one made last, or the path of a picture file"},
    },
    "required": ["title", "prompt"],
}
FILM_ABOUT = (
    "Makes a short film with sound, 5 to 15 seconds, from words or, with start, from a picture that begins to move. Use it whenever the user asks you to make a "
    "video or an animation. It takes one to a few minutes and then opens by itself: after this call, finish with one short sentence. Never say that it is ready."
)
FILM_SCHEMA = {
    "type": "object",
    "properties": {
        "title": _TITLE,
        "prompt": {
            "type": "string",
            "description": "in English, one paragraph of 60 to 150 words: the subject and what it does from start to end, the camera, the light, and the sounds; spoken words in quotes, in their own language",
        },
        "seconds": {"type": "integer", "description": "5 to 15, usually 5"},
        "shape": _SHAPE,
        "start": {"type": "string", "description": "the first frame: last for the picture made last, or the path of a picture file"},
    },
    "required": ["title", "prompt"],
}


def newest(folder: Path) -> Path | None:
    try:
        return max((p for p in folder.iterdir() if p.suffix == ".png"), key=lambda p: p.stat().st_mtime, default=None)
    except OSError:
        return None


class Maker:
    """Looks like the session of a connected tool server (helpers.Belt.call)."""

    def __init__(self, emit: Callable[..., Awaitable[None]], folder: Path = FOLDER) -> None:
        self.emit, self.folder = emit, folder.expanduser()

    async def call_tool(self, name: str, args: dict[str, Any]) -> Any:
        film = name == "film"
        prompt = str(args.get("prompt") or "").strip()[:PROMPT_CHARS]
        if not prompt:
            return said("Say what it should show, in prompt.", True)
        given = str(args.get("start" if film else "change") or "").strip()
        source = None
        if given:
            source = newest(self.folder) if given.lower() == "last" else Path(given).expanduser()
            if source is None or source.suffix.lower() not in PICTURES or not source.is_file():
                return said("There is no such picture file. Give the full path of a PNG, JPEG, WebP or HEIC, or last for the one made last (it may still be in the making).", True)
        try:
            seconds = min(15.0, max(5.0, float(args.get("seconds") or 5)))
        except (TypeError, ValueError):
            seconds = 5.0
        shape = args.get("shape") if args.get("shape") in SHAPES else "wide" if film else "square"
        words = re.sub(r'[\\/:*?"<>|.\s]+', " ", str(args.get("title") or "")).strip()[:TITLE_CHARS].strip() or ("video" if film else "picture")
        title = f"{words} {time.strftime('%m%d-%H%M%S')}"
        more = {"picture": str(source)} if source else {}
        await self.emit("work", what="video" if film else "image", title=title, prompt=prompt, shape=shape, large=args.get("large") is True, seconds=seconds, **more)
        return said(
            f"It is being made and is NOT ready yet: it opens by itself in {'a few minutes' if film else 'about a minute'} and is saved as "
            f"{self.folder / title}{'.mp4' if film else '.png'}. Do not wait for it. Finish now with one short sentence."
        )


def tools(data_dir: str | Path, emit: Callable[..., Awaitable[None]]) -> dict[str, Tool]:
    if not isinstance(load(data_dir).get("studio"), dict):
        return {}
    maker = Maker(emit)
    return {
        "picture": Tool("picture", "Milo", "picture", ABOUT, SCHEMA, True, maker),
        "film": Tool("film", "Milo", "film", FILM_ABOUT, FILM_SCHEMA, True, maker),
    }
