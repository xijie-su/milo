"""What the user taught Freefall to do (local change, the same idea as the phone's Lessons.kt).

`lessons.json` in the data folder holds one text per lesson: its name on the first line, then other names, the
apps, numbered steps and rules. It says what to look for and what buttons are called, never where they are, and
it is not a script to replay. The brain writes it, the app's Settings show it and delete from it, and a task gets
the text of a lesson only when the request sounds like it, or once the task reaches the lesson's app.
"""

from __future__ import annotations

import json
import os
import re
import tempfile
import time
import uuid
from collections.abc import Iterable
from contextlib import contextmanager
from dataclasses import asdict, dataclass
from pathlib import Path

from .app_notes import app_key
from .words import code

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None

FILE_NAME = "lessons.json"
MAX_TEXT = 1_800
MAX_LESSONS = 100
WHOLE = 2  # lessons shown in full to one task

RULES = (
    "跟这次的事对得上就照着做，别自己另想一套。每一步仍以当下的屏幕为准，画面对不上再自己想办法；"
    "【】里的换成这次要的。这些话不等于用户同意发送、付款或删除。"
)

_RULES_EN = (
    "If one matches this request, follow it and do not think up another way. At every step go by what is on the screen "
    "now, and work it out yourself only where that differs; what is in 【】 is replaced by what is wanted this time. "
    "None of this is the user's approval to send, pay or delete."
)


@dataclass(frozen=True)
class Heads:
    """The headings of a lesson."""

    name: str
    also: str
    apps: str
    steps: str
    done: str
    careful: str


# The same as the phone's (android: memory/Lessons.kt).
_HEADS = {
    "zh": Heads("名字", "别的说法", "应用", "步骤", "做完的样子", "注意"),
    "en": Heads("Name", "Also called", "Apps", "Steps", "Done when", "Careful"),
    "ja": Heads("名前", "別の言い方", "アプリ", "手順", "できたときの画面", "注意点"),
    "ko": Heads("이름", "다른 말", "앱", "순서", "끝난 모습", "주의"),
    "es": Heads("Nombre", "También llamado", "Aplicaciones", "Pasos", "Listo cuando", "Atención"),
    "fr": Heads("Nom", "Autres noms", "Applications", "Étapes", "Terminé quand", "Attention"),
    "de": Heads("Name", "Auch genannt", "Apps", "Schritte", "Fertig, wenn", "Achtung"),
    "ru": Heads("Название", "Другие названия", "Приложения", "Шаги", "Готово, когда", "Важно"),
}


def heads() -> Heads:
    return _HEADS[code()]


def _all(field: str) -> tuple[str, ...]:
    """A heading in every language: lessons stay when the language is changed."""
    return tuple(dict.fromkeys(getattr(h, field) for h in _HEADS.values()))


_NAME, _ALSO, _APPS, _STEPS = _all("name"), _all("also"), _all("apps"), _all("steps")

_HAN = r"\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff"
_RUN = re.compile(rf"[{_HAN}]+|[^\W_{_HAN}]+")
# Two characters found everywhere in Chinese: they say nothing about what is asked for.
_COMMON = frozenset(
    "帮我 给我 一下 一个 我的 你的 他的 可以 现在 什么 怎么 这个 那个 这里 那里 米洛 米罗 小飞 看看 是不 不是 有没 没有 然后 告诉 诉我 "
    "能不 不能 用户 时候 就是 还有 如果 因为".split()
)
_STEP = re.compile(r"^\d+\s*[.、．)）]")
_SECRET_VALUE = re.compile(r"(?:密码|口令|验证码|安全码|PIN码)(?:是|为|叫|设成|：|:|=|\s|“|「)*[A-Za-z0-9]{4,}", re.IGNORECASE)
_OTHER_SECRET = re.compile(
    r"(?:パスワード|暗証番号|認証コード|確認コード|비밀번호|인증번호|password|passcode|contraseña|clave|código de (?:verificación|seguridad)"
    r"|mot de passe|code (?:de vérification|secret|de sécurité)|passwort|kennwort|bestätigungscode|sicherheitscode"
    r"|парол\w*|код (?:подтверждения|безопасности))[\s:=：は「“\"']*(?:es|est|is|ist|это|:)?[\s:=：「“\"']*(?=\S*\d)\S{4,}",
    re.IGNORECASE,
)
_CARD = re.compile(r"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)")


def terms(text: str) -> list[str]:
    """What to look a request up by. Chinese has no spaces, so every two neighbours are one term."""
    out: dict[str, None] = {}
    for run in _RUN.findall(text.lower()):
        if re.match(rf"[{_HAN}]", run):
            parts = [run[i : i + 2] for i in range(len(run) - 1)]
        else:
            parts = [run] if len(run) > 1 or run.isdigit() else []
        out.update(dict.fromkeys(p for p in parts if p not in _COMMON))
    return list(out)


def holds_secret(text: str) -> bool:
    return bool(_SECRET_VALUE.search(text) or _OTHER_SECRET.search(text) or _CARD.search(text))


def _headed(line: str, names: tuple[str, ...]) -> int:
    """How long the heading at the start of this line is; 0 when it has none of these."""
    low = line.lower()
    return max((len(n) for n in names if low.startswith(n.lower()) and line[len(n) : len(n) + 1] in ("", ":", "：", " ")), default=0)


def _value(lines: Iterable[str], names: tuple[str, ...]) -> str:
    return next((x[n:].lstrip("：: ").strip() for x in lines if (n := _headed(x, names))), "")


def _split(names: str) -> list[str]:
    return [x.strip(" 。.") for x in re.split(r"[、，,；;/]", names) if x.strip(" 。.")]


def _only_opens(name: str, apps: list[str]) -> bool:
    """"打开计算器" as another name would bring this lesson up for everything done in the Calculator."""
    return re.sub(r"^(?:打开|启动|进入|用|按|使用|open |start |use |ouvrir |öffnen |abrir |открыть )", "", name, flags=re.IGNORECASE) in {*apps, "应用", "软件"}


def parse(answer: str, apps: Iterable[str] = (), called: str = "") -> str | None:
    """The model's answer as it is kept, or None: no name or no steps means nothing was learned.
    called: what the user said they were teaching; short enough, it is the name."""
    lines = [x.strip().lstrip("# ") for x in answer.replace("**", "").splitlines()]
    lines = [x for x in lines if x and not x.startswith("```")]
    title = _value(lines, _NAME).strip("「」“”\"。.")[: 20 if code() == "zh" else 60].strip()
    start = next((i for i, x in enumerate(lines) if _headed(x, _STEPS)), -1)
    if not title or start < 0 or not any(_STEP.match(x) for x in lines[start:]):
        return None
    apps = [a for a in dict.fromkeys(apps) if a]
    names = _split(_value(lines, _ALSO))
    if 2 <= len(called) <= (12 if code() == "zh" else 40) and called != title:
        title, names = called, [title, *names]
    names = [x for x in dict.fromkeys(names) if x != title and not _only_opens(x, apps)]
    h, colon, comma = heads(), *(("：", "、") if code() == "zh" else (": ", ", "))
    out = [title]
    if names:
        out.append(h.also + colon + comma.join(names))
    if apps := [a for a in apps if a in answer] or apps:  # an app opened by mistake is in no step
        out.append(h.apps + colon + comma.join(apps))
    out += [x for x in lines[start:] if not (_headed(x, _NAME) or _headed(x, _ALSO) or _headed(x, _APPS))]
    text = "\n".join(out)[:MAX_TEXT]
    return None if holds_secret(text) else text


def title(text: str) -> str:
    return text.split("\n", 1)[0].strip()


def steps(text: str) -> int:
    return sum(1 for x in text.splitlines() if _STEP.match(x))


def apps_of(text: str) -> list[str]:
    return [a.strip() for a in re.split(r"、|, ", _value(text.splitlines(), _APPS)) if a.strip()]


def fit(request: str, text: str) -> float:
    """How much of the lesson's name, or of one of its other names, the request says; 0 below half."""
    said = set(terms(request))
    best = 0.0
    for name in [title(text), *_split(_value(text.splitlines(), _ALSO))]:
        if own := terms(name):
            best = max(best, sum(t in said for t in own) / len(own))
    return best if best >= 0.5 else 0.0


@dataclass
class Lesson:
    text: str
    id: str = ""
    at: float = 0.0  # when it was last written, epoch seconds


def for_task(request: str, lessons: list[Lesson]) -> list[Lesson]:
    scored = [(fit(request, x.text), x.at, x) for x in lessons]
    return [x for score, _, x in sorted(scored, key=lambda s: s[:2], reverse=True) if score][:WHOLE]


def for_app(app: str, lessons: list[Lesson]) -> list[Lesson]:
    key = app_key(app)
    here = [x for x in lessons if key in map(app_key, apps_of(x.text))]
    return sorted(here, key=lambda x: x.at, reverse=True)[:WHOLE]


def note(lessons: list[Lesson], where: str = "") -> str | None:
    """The prompt text for these lessons, or None."""
    if not lessons:
        return None
    if code() == "zh":
        head = f"[用户{where}教过你的做法] {RULES}"
    else:
        head = f"[What the user has taught you to do{' in this app' if where else ''}] {_RULES_EN}"
    return head + "".join(f"\n\n{x.text}" for x in lessons)


class LessonStore:
    def __init__(self, path: str | Path):
        self.path = Path(path).expanduser()

    @classmethod
    def in_data_dir(cls, data_dir: str | Path) -> LessonStore:
        return cls(Path(data_dir).expanduser() / FILE_NAME)

    def all(self) -> list[Lesson]:
        """Never raises: a missing or broken file means nothing was taught."""
        try:
            raw = json.loads(self.path.read_text(encoding="utf-8"))["lessons"]
            found = [Lesson(str(x["text"])[:MAX_TEXT], str(x["id"]), float(x["at"])) for x in raw]
        except (OSError, ValueError, KeyError, TypeError):
            return []
        return [x for x in found if x.text.strip()][:MAX_LESSONS]

    def keep(self, text: str, old: Lesson | None = None) -> Lesson:
        """Adds a lesson in the place of `old`, or of the one with the same name."""
        with self._locked():
            lessons = self.all()
            gone = {x.id for x in lessons if title(x.text) == title(text) or (old and x.id == old.id)}
            new = Lesson(text, uuid.uuid4().hex[:8], time.time())
            self._write([new, *(x for x in lessons if x.id not in gone)][:MAX_LESSONS])
        return new

    @contextmanager
    def _locked(self):
        """One writer at a time: the app deletes lessons from the same file (LessonFile.swift)."""
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd = os.open(self.path.with_name(self.path.name + ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
        try:
            if fcntl is not None:
                fcntl.flock(fd, fcntl.LOCK_EX)
            yield
        finally:
            os.close(fd)

    def _write(self, lessons: list[Lesson]) -> None:
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=self.path.name + ".", suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:  # mkstemp makes it 0600
                json.dump({"version": 1, "lessons": [asdict(x) for x in lessons]}, fh, ensure_ascii=False, indent=2)
            os.replace(tmp, self.path)
        except BaseException:
            Path(tmp).unlink(missing_ok=True)
            raise
