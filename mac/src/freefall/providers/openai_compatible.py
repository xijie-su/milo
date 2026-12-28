"""OpenAI-compatible Chat Completions streaming: Ollama, LM Studio, vLLM, any
server that speaks /v1/chat/completions. OpenRouter subclasses this."""

from __future__ import annotations

import io
import json
import re
from dataclasses import replace
from typing import AsyncIterator, Sequence
from urllib.parse import urlsplit

from PIL import Image

from ..commands import NORM1000, model_space
from ..config import _is_loopback
from ..redact import redact_provider_text
from ._http import sse_json
from .base import Frame, Message, ProviderError, StreamTiming, ToolSpec
from .tool_dialect import (
    DOUBT,
    NUDGE,
    Step,
    check_payload,
    claim_to_check,
    in_calculator,
    is_first_turn,
    is_small_model,
    is_task_turn,
    on_windows,
    read_calls,
    repeats,
    tool_payload,
    wants_tools,
)

OLLAMA_PORT = 11434
# Thinking off on Ollama. /v1/chat/completions reads `reasoning_effort`
# ("none" turns thinking off; GPT-OSS maps it to "low"); the native /api/chat
# reads `think`. Ollama ignores fields it does not know, so both are sent and
# whichever this Ollama version reads takes effect.
OLLAMA_THINK_OFF = {"reasoning_effort": "none", "think": False}


def build_payload(model: str, messages: list[Message], images: Sequence[Frame], max_tokens: int) -> dict:
    out: list[dict] = [{"role": m.role, "content": m.content} for m in messages]
    if images:
        if not out or out[-1]["role"] != "user":
            out.append({"role": "user", "content": ""})
        text = out[-1]["content"]
        parts: list[dict] = [{"type": "image_url", "image_url": {"url": f.data_url()}} for f in images]
        if text:
            parts.append({"type": "text", "text": text})
        out[-1]["content"] = parts
    return {
        "model": model,
        "messages": out,
        "stream": True,
        "max_tokens": max_tokens,
        "temperature": 0.2,
        "stream_options": {"include_usage": True},
    }


# Local change: Qwen4 writes X Y on the 0-1000 grid, but while it thinks it often takes its own grid numbers for
# pixels and converts them once more: on a 1280 px wide screenshot the click then lands 1.28 times too far left.
# On a 1000x1000 picture both are the same number (same 146 questions: 79% -> 97% on the target).
GRID_SIDE = 1000
# The Chinese plans: their models point on the grid as well, and how each says "do not think" (it would delay the first command).
PLANS: dict[str, dict] = {"ark-plan": {"thinking": {"type": "disabled"}}, "bailian-plan": {"enable_thinking": False}}
MAX_SQUEEZE = 2.0  # a longer shape (an ultrawide display) loses too much width: it is sent as it is
_SHOT_SIZE = re.compile(r"(?m)^Screenshot: \d+x\d+ px")


def on_the_grid(messages: list[Message], images: Sequence[Frame]) -> tuple[list[Message], list[Frame]]:
    """The same turn with its one screenshot as a 1000x1000 picture, its size in the text to match.

    The caller's frame stays: a click is still converted with the real size."""
    if len(images) != 1 or not messages:
        return messages, list(images)
    f = images[0]
    if not 1 / MAX_SQUEEZE <= f.width / max(1, f.height) <= MAX_SQUEEZE:
        return messages, [f]
    try:
        with Image.open(io.BytesIO(f.jpeg)) as im:
            small = im.convert("RGB").resize((GRID_SIDE, GRID_SIDE), Image.Resampling.LANCZOS)
    except OSError:
        return messages, [f]
    out = io.BytesIO()
    small.save(out, "JPEG", quality=85)
    last = messages[-1]
    text = _SHOT_SIZE.sub(f"Screenshot: {GRID_SIDE}x{GRID_SIDE} px", last.content)
    return [*messages[:-1], replace(last, content=text)], [
        replace(f, jpeg=out.getvalue(), width=GRID_SIDE, height=GRID_SIDE)
    ]


# Local change: a small model does not think (it fills any limit and hits no better) and its calls are short.
SMALL_MODEL = {"reasoning_effort": "none", "chat_template_kwargs": {"enable_thinking": False}}
SMALL_MAX_TOKENS = 400
# The same calls once more than this and the task stops and tells the user, whatever the screen does:
# pressing = again and again changes the Calculator every time, so the loop's own check sees progress.
MAX_REPEATS = 3
# An answer the screenshot does not show is sent back this often per task; after that it goes out marked.
MAX_DOUBTS = 2
UNCHECKED = {"zh": "（屏幕上没有核对到，请自己确认）", "en": " (not found on the screen: please check it yourself)"}
STUCK = {
    "zh": "同一个动作重复了几次都没有用，我先停下来。",
    "en": "I repeated the same action and it did not help, so I stopped.",
}


class OpenAICompatibleProvider:
    supports_images = True
    supports_audio_in = False
    vendor = "openai-compatible"

    def __init__(
        self,
        model: str,
        api_key: str | None,
        base_url: str,
        vendor: str | None = None,
        think_off: bool = False,
        reasoning_effort: str = "",
    ):
        if vendor:
            self.vendor = vendor
        # Ollama thinking models spend seconds thinking before the first
        # command line; off unless config keeps it on (is_ollama, create).
        self.think_off = think_off
        # Config reasoning_effort, only from create() below: the OpenRouter,
        # DeepSeek and Vercel subclasses build their own and never send it.
        self.reasoning_effort = reasoning_effort.strip()
        self.model = model
        self.name = f"{self.vendor}:{model}"
        self._key = api_key
        self.base_url = base_url
        self.timing = StreamTiming()
        self.coordinate_space = NORM1000 if self.vendor in PLANS else model_space(model)
        # Local change: small models answer with tool calls (tool_dialect.py).
        self.tools_language: str | None = None
        self.small = False
        self.nudge = ""  # what was wrong with the reply before
        self.helpers: list[dict] = []  # more functions for this task, and what is said about them (helpers.py)
        self.connected: frozenset[str] = frozenset()  # those that are connected tools
        self.told = ""
        self.doubts = 0  # answers of this task the screenshot did not show
        self.steps: list[Step] = []  # its replies so far, shown to it again

    def use_tools(self, language: str = "", small: bool = True) -> None:
        """Ask for tool calls and turn them into command lines. small: also no thinking and short replies."""
        self.tools_language = language
        self.small = small
        self.coordinate_space = "norm1000"

    def headers(self) -> dict[str, str]:
        h = {"content-type": "application/json"}
        if self._key:
            h["authorization"] = f"Bearer {self._key}"
        return h

    def payload(self, messages: list[Message], images: Sequence[Frame], max_tokens: int) -> dict:
        if self.vendor in PLANS or self.coordinate_space == "norm1000" and "qwen4" in self.model.lower():
            messages, images = on_the_grid(messages, images)
        p = build_payload(self.model, messages, images, max_tokens)
        if self.think_off:
            p.update(OLLAMA_THINK_OFF)
        elif self.reasoning_effort:
            p["reasoning_effort"] = self.reasoning_effort
        else:
            p.update(PLANS.get(self.vendor, {}))
        if not self.answers_with_tools(messages):
            return p
        if self.small:
            p.update(SMALL_MODEL, max_tokens=min(max_tokens, SMALL_MAX_TOKENS))
        return tool_payload(p, self.tools_language or "", self.steps, self.nudge, self.small, self.helpers, self.told)

    def answers_with_tools(self, messages: list[Message]) -> bool:
        """A turn of a task, for a small model. Guide mode and side questions keep the plain request."""
        return self.tools_language is not None and bool(messages) and is_task_turn(messages[-1].content)

    async def stream(
        self,
        messages: list[Message],
        *,
        images: Sequence[Frame] = (),
        tools: Sequence[ToolSpec] = (),
        max_tokens: int = 800,
    ) -> AsyncIterator[str]:
        if not self.base_url:
            raise ProviderError(f"no base URL for {self.vendor}")
        # Local change: a local Qwen sometimes ends a reply with no command line
        # (thinking filled the token limit) or writes its line as a tool call.
        # A readable click is taken; any other empty reply is asked again.
        tries = 1 + (EMPTY_RETRIES if _local_server(self.base_url) else 0)
        tools_on = self.answers_with_tools(messages)
        if tools_on and is_first_turn(messages[-1].content):
            self.steps, self.nudge, self.doubts = [], "", 0
        for attempt in range(tries):
            self.timing = StreamTiming()
            wrote = False
            said = ""
            calls: dict[int, list[str]] = {}
            payload = self.payload(messages, images, max_tokens)
            if attempt and attempt == tries - 1:
                payload.update(OLLAMA_THINK_OFF)  # it only thought, twice: this time it must just answer
            async for ev in sse_json(
                f"{self.base_url}/chat/completions",
                headers=self.headers(),
                payload=payload,
                timing=self.timing,
                base_url=self.base_url,
                model_spec=self.name,
            ):
                if "error" in ev:
                    err = ev["error"]
                    msg = err.get("message", "") if isinstance(err, dict) else str(err)
                    raise ProviderError(f"{self.vendor} error: {redact_provider_text(msg)[:200]}")
                for choice in ev.get("choices") or []:
                    delta = choice.get("delta") or {}
                    text = delta.get("content")
                    if text and tools_on:
                        said += text
                    elif text:
                        self.timing.mark_token()
                        wrote = wrote or bool(text.strip())
                        yield text
                    if tries > 1 or tools_on:
                        _collect_calls(calls, delta.get("tool_calls"))
                    if choice.get("finish_reason") == "length":
                        self.timing.truncated = True
                usage = ev.get("usage")
                if usage:
                    self.timing.input_tokens = usage.get("prompt_tokens")
                    self.timing.output_tokens = usage.get("completion_tokens")
            if not wrote:
                if tools_on:
                    step, lines = read_calls(calls, said, in_calculator(payload), on_windows(payload), self.connected)
                    claim = claim_to_check(lines, messages[-1].content.split("\n", 1)[0]) if self.small and images else ""
                    if claim and not await self._shown(check_payload(payload, claim)):
                        self.doubts += 1
                        if self.doubts <= MAX_DOUBTS and attempt < tries - 1:
                            self.nudge = DOUBT.format(claim=claim)
                            continue
                        lines[-1] = lines[-1][:-1] + UNCHECKED.get((self.tools_language or "")[:2], UNCHECKED["en"]) + '"'
                    if lines and repeats([*self.steps, step]) > MAX_REPEATS:
                        lines = [f'say "{STUCK.get((self.tools_language or "")[:2], STUCK["en"])}"']
                    if lines:
                        self.steps.append(step)
                else:
                    lines = [line] if (line := click_from_calls(calls)) else []
                for line in lines:
                    self.timing.mark_token()
                    wrote = True
                    yield line + "\n"
            self.nudge = NUDGE if tools_on and not wrote else ""
            if wrote or attempt == tries - 1:
                break
        self.timing.mark_done()

    async def _shown(self, payload: dict) -> bool:
        """The model's own yes or no to check_payload. Only a clear no counts: an error is no reason to doubt."""
        said = ""
        try:
            async for ev in sse_json(
                f"{self.base_url}/chat/completions",
                headers=self.headers(),
                payload=payload,
                timing=StreamTiming(),
                base_url=self.base_url,
                model_spec=self.name,
            ):
                for choice in ev.get("choices") or []:
                    said += (choice.get("delta") or {}).get("content") or ""
        except ProviderError:
            return True
        return not said.strip().lower().startswith("no")


# Local change (see stream): how often an empty reply from a server on this
# computer is asked again. Never on a remote endpoint, where it would bill twice.
EMPTY_RETRIES = 2
_CLICK_CALL = re.compile(r"click (\d{1,5}) (\d{1,5})(?: (left|right|middle))?")


def _local_server(base_url: str) -> bool:
    try:
        return _is_loopback(urlsplit(base_url).hostname)
    except ValueError:
        return False


def _collect_calls(calls: dict[int, list[str]], deltas) -> None:
    """Joins streamed tool call pieces: index -> [name, arguments]."""
    for d in deltas if isinstance(deltas, list) else []:
        fn = d.get("function") if isinstance(d, dict) else None
        if not isinstance(fn, dict):
            continue
        call = calls.setdefault(d.get("index") or 0, ["", ""])
        call[0] += str(fn.get("name") or "")
        call[1] += str(fn.get("arguments") or "")


def click_from_calls(calls: dict[int, list[str]]) -> str:
    """The click a reply wrote as a tool call instead of a line, or "".

    Seen from Qwen4: name `click 587 101`, name `click` with
    {"coordinate": "740 100"}, name `click` with {"300": 538}. Only the first
    call, and only a whole `click X Y`: anything else is not guessed at."""
    if not calls:
        return ""
    name, raw = calls[min(calls)]
    try:
        args = json.loads(raw or "{}")
    except ValueError:
        return ""
    if not isinstance(args, dict):
        return ""
    words = [name]
    for key, value in args.items():
        if re.fullmatch(r"[\d\s,]+", key):
            words.append(key)
        words.append(" ".join(map(str, value)) if isinstance(value, list) else str(value))
    text = re.sub(r"</?\w*>?", " ", " ".join(words)).replace(",", " ")
    m = _CLICK_CALL.fullmatch(" ".join(text.split()))
    return m.group(0) if m else ""


def is_ollama(vendor: str, base_url: str) -> bool:
    """The `ollama:` spec, or any compatible spec at Ollama's port on this Mac."""
    if vendor == "ollama":
        return True
    try:
        parts = urlsplit(base_url)
        return parts.port == OLLAMA_PORT and _is_loopback(parts.hostname)
    except ValueError:
        return False


def create(model: str, config, vendor: str = "openai-compatible") -> OpenAICompatibleProvider:
    key_vendor = vendor if vendor in config.key_envs else "openai-compatible"
    base_url = config.base_url(vendor)
    think_off = is_ollama(vendor, base_url) and not config.ollama_think(model)
    provider = OpenAICompatibleProvider(
        model,
        config.api_key(key_vendor),
        base_url,
        vendor=vendor,
        think_off=think_off,
        reasoning_effort=config.reasoning_effort,
    )
    small = is_small_model(model)
    if _local_server(base_url) and (wants_tools(model) or config.tool_calls):
        provider.use_tools(config.stt_language, small=small)
    return provider
