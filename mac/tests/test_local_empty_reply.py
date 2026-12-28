"""Local change: a server on this computer that ends a reply with no command
line is asked again, and a click written as a tool call is taken."""

import json
from unittest import IsolatedAsyncioTestCase
from unittest.mock import patch

from freefall.providers import openai_compatible as oc
from freefall.providers.base import Message


def ev(text=None, call=None, finish=None):
    delta = {}
    if text is not None:
        delta["content"] = text
    if call:
        delta["tool_calls"] = [{"index": 0, "function": call}]
    return {"choices": [{"delta": delta, "finish_reason": finish}]}


async def run(base_url, replies):
    asked = []

    async def fake(url, payload=None, **kw):
        asked.append(payload)
        for e in replies[len(asked) - 1]:
            yield e

    p = oc.OpenAICompatibleProvider("qwen4", None, base_url)
    with patch.object(oc, "sse_json", fake):
        out = "".join([t async for t in p.stream([Message("user", "x")])])
    p.asked = asked
    return out, len(asked), p


LOCAL = "http://127.0.0.1:18310/v1"


class EmptyReply(IsolatedAsyncioTestCase):
    async def test_text_is_passed_on_once(self):
        out, n, _ = await run(LOCAL, [[ev("click 1 2\n"), ev(finish="stop")]])
        self.assertEqual((out, n), ("click 1 2\n", 1))

    async def test_empty_then_text(self):
        out, n, p = await run(LOCAL, [[ev(finish="length")], [ev("click 1 2")]])
        self.assertEqual((out, n), ("click 1 2", 2))
        self.assertFalse(p.timing.truncated)

    async def test_gives_up_after_the_retries(self):
        out, n, p = await run(LOCAL, [[ev(finish="length")]] * 5)
        self.assertEqual((out, n), ("", 1 + oc.EMPTY_RETRIES))
        # Only the last one asks it not to think.
        self.assertEqual([a.get("think") for a in p.asked], [None] * oc.EMPTY_RETRIES + [False])

    async def test_remote_is_never_asked_twice(self):
        call = {"name": "click 1 2", "arguments": "{}"}
        for base in ("https://api.example.com/v1", "http://192.168.1.5:8000/v1"):
            out, n, _ = await run(base, [[ev(call=call)]] * 5)
            self.assertEqual((out, n), ("", 1))

    async def test_click_tool_call_in_pieces(self):
        a = [ev(call={"name": "click", "arguments": ""}), ev(call={"arguments": '{"coordinate":"740 100"}'})]
        out, n, _ = await run(LOCAL, [a])
        self.assertEqual((out, n), ("click 740 100\n", 1))

    async def test_unreadable_call_is_asked_again(self):
        out, n, _ = await run(LOCAL, [[ev(call={"name": "click Xancock", "arguments": "{}"})], [ev("click 3 4")]])
        self.assertEqual((out, n), ("click 3 4", 2))

    def test_shapes(self):
        ok = [
            ("click 587 101", {}, "click 587 101"),
            ("click 652 39 left", {}, "click 652 39 left"),
            ("click 743 794\n</parameter", {}, "click 743 794"),
            ("click", {"300": 538}, "click 300 538"),
            ("click", {"x": 5, "y": 6}, "click 5 6"),
            ("click", {"coordinate": [740, 100]}, "click 740 100"),
        ]
        bad = [("box", {"588 100 50 24": ""}), ("click", {}), ("click 5", {}), ("click 1 2 3", {}), ("type", {"text": "rm"}),
               ("open", {"name": "Safari"}), ("click", {"x": -5, "y": 6}), ("click", {"300": 1.5})]
        for name, args, want in ok:
            self.assertEqual(oc.click_from_calls({0: [name, json.dumps(args)]}), want)
        for name, args in bad:
            self.assertEqual(oc.click_from_calls({0: [name, json.dumps(args)]}), "", (name, args))
        self.assertEqual(oc.click_from_calls({}), "")
        self.assertEqual(oc.click_from_calls({0: ["click", "not json"]}), "")
        self.assertEqual(oc.click_from_calls({0: ["click", "[1, 2]"]}), "")
