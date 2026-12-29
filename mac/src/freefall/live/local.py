"""Hands-free voice without a cloud model (local change).

Live streams the microphone to a cloud model, so it is refused while speech
stays on the user's own machines. This is Live for that setup: the microphone
stays open, an energy VAD cuts it into utterances, the configured local
speech-to-text writes each one down, and only what starts with the assistant's name
becomes a request, planned by the session's own model through the same path,
modes and safety gate as push to talk.

What is not addressed to Freefall is dropped at once: never planned, stored or
logged. A bare stop word stops a running task without the wake word.

Settings can let a conversation go on ("stay" seconds in ears.json, 0: off): once called by name, the assistant
listens on for that long after each answer, and what the same person says (audio/speaker.py) needs no name.
The seconds count only while the microphone is open, so its own spoken answer does not use them up.
"""

from __future__ import annotations

import asyncio
import json
import re
from pathlib import Path

from .. import names
from ..audio import speaker
from ..audio.utterance import clean_transcript, heard_speech, is_stop
from ..audio.vad import EnergyVAD
from ..orders import orders
from ..words import say

HANDS_FREE_HINT = (
    "The user is talking to you hands-free and is not looking at the screen. Answer out loud: put the answer itself "
    "in say lines, as a few plain spoken sentences in the user's language (no markdown, links or symbols), then done. "
    "This replaces the answer card: write one only when the user asks for text, and never tell them to read the screen."
)
UNNAMED_HINT = (
    "The user did not say your name this time: you are in the middle of a conversation with them, so take these words as going on with it. "
    "Only if they are plainly meant for somebody else in the room, do nothing at all and say nothing: write just done."
)
FILE_NAME = "ears.json"
STAY_MAX_S = 600
RATE = 24_000  # what the client sends
MIN_SPEECH_S = 0.3
PAUSE_S = 0.8  # a request goes on if speech resumes this soon after the VAD closed it
MAX_PARTS = 5
WAKE_WINDOW_S = 8.0  # after the wake word alone, the next utterance needs none
# "米洛" (or its first name, "小飞"), with the characters speech-to-text writes
# for the same sounds (米罗, 蜜洛), once or twice,
# after an optional "嘿". Only at the start of an utterance. Not 消费, 小费,
# 迷路 or 米诺: those are everyday words.
WAKE = re.compile(
    r"^\W*(?:(?:嗯|嘿|黑|嗨|喂|哎|诶|欸|你好|hey|hi)\W*)?"
    r"(?:(?:[小晓筱肖孝萧笑][飞菲非妃霏飛啡]|[米迷蜜密弥咪觅][洛罗萝落络骆咯裸羅蘿絡駱]|milo|mylo)\W*){1,3}",
    re.IGNORECASE,
)


# "That is all": the conversation is over, the name is needed again.
REST = re.compile(
    r"^\W*(?:(?:好了?|行了?|嗯|ok|okay|thanks|thank you|谢谢)\W*)?(?:没(?:有)?(?:别的)?事(?:儿)?了|没有了|不用了|不聊了|先这样吧?|就这样吧?|你?(?:去)?(?:歇着|歇会儿|休息)(?:吧|去吧)|退下吧?"
    r"|that(?:'|’)?s (?:all|it)|never ?mind|go to sleep|bye(?: bye)?|goodbye)\W*$",
    re.IGNORECASE,
)
# Sounds people make while they think.
HUM = re.compile(r"^(?:[嗯啊哦呃唉哈嘿呵诶哎噢喔\W]+|(?:\W*(?:um+|uh+|hm+|oh|ah|huh)\W*)+)$", re.IGNORECASE)


def going_on(data_dir: str | Path | None) -> tuple[float, bool]:
    """(how many seconds to listen on, only to the same voice), from the settings."""
    try:
        d = json.loads((Path(data_dir).expanduser() / FILE_NAME).read_text("utf-8")) if data_dir else {}
        return min(STAY_MAX_S, max(0.0, float(d.get("stay") or 0))), d.get("same_voice") is not False
    except (OSError, ValueError, TypeError, AttributeError):
        return 0.0, True


def addressed(text: str, awake: bool = False) -> tuple[str, str]:
    """(kind, request): "request", "wake" (the wake word alone), "stop", or "" (not for us)."""
    text = clean_transcript(text)
    if not text:
        return "", ""
    called = WAKE.match(text) or ((o := orders()) and o.name.match(text)) or None
    begins = called.end() if called else names.end(text)  # "米洛", or the name it has now
    rest = text[max(begins, 0) :].strip()
    if is_stop(rest):
        return "stop", ""
    if begins >= 0:
        return ("request", rest) if clean_transcript(rest) else ("wake", "")
    return ("request", rest) if awake else ("", "")


class LocalEars:
    name = "local:voice"
    max_fps = 1.0

    def __init__(self, session, pause_s: float = PAUSE_S):
        self.session = session
        self.vad = EnergyVAD(rate=RATE, hangover_ms=600)
        self.waiting: asyncio.Queue[tuple[bytes, bool]] = asyncio.Queue(maxsize=3)  # an utterance, and whether it needs no name
        self.left = 0.0  # seconds of open microphone in which none is needed
        self.free = False  # so when the open utterance began
        self.told = False
        self.voice = speaker.Voice()
        self.unnamed = False  # the last request came without the name
        self.pause_s = pause_s
        self.speaking = asyncio.Event()  # an utterance is open right now
        self.hearing = False  # one is being worked out
        self.tellers: set[asyncio.Task] = set()
        self.worker = asyncio.create_task(self._work())

    def feed(self, pcm: bytes) -> None:
        for ev in self.vad.feed(pcm, emit_speech=False):
            if ev.kind == "start":
                self.free = self.awake()
                self.speaking.set()
            elif ev.kind == "end":
                self.speaking.clear()
                if self.waiting.full():
                    self.waiting.get_nowait()  # the newest words matter most
                self.waiting.put_nowait((ev.pcm, self.free))
        if self.left > 0 and not (self.speaking.is_set() or self.hearing or self.session.turn_busy()) and self.waiting.empty():
            self.left -= len(pcm) / 2 / RATE
            self.tell(self.left > 0)

    def awake(self) -> bool:
        return self.left > 0 and not self.session.turn_busy()

    def open(self) -> None:
        """Called by name, or answered: no name is needed for a while."""
        stay = going_on(self.data_dir())[0]
        self.left = max(stay, WAKE_WINDOW_S)

    def data_dir(self) -> str | None:
        return getattr(getattr(self.session, "cfg", None), "data_dir", None)

    def tell(self, attentive: bool) -> None:
        """Lets the app show whether the name is needed."""
        if attentive == self.told or attentive and not going_on(self.data_dir())[0]:
            return
        self.told = attentive
        t = asyncio.create_task(self.session.emit("live.state", on=True, provider=self.name, fps=self.max_fps, audio_rate=RATE, attentive=attentive))
        self.tellers.add(t)
        t.add_done_callback(self.tellers.discard)

    async def _work(self) -> None:
        failed = False
        while True:
            pcm, free = await self.waiting.get()
            self.hearing = True
            try:
                await self.hear(pcm, free)
                failed = False
            except asyncio.CancelledError:
                raise
            except Exception as exc:  # keep listening; say it once
                if not failed:
                    failed = True
                    await self.session.emit("error", code="audio", message="Voice failed. Still listening.")
                    print(f"hands-free voice: {type(exc).__name__}", flush=True)
            finally:
                self.hearing = False

    async def hear(self, pcm: bytes, free: bool | None = None) -> None:
        s = self.session
        text = await self.words(pcm)
        if s.teach.on:  # everything said while the user shows how is the explanation, no wake word needed
            if text := clean_transcript(text):
                await s.teach.heard(text)
            return
        kind, request = addressed(text, awake=self.awake() if free is None else free)
        if not kind:
            return
        stay, same = going_on(self.data_dir())
        named = bool(addressed(text)[0])
        if stay and kind != "stop":
            heard = await asyncio.to_thread(speaker.print_of, pcm, RATE) if same else None
            if not named and (HUM.match(request) or not self.voice.is_same(heard)):
                return
            self.voice.learn(heard, calling=named)
        if kind == "wake":
            self.open()
            if not self.speaking.is_set():  # already going on: do not talk over the user
                await s.emit("say", text=say("在"))
            return
        if stay and kind == "request" and REST.match(request) and not s.turn_busy():
            self.left = 0.0
            self.tell(False)
            await s.emit("say", text=say("好，有事再叫我。"))
            return
        self.left = 0.0
        if kind == "request":
            kind, request = await self.whole(request, stay > 0 and same)
        if kind == "stop":
            if stay:
                self.open()
            if s.turn_busy():
                await s.stop()
            return
        if s.turn_busy():  # a new request replaces the running one
            await s.stop()
        self.unnamed = not named
        if stay:
            self.open()  # counts once the answer is given
        await s.listen(b"", transcript=request)

    async def words(self, pcm: bytes) -> str:
        if len(pcm) < MIN_SPEECH_S * RATE * 2 or not heard_speech(pcm, RATE):
            return ""
        return await self.session.transcribe(pcm)

    async def whole(self, request: str, same: bool = False) -> tuple[str, str]:
        """The request with what was said after a short pause: "open Calculator,
        ... and multiply 7 by 8" is one request, not one and a stray sentence."""
        parts = [request]
        while len(parts) < MAX_PARTS:
            if self.waiting.empty() and not self.speaking.is_set():
                try:
                    async with asyncio.timeout(self.pause_s):
                        await self.speaking.wait()
                except TimeoutError:
                    break
            pcm, _ = await self.waiting.get()
            kind, more = addressed(await self.words(pcm), awake=True)
            if same and kind == "request" and not self.voice.is_same(await asyncio.to_thread(speaker.print_of, pcm, RATE)):
                break  # somebody else in the room
            if kind == "stop":
                return "stop", ""
            if kind != "request":
                break
            parts.append(more)
        return "request", "，".join([p.rstrip("，,。.") for p in parts[:-1]] + parts[-1:])

    async def close(self) -> None:
        self.worker.cancel()
        await asyncio.gather(self.worker, *self.tellers, return_exceptions=True)
