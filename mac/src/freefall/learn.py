"""Learning mode (local change, the same words and prompts as the phone's Learner.kt).

"米洛，学习模式，我教你发日报": the user does it once, with the app reporting every click, key shortcut and field
(`learn.saw`) and the brain keeping the screenshot from just before each click. What the user says meanwhile is
the explanation. At "教完了" the session's own model writes it down as a lesson (lessons.py) and the rest is dropped:
nothing seen or heard here is stored anywhere else.

Afterwards "不对，第三步……" corrects the lesson, and a task that only worked out because the user corrected it
leaves one behind too.
"""

from __future__ import annotations

import asyncio
import re
import time
from dataclasses import dataclass, field
from io import BytesIO

from . import names
from .audio.utterance import is_stop
from .commands import quote
from .lessons import Lesson, LessonStore, apps_of, heads, holds_secret, parse, steps, title
from .orders import orders
from .types import Frame, Message
from .words import code, language, say

IDLE_S = 180  # nothing done or said for this long ends it
LONGEST_S = 1200
FIX_S = 90  # how long after learning (or a task) a correction counts
SAME_S = 1.5
MAX_LINES = 400
MAX_KEPT = 80
MAX_SHOTS = 20
MAX_EDGE = 1000
WRITE_TOKENS = 8000
WRITE_S = 300
# Everybody passes through these: a lesson does not belong to them (it would come up in every task).
PASSED = {
    "com.apple.finder",
    "com.apple.Spotlight",
    "com.apple.dock",
    "com.apple.controlcenter",
    "com.apple.notificationcenterui",
}
KINDS = {"click": "点{0}", "double": "双击{0}", "right": "右键点{0}", "drag": "拖到{0}"}

_BEGIN = re.compile(
    r"^(?:来|现在|那|你|请|我们|咱们|先)*(?:(?:打开|开启|开始|进入|启动|开)?一?下?(?:学习|教学)模式|我(?:来|要|想)?教你"
    r"|看(?:着|好)?我(?:怎么|做|操作|弄|玩|点)|跟(?:着)?我学)"
)
_TOPIC = re.compile(
    r"^(?:你|一下|一遍|一次|怎么|如何|做|操作|弄|吧|啊|了|，|,|。|：|:|我(?:来|要|想)?教你|\s)+|(?:吧|啊|了|。|\s)+$"
)
_END = re.compile(
    r"^(?:好了?|行了?|嗯|那|我)*[，,\s]*(?:教完|学完|做完|弄完|演示完|示范完|操作完|搞定)(?:了|啦|吧)*$"
    r"|^(?:结束|退出|关闭|关掉|停止|完成)(?:学习|教学)(?:模式)?(?:了|吧)*$"
    r"|^(?:你)?(?:学会|记住|看懂|看明白)了?(?:吗|没|没有|吧)*$|^就(?:是)?(?:这样|这么做)(?:了|的|吧)*$"
)
_DROP = re.compile(r"^(?:那|还是)?(?:算了|取消|取消学习|不教|不学|别学|别记|不用学|不用记)(?:了|吧|啦)*$")
_FIX = re.compile(r"^(?:不对|错了|不是|改|你?漏|还有|还要|少了|多了|应该|最后|开头|中间|注意|记得|第.{1,3}步)")
_NAME = re.compile(r"^\W*(?:(?:[小晓筱肖孝萧笑][飞菲非妃霏飛啡]|[米迷蜜密弥咪觅][洛罗萝落络骆咯裸羅蘿絡駱]|milo|mylo)\W*){1,3}")
_SECRET_FIELD = re.compile(r"密码|口令|验证码|安全码|卡号|身份证|password|passcode|cvc|cvv", re.IGNORECASE)


def _plain(text: str) -> str:
    text = _NAME.sub("", text.strip())
    if o := orders():
        text = o.name.sub("", text)
    text = text[max(names.end(text), 0) :]
    return text.strip(" \t\n，,。.！!？?~～¡¿")


def begins(text: str) -> str | None:
    """What is going to be taught, "" when that was not said, None when this is no request to learn."""
    text = _plain(text)
    if m := _BEGIN.match(text):
        return _TOPIC.sub("", text[m.end() :]).strip()
    if (o := orders()) and (m := o.begin.match(text)):
        # Japanese and Korean name the topic before the verb: the pattern's own group.
        return o.edges.sub("", (m.lastindex and m[1]) or text[m.end() :]).strip()
    return None


def _is(text: str, zh: re.Pattern[str], other: str) -> bool:
    text = _plain(text)
    return bool(zh.match(text) or ((o := orders()) and getattr(o, other).match(text)))


def ends(text: str) -> bool:
    return _is(text, _END, "end")


def drops(text: str) -> bool:
    return _is(text, _DROP, "drop")


def fixes(text: str) -> bool:
    return _is(text, _FIX, "fix")


_FORM = """按下面的格式写，别的都不要写：
名字：八个字以内，这件事叫什么
别的说法：用户平时可能怎么叫这件事，三到六个短词，用、隔开；只写专指这件事的，不写“打开某某应用”这类笼统的
步骤：
1. 在哪个应用的哪个画面，点什么（写按钮上的字；没有字就写长什么样、在画面哪一块），点完会看到什么
2. ……
做完的样子：看到什么就算办成了
注意：用户口头交代的规矩、什么情况要停下来问；没有就写“无”

规矩：
- 只写看到的和用户说的；没看清的地方写“看图找”，不要编。
- 固定要点的、要按的、要选的照这次做的原样写清楚（按哪个数字、选哪一项、发到哪个群）。只有明摆着每次都不一样的（今天的日期、要发的正文、要搜的词）才写成【日期】这样；拿不准就照这次的写。
- 不写坐标，也不写窗口当时在屏幕哪里、后面露出什么。
- 误点、来回试错、跟这件事无关的步骤去掉。能用快捷键的写上快捷键。
- 付款、密码、验证码、转账这类步骤写成“停下来，让用户自己来”。"""

WRITER = f"""你是电脑助理“米洛”。用户刚刚在电脑上亲手做了一遍，要你学会，以后你自己照着做。下面是按先后记下的动作、用户边做边说的话和截图，截图上的红圈是用户点的地方。
用户说的话是语音识别出来的，可能有同音错字，也可能混进旁人的话，挑有用的听。
{_FORM}
如果根本看不出在做什么，只回答：没看懂"""

FIXER = f"""你是电脑助理“米洛”。下面是你记下的一份做法，和用户刚说的更正。照用户说的改好，没提到的原样留着。
{_FORM}"""

FROM_RUN = f"""你是电脑助理“米洛”。你刚刚自己做成了一件事，以后还要一遍一遍照着做。下面是任务和你真正做过的动作（按先后）。
把走通的那条路写成做法：拆成清楚的步骤，多余的、试错的、绕路的去掉，每步写上怎么知道这步成了。
{_FORM}
如果动作里看不出是怎么做成的，只回答：不用记"""

FROM_WORK = f"""你是电脑助理“米洛”。你刚做成一件事，中途用户插过话。先判断用户的话里有没有以后还用得上的东西：指出你做错了、说明该点哪个、该找谁、有什么规矩。
只是催促、夸奖、闲聊、问进度，或只改了这一次的内容，就只回答三个字：不用记
有用得上的，才把这件事的正确做法记下来，下次一开始就按用户说的来。
{_FORM}"""



def _form() -> str:
    h = heads()
    return f"""Write in {language()}, in exactly this form and nothing else. Keep the headings as they are:
{h.name}: what this is called, at most six words
{h.also}: three to six short ways the user might call it, separated by commas; only names of exactly this, nothing general such as "open such an app"
{h.steps}:
1. In which app and on which screen, what to click (the words on the button; without words, what it looks like and in which part of the screen), and what appears then
2. ...
{h.done}: what shows that it worked
{h.careful}: rules the user gave, and when to stop and ask; "-" if there are none

Rules:
- Write only what was seen and what the user said; where something was not clear, write "look for it on the screen" and invent nothing.
- What is always clicked, pressed or chosen the same way is written exactly as done this time (which number, which option, which group). Only what plainly differs each time (today's date, the text to send, the word to search) becomes 【date】 and the like; when unsure, write it as done this time.
- No coordinates, and nothing about where the window happened to be or what showed behind it.
- Leave out slips, trial and error, and steps that have nothing to do with it. Give the keyboard shortcut where there is one.
- Payments, passwords, verification codes and transfers become "stop and let the user do it"."""


def writer() -> str:
    if code() == "zh":
        return WRITER
    return f"""You are "Milo", a computer assistant. The user has just done something on the computer by hand and wants you to learn it, so that you can do it yourself next time. Below are the actions in order, what the user said meanwhile, and screenshots; the red ring in a screenshot is where the user clicked.
What the user said comes from speech recognition: it may have wrong words, or words of other people in the room. Use what makes sense.
{_form()}
If it cannot be told at all what was being done, answer only: UNCLEAR"""


def fixer() -> str:
    if code() == "zh":
        return FIXER
    return f"""You are "Milo", a computer assistant. Below are the notes you took and the correction the user has just given. Change what the user says and leave everything else as it is.
{_form()}"""


def from_work() -> str:
    if code() == "zh":
        return FROM_WORK
    return f"""You are "Milo", a computer assistant. You have just finished something, and the user spoke up while you were at it. First judge whether anything the user said will be useful later: that you did something wrong, which button to press, whom to look for, a rule to follow.
If it was only hurrying, praise, chat, asking how far you are, or a change to this one time, answer only: NOTHING
Otherwise write down the right way to do it, so that next time it goes the way the user said from the start.
{_form()}"""


def from_run() -> str:
    if code() == "zh":
        return FROM_RUN
    return f"""You are "Milo", a computer assistant. You have just done something by yourself that you will do again and again. Below are the task and what you really did, in order.
Write down the way that worked: clear steps, without slips, trial and error and detours, each with how to tell that it worked.
{_form()}
If what you did does not show how it worked, answer only: NOTHING"""


@dataclass
class _Line:
    at: float
    text: str
    shot: tuple[Frame, tuple[int, int] | None] | None = None
    bare: bool = False  # what was clicked has no name: only its picture tells
    typed: str = ""  # the field, while the user types in it


@dataclass
class LessonLog:
    """What was done and said, in order."""

    now: object = time.monotonic
    lines: list[_Line] = field(default_factory=list)
    apps: dict[str, str] = field(default_factory=dict)  # bundle id (or name) to name
    app: str = ""
    hands: int = 0  # clicks, keys and typing: with none there is nothing to learn
    last_at: float = 0.0

    def __post_init__(self):
        self.last_at = self.now()

    def add(self, text: str, shot=None, bare=False, typed="") -> None:
        self.last_at = self.now()
        self.lines.append(_Line(self.last_at, text, shot, bare, typed))
        del self.lines[:-MAX_LINES]
        shots = [x for x in self.lines if x.shot]
        if len(shots) > MAX_KEPT:  # too many: drop every other one, the first and the last ones stay
            for x in shots[1::2]:
                x.shot = None

    def said(self, text: str) -> None:
        self.add(say("用户说：{0}", text))

    def saw(self, d: dict, shot=None) -> None:
        """One `learn.saw` from the app."""
        what = d["what"]
        label = " ".join(str(d.get("label") or "").split())[:60]
        name = " ".join(str(d.get("app") or "").split())[:60]
        if name and name != self.app:
            self.app = name
            self.apps.setdefault(str(d.get("bundle") or name)[:200], name)
            self.add(say("到了「{0}」", name))
        last = self.lines[-1] if self.lines else None
        if what in KINDS:
            self.hands += 1
            where = say("红圈的地方") if shot and shot[1] else say("看不出是哪里")
            text = say(KINDS[what], f"「{label}」" if label else where)
            if what == "double" and last and last.shot and self.now() - last.at < SAME_S:
                self.lines.pop()  # its first click
            self.add(text, shot, bare=not label)
        elif what == "scroll":
            if last and last.text == say("滚动"):
                last.at = self.last_at = self.now()
            else:
                self.add(say("滚动"))
        elif what == "key" and label:
            self.hands += 1
            if not (last and last.text == say("按 {0}", label)):
                self.add(say("按 {0}", label))
        elif what == "type":
            self.typed(label, d.get("text"))

    def typed(self, name: str, text) -> None:
        """The field after a pause in typing: only how it ended up counts."""
        last = self.lines[-1] if self.lines else None
        going_on = last is not None and last.typed == (name or "-")
        if text == "" and going_on:
            return  # sent with return, and empty again
        self.hands += 0 if going_on else 1
        secret = text is None or bool(_SECRET_FIELD.search(name)) or holds_secret(str(text))
        value = say("（没看内容）") if secret else f"「{str(text)[:120]}」"
        line = say("在「{0}」里输入{1}", name, value) if name else say("输入{0}", value)
        if going_on:
            last.text, last.at = line, self.now()
            self.last_at = last.at
        else:
            self.add(line, typed=name or "-")

    def message(self, topic: str, end: Frame | None) -> tuple[str, list[Frame]]:
        shots = [x for x in self.lines if x.shot]
        bare = [x for x in shots if x.bare]
        shown = _spread(bare, MAX_SHOTS - 1)
        shown += _spread([x for x in shots if not x.bare], min(8, MAX_SHOTS - 1 - len(shown)))
        chosen = {id(x) for x in shown}
        images: list[Frame] = []
        out = [say("用户说要教的是：{0}", topic)] if topic else []
        out.append(say("经过（图是动手之前那一刻的画面，红圈是点的地方，对比下一张就知道点完变成什么样）："))
        for x in self.lines:
            if id(x) in chosen:
                images.append(circled(*x.shot))
                out.append("- " + say("{0}（图{1}）", x.text, len(images)))
            else:
                out.append(f"- {x.text}")
        if end is not None:
            images.append(circled(end, None))
            out.append("- " + say("{0}（图{1}）", say("做完时的画面"), len(images)))
        return "\n".join(out), images


def _spread(items: list, n: int) -> list:
    if len(items) <= n:
        return list(items)
    if n <= 0:
        return []
    return [items[i] for i in dict.fromkeys(round(k * (len(items) - 1) / max(1, n - 1)) for k in range(n))]


def circled(frame: Frame, at: tuple[int, int] | None) -> Frame:
    """A smaller copy of the frame with a red ring where the user clicked."""
    from PIL import Image, ImageDraw

    im = Image.open(BytesIO(frame.jpeg)).convert("RGB")
    k = min(1.0, MAX_EDGE / max(im.size))
    x, y = (at[0] * im.width / frame.width * k, at[1] * im.height / frame.height * k) if at else (0, 0)
    if k < 1:
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    if at:
        ImageDraw.Draw(im).ellipse((x - 18, y - 18, x + 18, y + 18), outline=(255, 0, 0), width=4)
    buf = BytesIO()
    im.save(buf, "JPEG", quality=80)
    return Frame(jpeg=buf.getvalue(), width=im.width, height=im.height, t=frame.t)


class Teacher:
    """The learning mode of one session. It is asked first about everything the user says or types."""

    def __init__(self, session, store: LessonStore, clock=time.monotonic):
        self.session = session
        self.store = store
        self.clock = clock
        self.log: LessonLog | None = None
        self.topic = ""
        self.watch: asyncio.Task | None = None
        self.writing: asyncio.Task | None = None
        self.last = None  # the lesson a correction would change, and when it was written
        self.last_at = -FIX_S
        self.work: list[str] = []  # the task, then what the user said to correct it
        self.work_at = -FIX_S

    @property
    def on(self) -> bool:
        return self.log is not None

    async def heard(self, text: str) -> bool:
        """True when these words belong to learning and are not a task."""
        if self.on:
            if drops(text):
                await self.quit(say("好，不学了，刚才看到的都没有留下。"))
            elif ends(text) or is_stop(_plain(text)):
                await self.finish()
            else:
                if begins(text) != "":  # not "学习模式" said once more
                    self.log.said(_plain(text)[:300])
                await self.session.emit("learn.state", state="watching")
            return True
        topic = begins(text)
        if topic is not None:
            await self.begin(topic)
            return True
        if self.last is not None and self.clock() - self.last_at < FIX_S and fixes(text) and not self.busy():
            self.write(fixer(), say("做法：\n{0}\n\n用户的更正：{1}", self.last.text, _plain(text)), [], old=self.last)
            return True
        return False

    def busy(self) -> bool:
        return self.writing is not None and not self.writing.done()

    async def begin(self, topic: str) -> None:
        s = self.session
        if s.turn_busy():
            await s.stop()
        if "learn" not in s.capabilities:
            await s.emit("say", text=say("这个版本的软件还不能看你操作，学不了。"))
            return
        self.log, self.topic = LessonLog(self.clock), topic
        self.watch = asyncio.create_task(self._until_idle())
        await s.emit("learn.state", state="watching")
        await s.emit("say", text=say("好，学{0}，你做一遍，边做边说，做完说“教完了”。", topic) if topic else say("好，你做一遍，边做边说，做完说“教完了”。"))

    async def _until_idle(self) -> None:
        began = self.clock()
        while self.on and self.clock() - self.log.last_at < IDLE_S and self.clock() - began < LONGEST_S:
            await asyncio.sleep(1)
        self.watch = None  # finish() must not cancel the task it runs in
        if self.on:
            await self.finish()

    def saw(self, d: dict) -> None:
        """`learn.saw`: a click keeps the last frame captured before it."""
        if not self.on:
            return
        s = self.session
        shot = None
        if d.get("what") in KINDS and (frame := self._before(d.get("at"))) is not None:
            shot = (frame, s.global_px(d.get("x"), d.get("y"), frame))
        self.log.saw(d, shot)

    def _before(self, at) -> Frame | None:
        """The newest frame from before `at` (client clock): the next one may already show what the click did."""
        s = self.session
        if s.frames_held is not None:
            return None
        frames = s.ring.latest(s.cfg.ring_size or 1)
        if isinstance(at, (int, float)):
            taken = [f for f in frames if f.meta.get("captured", f.meta.get("client_ts", 0)) <= at]
            frames = taken or frames[:1]
        return frames[-1] if frames else None

    def _look_away(self) -> None:
        if self.watch is not None:
            self.watch.cancel()
            self.watch = None
        self.log = None

    async def quit(self, say: str) -> None:
        self._look_away()
        await self.session.emit("learn.state", state="off")
        await self.session.emit("say", text=say)

    async def finish(self) -> None:
        log, topic, s = self.log, self.topic, self.session
        if log is None:
            return
        if not log.hands:
            await self.quit(say("没看到你动手，这次没学。"))
            return
        end = None if s.frames_held is not None else s.ring.newest()
        self._look_away()
        await s.emit("learn.state", state="writing")
        await s.emit("say", text=say("看完了，我记一下。"))
        text, images = await asyncio.to_thread(log.message, topic, end)
        apps = [name for bundle, name in log.apps.items() if bundle not in PASSED] or list(log.apps.values())
        self.write(writer(), text, images, apps, called=topic)

    # ------------------------------------------------------------- corrections while working
    def task_began(self, text: str) -> None:
        """A request that corrects the one before belongs to the same piece of work."""
        if self.work and self.clock() - self.work_at < FIX_S and fixes(text):
            self.work.append(_plain(text))
        else:
            self.work = [_plain(text)]
        self.work_at = self.clock()
        self.last = None  # from here on "不对" is about the task

    def task_ended(self, done: bool, did: list[str], apps: list[str]) -> None:
        self.work_at = self.clock()
        if not done or len(self.work) < 2 or self.on or self.busy():
            return
        first, said = self.work[0], self.work[1:]
        self.work = []
        told = say("任务：{0}\n用户后来说：{1}\n你最后这样做成的：\n{2}", first, "；".join(said), "\n".join(did[-30:]))
        self.write(from_work(), told[:6000], [], apps=apps, quiet=True)

    # ------------------------------------------------------------- writing it down
    def write(self, how: str, text: str, images: list[Frame], apps=(), old=None, quiet=False, called="") -> None:
        self.writing = asyncio.create_task(self._write(how, text, images, apps, old, quiet, called))

    async def _write(self, how, text, images, apps, old, quiet, called) -> None:
        s = self.session
        kept = None
        problem = say("没看懂这是在做什么，没记下来。换个说法再教一遍？")
        try:
            if not quiet:
                await s.emit("learn.state", state="writing")
            kept = await self._note(how, text, images, apps, old, called)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            problem = say("模型没有回应，这次没记下来。")
            print(f"learning mode: {type(exc).__name__}", flush=True)  # never what was seen or heard
        if quiet:
            return
        if not self.on:
            await s.emit("learn.state", state="off")
        if kept is not None:
            self.last, self.last_at = kept, self.clock()
        if kept is None:
            await s.emit("say", text=problem)
        elif old is not None:
            await s.emit("say", text=say("改好了，{0}，一共{1}步。", title(kept.text), steps(kept.text)))
        else:
            await s.emit("say", text=say("学会了，{0}，一共{1}步。哪里不对现在告诉我。", title(kept.text), steps(kept.text)))

    async def _note(self, how, text, images, apps, old, called) -> Lesson | None:
        async with asyncio.timeout(WRITE_S):
            answer = await self.ask(how, text, images)
        if lesson := parse(answer, apps or (apps_of(old.text) if old else ()), called):
            return await asyncio.to_thread(self.store.keep, lesson, old)
        return None

    async def from_run(self, task: str, did: list[str], apps=(), called: str = "", steps=(), answer: str = "") -> Lesson | None:
        """The way something just worked, kept as a lesson (automations.py). None when there is nothing to keep.
        `steps` were the plan, `answer` is what was said at the end: they often name the place a bare "press button" does not."""
        if not did or self.on or self.busy():
            return None
        task = "\n".join([task, *(f"{n}. {x}" for n, x in enumerate(steps, 1))])
        told = say("任务：{0}\n你做过的动作：\n{1}", task, "\n".join([*did[-60:], *([f"say {quote(answer[:600])}"] if answer else [])]))
        self.writing = asyncio.create_task(self._note(from_run(), told[:9000], [], apps, None, called))
        try:
            return await asyncio.shield(self.writing)
        except Exception as exc:
            print(f"keeping a method: {type(exc).__name__}", flush=True)  # never what was done
            return None

    async def ask(self, how: str, text: str, images: list[Frame]) -> str:
        """The session's own model, with a plain question instead of a turn of a task."""
        from .providers import get_provider
        from .providers.base import Delta

        cfg = self.session.cfg
        provider = get_provider(cfg.provider, cfg)
        out, attempt = "", 0
        async for d in provider.stream(
            [Message("system", how), Message("user", text)],
            images=images,
            max_tokens=max(cfg.max_tokens, WRITE_TOKENS),
        ):
            if isinstance(d, Delta) and d.attempt != attempt:
                out, attempt = "", d.attempt
            out += d
        return out

    async def close(self) -> None:
        self.log = None
        for task in (self.watch, self.writing):
            if task is not None and not task.done():
                task.cancel()
                await asyncio.gather(task, return_exceptions=True)
