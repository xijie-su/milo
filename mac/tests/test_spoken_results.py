"""Local change: how a task ended is read aloud, once, and never to an empty room."""

import asyncio
import types

from freefall.live.local import LocalEars
from freefall.providers.fake import FakeProvider
from freefall.server.session import Session
from test_local_ears import FakeSession, tone
from test_server import ack, client, send, until


def spoken(summary, said, ears=None, unfinished=False):
    out = []

    async def emit(kind, **data):
        out.append((kind, data.get("text")))

    me = types.SimpleNamespace(emit=emit, ears=ears, current=None, relayed=set())
    asyncio.run(Session.say_unfinished(me) if unfinished else Session.say_result(me, summary, said))
    return [text for kind, text in out if kind == "say"]


def test_the_result_is_said_once():
    assert spoken("电量 78%，无线网是 14-302-5G", []) == ["电量 78%，无线网是 14-302-5G"]
    assert spoken("电量 78%", ["电量 78%"]) == []
    assert spoken("现在电量是 78%。", ["我看一下", "电量是 78%"]) == []
    assert spoken("计算器显示 5888", ["我先打开计算器"]) == ["计算器显示 5888"]
    assert spoken("answered", []) == spoken("", []) == spoken(None, []) == []


def test_a_failure_is_said_only_hands_free():
    assert spoken(None, [], unfinished=True) == []
    assert len(spoken(None, [], ears=object(), unfinished=True)) == 1


def test_it_does_not_answer_the_wake_word_over_the_user():
    async def run():
        s = FakeSession(["米洛", "米洛"])
        ears = LocalEars(s, pause_s=0.01)
        ears.speaking.set()  # the request already goes on
        await ears.hear(tone(0.5))
        assert s.log == [] and ears.awake_until > 0
        ears.speaking.clear()
        await ears.hear(tone(0.5))
        assert s.log == ["say"]
        await ears.close()

    asyncio.run(run())


def test_a_finished_task_sends_its_result_to_be_read_aloud(monkeypatch):
    planner = FakeProvider(script=['done "电量 78%，正在充电"'])
    monkeypatch.setattr("freefall.server.session.get_provider", lambda *_: planner)

    async def run():
        async with client() as (ws, s):
            await send(ws, "input.text.append", text="看看电量")
            await ack(ws, (await until(ws, "computer.commands"))["cmds"][0])
            assert (await until(ws, "say"))["text"] == "电量 78%，正在充电"
            await until(ws, "task.updated", state="done")

    asyncio.run(run())
