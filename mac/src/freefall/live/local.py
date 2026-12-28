"""Hands-free voice without a cloud model (local change).

Live streams the microphone to a cloud model, so it is refused while speech
stays on the user's own machines. This is Live for that setup: the microphone
stays open, an energy VAD cuts it into utterances, the configured local
speech-to-text writes each one down, and only what starts with the assistant's name
becomes a request, planned by the session's own model through the same path,
modes and safety gate as push to talk.

What is not addressed to Freefall is dropped at once: never planned, stored or
logged. A bare stop word stops a running task without the wake word.
"""

from __future__ import annotations

import asyncio
import re
import time

from .. import names
from ..audio.utterance import clean_transcript, heard_speech, is_stop
from ..audio.vad import EnergyVAD
from ..orders import orders
from ..words import say

HANDS_FREE_HINT = (
    "The user is talking to you hands-free and is not looking at the screen. Answer out loud: put the answer itself "
    "in say lines, as a few plain spoken sentences in the user's language (no markdown, links or symbols), then done. "
    "This replaces the answer card: write one only when the user asks for text, and never tell them to read the screen."
)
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

    def __init__(self, session, clock=time.monotonic, pause_s: float = PAUSE_S):
        self.session = session
        self.clock = clock
        self.vad = EnergyVAD(rate=RATE, hangover_ms=600)
        self.waiting: asyncio.Queue[bytes] = asyncio.Queue(maxsize=3)
        self.awake_until = 0.0
        self.pause_s = pause_s
        self.speaking = asyncio.Event()  # an utterance is open right now
        self.worker = asyncio.create_task(self._work())

    def feed(self, pcm: bytes) -> None:
        for ev in self.vad.feed(pcm, emit_speech=False):
            if ev.kind == "start":
                self.speaking.set()
            elif ev.kind == "end":
                self.speaking.clear()
                if self.waiting.full():
                    self.waiting.get_nowait()  # the newest words matter most
                self.waiting.put_nowait(ev.pcm)

    async def _work(self) -> None:
        failed = False
        while True:
            pcm = await self.waiting.get()
            try:
                await self.hear(pcm)
                failed = False
            except asyncio.CancelledError:
                raise
            except Exception as exc:  # keep listening; say it once
                if not failed:
                    failed = True
                    await self.session.emit("error", code="audio", message="Voice failed. Still listening.")
                    print(f"hands-free voice: {type(exc).__name__}", flush=True)

    async def hear(self, pcm: bytes) -> None:
        s = self.session
        text = await self.words(pcm)
        if s.teach.on:  # everything said while the user shows how is the explanation, no wake word needed
            if text := clean_transcript(text):
                await s.teach.heard(text)
            return
        kind, request = addressed(text, awake=self.clock() < self.awake_until)
        if not kind:
            return
        if kind == "wake":
            self.awake_until = self.clock() + WAKE_WINDOW_S
            if not self.speaking.is_set():  # already going on: do not talk over the user
                await s.emit("say", text=say("在"))
            return
        self.awake_until = 0.0
        if kind == "request":
            kind, request = await self.whole(request)
        if kind == "stop":
            if s.turn_busy():
                await s.stop()
            return
        if s.turn_busy():  # a new request replaces the running one
            await s.stop()
        await s.listen(b"", transcript=request)

    async def words(self, pcm: bytes) -> str:
        if len(pcm) < MIN_SPEECH_S * RATE * 2 or not heard_speech(pcm, RATE):
            return ""
        return await self.session.transcribe(pcm)

    async def whole(self, request: str) -> tuple[str, str]:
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
            kind, more = addressed(await self.words(await self.waiting.get()), awake=True)
            if kind == "stop":
                return "stop", ""
            if kind != "request":
                break
            parts.append(more)
        return "request", "，".join([p.rstrip("，,。.") for p in parts[:-1]] + parts[-1:])

    async def close(self) -> None:
        self.worker.cancel()
        await asyncio.gather(self.worker, return_exceptions=True)
