"""The assistant's name: what it is called now, and hearing that name in what speech-to-text wrote.

The user picks a person (里昂, 安娜 …) or types a name of their own; the app writes it to `name.json` in the
data folder, read again whenever it changes. "米洛" / "Milo" always works too (live/local.py, orders.py).

Speech-to-text writes a name with whatever characters sound like it: 里昂 comes back as 李昂 or 李扬. So a Chinese
name is compared by sound, unless what was written is an everyday word (立案, 医生) or runs into one (按那|个).
Other scripts allow for spelling. The phone app does the same (android: helper/Names.kt), with the same names.txt.
"""

from __future__ import annotations

import json
import re
import unicodedata
from functools import cache
from pathlib import Path

from .orders import hello
from .words import code

FILE_NAME = "name.json"
MAX_LEN = 24
_HELLO = r"hey|hi|hello"
_HEY = r"嗯|嘿|黑|嗨|喂|哎|诶|欸|你好|ねえ|ねぇ"
_WORD = re.compile(r"[^\W\d_\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]+(?:['’][^\W\d_]+)?")
_VOCATIVE = re.compile(r"(?:이?야|아|씨|님)?")
# Told only "Clara.", Whisper leaves the name out as already said; in a greeting it writes it. In Japanese and
# Korean the greeting made it hear the name in plain noise, so there the name stands alone, as in Chinese.
_PROMPTS = {
    "zh": "以下是普通话的句子，用简体中文书写。{}。",
    "en": "Hey {}, hello.",
    "es": "Hola, {}, ¿qué tal?",
    "fr": "Bonjour {}, ça va ?",
    "de": "Hallo {}, wie geht's?",
}

folder: Path | None = None  # the data folder; None (tests, the command line) means no name of its own
_read: tuple[int, str] = (0, "")


def use(data_dir: str | Path | None) -> None:
    global folder, _read
    folder, _read = (Path(data_dir).expanduser() if data_dir else None), (0, "")


def tidy(name: object) -> str:
    """A name as it can be used: one line, no quotes or marks, not long."""
    text = " ".join(re.sub(r"[^\w\s'’·.-]", " ", str(name or "")).split())
    return text[:MAX_LEN].strip(" '’·.-_")


def current() -> str:
    """The name now, "" when the app has not said."""
    global _read
    if folder is None:
        return ""
    path = folder / FILE_NAME
    try:
        at = path.stat().st_mtime_ns
        if at != _read[0]:
            _read = (at, tidy(json.loads(path.read_text("utf-8")).get("name")))
    except (OSError, ValueError, AttributeError):
        return ""
    return _read[1]


def introduce(prompt: str) -> str:
    """The prompt with the assistant's own name in place of the app's."""
    if not (name := current()) or name in ("米洛", "Milo"):
        return prompt
    known = f"{name} (the app is called 米洛 Milo, and the user may call you that too)"
    return prompt.replace("米洛 (Milo)", known, 1).replace("Your name is 米洛 and only 米洛", f"Your name is {name}")


def hint(language: str) -> str:
    """What to tell speech-to-text beforehand, so that it spells the name right; "" for nothing."""
    name = current()
    return _PROMPTS.get(language, "{}.").format(name) if name else ""


def end(text: str) -> int:
    """Where the request starts in `text` when it opens with the name, else -1."""
    name = current()
    if not name:
        return -1
    # Before Chinese and Japanese words no space is needed; before others the greeting must be a word of its own.
    greeting = re.match(rf"[\W_]*(?:(?:{_HELLO}|{hello() or 'hello'})(?![^\W\d_])|{_HEY})[\W_]*", text, re.IGNORECASE)
    for start in dict.fromkeys((greeting.end() if greeting else 0, 0)):
        at, found = start + len(re.match(r"[\W_]*", text[start:])[0]), -1
        for _ in range(3):
            if (stop := _one(text, at, name)) < 0:
                break
            at = found = stop + len(re.match(r"[\W_]*", text[stop:])[0])
        if found >= 0:
            return found
    return -1


def _one(text: str, at: int, name: str) -> int:
    """The end of one `name` at `at`, or -1."""
    for word in (name, *_data().heard.get(name, ())):
        stop = at + len(word)
        if text[at:stop].casefold() == word.casefold() and (_apart(text, stop) or len(word) > 1 and _joins(word)):
            return stop
    if all(_han(c) for c in name):
        return _by_sound(text, at, name) if len(name) > 1 and code() == "zh" else -1
    if all(_kana(c) for c in name):
        return _by_kana(text, at, name)
    if any("\uac00" <= c <= "\ud7af" for c in name):
        m = re.compile(r"[\uac00-\ud7af]+").match(text, at)
        if not m:
            return -1
        for cut in {len(m[0]), *(len(m[0]) - n for n in (1, 2))}:  # 안나야, 레온아
            if cut > 0 and _VOCATIVE.fullmatch(m[0][cut:]) and _close(_fold(m[0][:cut]), _fold(name)):
                return m.end()
        return -1
    said, stop = [], at
    for _ in range(len(_WORD.findall(name))):
        m = re.compile(r"[\s'’·.-]*").match(text, stop)
        m = _WORD.match(text, m.end())
        if not m:
            return -1
        said.append(m[0])
        stop = m.end()
    return stop if said and _close(_spelt("".join(said)), _spelt("".join(_WORD.findall(name)))) else -1


def _by_sound(text: str, at: int, name: str) -> int:
    d, stop, before = _data(), at + len(name), ""
    heard = text[at:stop]
    if len(heard) < len(name):
        return -1
    for want, got in zip(name, heard, strict=True):
        a, b = d.sound.get(want), d.sound.get(got)
        if want != got and (not a or not b or not _alike(a, b, before)):
            return -1
        before = a or ""
    return -1 if heard in d.words or heard[-1] + text[stop : stop + 1] in d.words else stop


def _alike(want: str, got: str, before: str) -> bool:
    # "li ang" said in one breath is "li yang".
    glide = {"i": "y", "u": "w", "o": "w"}.get(before[-1:], "") if want[0] in "aoe" else ""
    return _blur(got) == _blur(want) or bool(glide) and _blur(got) == glide + _blur(want)


def _blur(sound: str) -> str:
    """Sounds many speakers do not tell apart: zh/z, ch/c, sh/s, and -ng/-n after a, e, i."""
    return re.sub(r"(?<=[aei])ng$", "n", re.sub(r"^([zcs])h", r"\1", sound))


def _by_kana(text: str, at: int, name: str) -> int:
    def flat(s: str) -> str:
        return "".join(chr(ord(c) + 0x60) if "\u3041" <= c <= "\u3096" else c for c in s if c != "ー")

    for stop in range(at + 1, min(len(text), at + len(name) + 2) + 1):
        if flat(text[at:stop]) == flat(name) and text[stop : stop + 1] != "ー":
            # あんな is a word of its own, アンナ is the name.
            return stop if ("\u30a1" <= text[at] <= "\u30ff") == ("\u30a1" <= name[0] <= "\u30ff") or _apart(text, stop) else -1
    return -1


def _spelt(word: str) -> str:
    """A name in letters, the ways of writing one sound made the same."""
    s = _fold(word).replace("ph", "f").replace("ck", "k").replace("h", "")
    s = s.translate(str.maketrans("cqyzw", "kkisv"))
    return re.sub(r"(.)\1+", r"\1", s)


def _fold(word: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", word.casefold()) if not unicodedata.combining(c))


def _close(a: str, b: str) -> bool:
    """The same, or one letter off in a name long enough for that to be safe."""
    if a == b:
        return True
    if min(len(a), len(b)) < 5 or abs(len(a) - len(b)) > 1 or a[0] != b[0]:
        return False
    i = next((i for i, (x, y) in enumerate(zip(a, b, strict=False)) if x != y), min(len(a), len(b)))
    return a[i + 1 :] == b[i + 1 :] or a[i + 1 :] == b[i:] or a[i:] == b[i + 1 :]


def _apart(text: str, at: int) -> bool:
    return not text[at : at + 1].isalnum()


def _joins(word: str) -> bool:
    """Chinese and Japanese are written without spaces: the request may follow at once."""
    return _han(word[-1]) or _kana(word[-1])


def _han(c: str) -> bool:
    return "\u3400" <= c <= "\u9fff"


def _kana(c: str) -> bool:
    return "\u3041" <= c <= "\u30ff"


class _Data:
    def __init__(self) -> None:
        self.sound: dict[str, str] = {}
        self.words: set[str] = set()
        self.heard: dict[str, tuple[str, ...]] = {}
        part = ""
        for line in (Path(__file__).parent / "names.txt").read_text("utf-8").splitlines():
            if line.startswith("#"):
                continue
            if line.startswith("["):
                part = line
                continue
            first, *rest = line.split(" ")
            if part == "[sounds]":
                self.sound.update(dict.fromkeys(rest[0], first))
            elif part == "[words]":
                self.words.update(first + c for c in rest[0])
            elif part == "[words3]":
                self.words.update((first, *rest))
            else:
                self.heard[first] = tuple(rest)


@cache
def _data() -> _Data:
    return _Data()
