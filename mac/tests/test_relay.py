"""Handing a task to another of the user's computers (local change, relay.py and scripts/relay_service.py).

Offline: two real relay programs, a fake brain behind the second one, and a Session with no app or model.
"""

import asyncio
import hashlib
import importlib.util
import json
import os
import subprocess
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from freefall import relay
from freefall.brain import RunResult
from freefall.commands import Command, Rejected, parse_line
from freefall.config import Config
from freefall.providers import tool_dialect as td
from freefall.server.session import Session

PROGRAM = Path(__file__).parents[1] / "scripts" / "relay_service.py"
KEY = "test-key-for-this-test-only"


class FakeBrain:
    """What the control socket of the desktop answers: a task that asks once, then ends."""

    def __init__(self):
        self.seen, self.approved, self.polls = [], None, 0

    async def handle(self, reader, writer):
        req = json.loads(await reader.readline())
        self.seen.append(req)
        task = {"task_id": 7, "notes": [], "outcome": None}
        match req["op"]:
            case "tasks":
                value = []
            case "run_task":
                self.approved, self.polls, value = None, 0, task
            case "confirm":
                self.approved, value = req["approved"], True
            case "stop":
                value = {"stopped": True}
            case "task_status":
                self.polls += 1
                if self.approved is None:
                    value = task if self.polls < 2 else {**task, "confirm": {"id": "c1", "summary": "删除 a.txt"}}
                else:
                    value = {**task, "notes": ["删好了" if self.approved else "没有删"], "outcome": "completed"}
        writer.write(json.dumps({"value": value}).encode() + b"\n")
        await writer.drain()
        writer.close()


async def http(path, body, key=KEY):
    reader, writer = await asyncio.open_unix_connection(path)
    data = json.dumps(body).encode()
    writer.write(f"POST /ai/v1/computers HTTP/1.1\r\nAuthorization: Bearer {key}\r\nContent-Length: {len(data)}\r\n\r\n".encode() + data)
    head, _, rest = (await reader.read()).partition(b"\r\n\r\n")
    writer.close()
    return int(head.split()[1]), json.loads(rest)


def chain(body):
    """laptop relay -> desktop relay -> fake brain, in short temporary folders (socket paths have a length limit)."""

    async def run():
        with tempfile.TemporaryDirectory(dir="/tmp") as top:
            homes = {n: Path(top, n, ".freefall") for n in ("a", "b")}
            for h in homes.values():
                h.mkdir(parents=True)
            sha = hashlib.sha256(KEY.encode()).hexdigest()
            (homes["a"] / "relay.json").write_text(json.dumps({"name": "笔记本", "next": {"台式机": str(homes["b"] / "relay.sock")}, "phone": "手机", "key_sha256": sha}))
            (homes["b"] / "relay.json").write_text(json.dumps({"name": "台式机", "up": {"path": str(homes["a"] / "relay.sock"), "names": ["笔记本", "手机"]}}))
            brain = FakeBrain()
            server = await asyncio.start_unix_server(brain.handle, str(homes["b"] / "control-8765.sock"))
            programs = [
                subprocess.Popen(["/usr/bin/python3", "-I", str(PROGRAM)], env={**os.environ, "HOME": str(h.parent)}, stdout=subprocess.DEVNULL)
                for h in homes.values()
            ]
            try:
                for _ in range(100):
                    if (homes["a"] / "relay-net.sock").exists() and (homes["b"] / "relay.sock").exists():
                        break
                    await asyncio.sleep(0.05)
                await body(homes, brain)
            finally:
                for p in programs:
                    p.terminate()
                    p.wait()
                server.close()

    asyncio.run(run())


def test_the_laptop_hands_a_task_to_the_desktop_and_brings_its_question_back(monkeypatch):
    async def body(homes, brain):
        monkeypatch.setattr(relay, "HOME", homes["a"])
        assert relay.devices() == ["台式机", "手机"]
        asked = []

        async def confirm(summary):
            asked.append(summary)
            return True

        answer = await relay.run("台式机", "删掉 a.txt", confirm)
        assert (answer["state"], answer["result"], answer["device"]) == ("done", "删好了", "台式机")
        assert asked == ["台式机：删除 a.txt"]
        assert {"op": "run_task", "text": "删掉 a.txt", "relayed": True} in brain.seen

    chain(body)


def test_the_phone_needs_the_key_and_nothing_is_approved_without_an_answer():
    async def body(homes, brain):
        net = str(homes["a"] / "relay-net.sock")
        assert (await http(net, {"op": "devices"}, key="wrong"))[0] == 401
        assert (await http(net, {"op": "run", "device": "台式机", "task": "x"}, key=""))[0] == 401
        assert brain.seen == []  # nothing reached a computer
        assert not (homes["b"] / "relay-net.sock").exists()  # no key there: no way in from the network
        code, found = await http(net, {"op": "devices"})
        assert code == 200 and found["devices"][1] == {"name": "台式机", "ready": True}
        _, got = await http(net, {"op": "run", "device": "台式机", "task": "删掉 a.txt", "wait": 5})
        assert got["state"] == "confirm" and got["confirm"]["summary"] == "删除 a.txt" and brain.approved is None
        await http(net, {"op": "answer", "device": "台式机", "confirm_id": "c1", "approved": "yes"})
        assert brain.approved is False  # only a real true counts
        _, got = await http(net, {"op": "wait", "device": "台式机", "id": got["id"], "wait": 5})
        assert (got["state"], got["result"]) == ("done", "没有删")
        assert "没有叫" in (await http(net, {"op": "run", "device": "冰箱", "task": "x"}))[1]["error"]

    chain(body)


def test_the_laptop_hands_a_task_to_the_phone_that_comes_asking(monkeypatch):
    async def body(homes, brain):
        monkeypatch.setattr(relay, "HOME", homes["a"])
        net = str(homes["a"] / "relay-net.sock")

        async def yes(summary):
            asked.append(summary)
            return True

        asked, got = [], []
        with pytest.raises(relay.RelayError, match="没开着"):
            await relay.run("手机", "看看电量", yes)  # the phone's helper is off

        async def phone():
            job = (await http(net, {"op": "inbox", "wait": 5}))[1]["task"]
            assert (await http(net, {"op": "inbox", "wait": 5}))[1]["task"] == job  # not acknowledged yet: given again
            got.append(job["text"])
            say = {"op": "report", "id": job["id"]}
            await http(net, {**say, "state": "running"})
            await http(net, {**say, "state": "confirm", "confirm": {"id": 3, "summary": "发给小王"}})
            got.append((await http(net, {"op": "inbox", "doing": job["id"], "wait": 5}))[1]["answer"])
            await http(net, {**say, "state": "done", "result": "发好了"})

        there = asyncio.create_task(phone())
        await asyncio.sleep(0.2)
        answer = await relay.run("手机", "给小王发你好", yes)
        await there
        assert (answer["state"], answer["result"], answer["device"]) == ("done", "发好了", "手机")
        assert got == ["给小王发你好", {"confirm_id": "3", "approved": True}] and asked == ["手机：发给小王"]
        # the phone cannot hand itself a task, nor is it told about itself
        assert "没有叫" in (await http(net, {"op": "run", "device": "手机", "task": "x"}))[1]["error"]
        assert [d["name"] for d in (await http(net, {"op": "devices"}))[1]["devices"]] == ["笔记本", "台式机"]

        # the desktop reaches the phone too, through the laptop, and nobody asks round in circles
        monkeypatch.setattr(relay, "HOME", homes["b"])
        assert relay.devices() == ["笔记本", "手机"]
        got.clear()
        there = asyncio.create_task(phone())
        await asyncio.sleep(0.2)
        assert (await relay.run("手机", "给小王发你好", yes))["result"] == "发好了"
        await there
        found = await relay.ask({"op": "devices"})
        assert [d["name"] for d in found["devices"]] == ["台式机", "笔记本", "手机"]
        monkeypatch.setattr(relay, "HOME", homes["a"])
        found = await relay.ask({"op": "devices"})
        assert [d["name"] for d in found["devices"]] == ["笔记本", "台式机", "手机"]

        # stopped here: the phone is told to stop
        async def running():
            job = (await http(net, {"op": "inbox", "wait": 5}))[1]["task"]
            return (await http(net, {"op": "inbox", "doing": job["id"], "wait": 5}))[1], job["id"]

        there = asyncio.create_task(running())
        await asyncio.sleep(0.2)
        run = asyncio.create_task(relay.run("手机", "慢慢做", yes))
        await asyncio.sleep(0.5)
        run.cancel()
        with pytest.raises(asyncio.CancelledError):
            await run
        told, job = await there
        assert told == {"stop": job}

    chain(body)


def test_the_question_is_put_in_plain_chinese():
    spec = importlib.util.spec_from_loader("told", loader=None)
    told = importlib.util.module_from_spec(spec)
    source = PROGRAM.read_text(encoding="utf-8")
    exec("import re\n" + source[source.index("VERBS = ") : source.index("def told")], told.__dict__)
    assert told.plain("press cmd+delete") == "按 ⌘+删除键"
    assert told.plain('press #12 (button "Send")') == "按按钮“Send”"
    assert told.plain('type "rm -rf x"') == '输入 "rm -rf x"'
    assert told.plain("删除 a.txt") == "删除 a.txt"


def test_do_not_delete_is_not_a_wish_to_delete():
    from freefall.decide.local import risky, without_refusals

    for text in ("整理桌面，不要删除任何东西", "别发送、删除", "不要再提交"):
        assert risky(text) and not risky(without_refusals(text)), text
    for text in ("别忘了删除旧文件", "要不要删除这个", "不要发给他，删除就行", "不要删除甲，删除乙"):
        assert risky(without_refusals(text)), text


def test_only_the_risky_step_asks():
    from freefall.safety.gate import SafetyGate
    from freefall.decide.local import LocalDecider

    gate = SafetyGate(LocalDecider(), live=True)

    async def verdict(line, task, el=None):
        cmd = parse_line(line)
        return (await gate.assess(cmd, None, task, targets=[el] if el else [])).action

    async def run():
        send = "打开 Claude，输入你好，然后点发送提交"
        assert await verdict('open "Claude"', send) == "allow"
        assert await verdict("click 100 100", send, {"id": 1, "role": "button", "title": "新建", "x": 0, "y": 0, "w": 9, "h": 9}) == "allow"
        assert await verdict("click 100 100", send, {"id": 1, "role": "textarea", "title": "提示詞", "placeholder": "提出問題", "x": 0, "y": 0, "w": 9, "h": 9}) == "allow"
        assert await verdict("click 100 100", send) == "confirm"  # nothing says what is under it
        assert await verdict("click 100 100", "整理桌面，不要删除任何东西") == "allow"
        for title in ("发送", "删除", "付款", "提出する"):
            assert await verdict("click 100 100", "整理", {"id": 1, "role": "button", "title": title, "x": 0, "y": 0, "w": 9, "h": 9}) == "confirm", title
        assert await verdict("press cmd+delete", "整理桌面") == "confirm"

    asyncio.run(run())


def test_one_yes_covers_the_unnamed_steps_of_a_task_but_never_money():
    from freefall.safety.gate import Verdict
    from freefall.server.dispatch import WireGate

    def gate(title):
        s = SimpleNamespace(
            cfg=Config(), mode="background", held=set(), typed_line="", state={}, current=1, cmd_id="c1",
            tasks=SimpleNamespace(get=lambda _: SimpleNamespace(title=title)), label=AsyncMock(), ask_user=AsyncMock(return_value=True),
        )
        return WireGate(s, None), s

    async def run():
        why = Verdict("confirm", "risk 1.00 >= 0.6")
        for title, asked in (("把报告发送给小王", 1), ("给小王转账 5 元", 2)):
            g, s = gate(title)
            assert await g.ask(parse_line("click 10 10"), why) and await g.ask(parse_line("click 20 20"), why)
            assert s.ask_user.await_count == asked, title
        g, s = gate("把报告发送给小王")
        await g.ask(parse_line("click 10 10"), why)
        await g.ask(parse_line("press return"), Verdict("confirm", "risk 1.00 >= 0.6"))
        await g.ask(parse_line("click 9 9"), Verdict("confirm", 'target is button "发送"'))
        assert s.ask_user.await_count == 3

    asyncio.run(run())


def test_stopping_here_stops_it_there(monkeypatch):
    async def body(homes, brain):
        monkeypatch.setattr(relay, "HOME", homes["a"])
        job = asyncio.create_task(relay.run("台式机", "删掉 a.txt", lambda s: asyncio.sleep(60)))
        while not any(r["op"] == "task_status" for r in brain.seen):
            await asyncio.sleep(0.02)
        job.cancel()
        with pytest.raises(asyncio.CancelledError):
            await job
        assert brain.seen[-1]["op"] == "stop"

    chain(body)


def test_only_the_open_card_of_a_relayed_task_can_be_answered_from_outside():
    async def run():
        s = Session(Config())
        s.emit = AsyncMock()
        try:
            t = s.tasks.add("删掉 a.txt", activate=True)
            s.current = t.id
            own = asyncio.create_task(s.ask_user("k1", "delete", "c"))  # typed at this computer
            await asyncio.sleep(0)
            assert "confirm" not in await s.call("task_status", id=t.id)
            assert await s.call("confirm", confirm_id="k1", approved=True) is False and not own.done()
            s.resolve("k1", False)
            assert await own is False
            s.relayed.add(t.id)
            far = asyncio.create_task(s.ask_user("k2", "delete", "c"))
            await asyncio.sleep(0)
            assert (await s.call("task_status", id=t.id))["confirm"] == {"id": "k2", "summary": "delete"}
            assert await s.call("confirm", confirm_id="other", approved=True) is False
            assert await s.call("confirm", confirm_id="k2", approved=True) is True
            assert await far is True
            assert await s.call("confirm", confirm_id="k2", approved=True) is False
        finally:
            await s.close()

    asyncio.run(run())


def test_the_answer_of_a_relayed_task_is_not_read_aloud_here():
    async def run():
        for relayed, spoken in ((False, 1), (True, 0)):
            s = Session(Config())
            s.emit = AsyncMock()
            try:
                t = s.tasks.add("x", activate=True)
                s.current = t.id
                if relayed:
                    s.relayed.add(t.id)
                b = SimpleNamespace(run=AsyncMock(return_value=RunResult("done", summary="391", turns=1)), cfg=SimpleNamespace(guide=False), said=[], last_words="")
                await s.plan(b, t)
                assert sum(c.args[0] == "say" for c in s.emit.call_args_list) == spoken
            finally:
                await s.close()

    asyncio.run(run())


def test_the_line_and_the_tool_call():
    got = parse_line('remote "台式机: 打开计算器"', width=100, height=100)
    assert isinstance(got, Command) and got.verb == "remote"
    assert isinstance(parse_line('remote ""', width=100, height=100), Rejected)
    assert td.line_from_call("other_computer", {"computer": "台式机", "task": "打开计算器"}) == 'remote "台式机: 打开计算器"'
    assert td.line_from_call("other_computer", {"computer": "台式机"}) == ""
    assert relay.split("台式机：算 17:20 到几点", ["台式机"]) == ("台式机", "算 17:20 到几点")
    assert relay.split("打开计算器", ["台式机"]) == ("台式机", "打开计算器")
    with pytest.raises(relay.RelayError):
        relay.split("冰箱: 打开", ["台式机", "书房"])
    text = "Task: x\n" + relay.hint(["台式机"]) + "\nConfirmed commands: none"
    names = lambda t: [x["function"]["name"] for x in td.tool_payload({"messages": [{"role": "user", "content": t}]})["tools"]]
    assert "other_computer" in names(text) and "other_computer" not in names("Task: x\nConfirmed commands: none")
    shown = td.tool_payload({"messages": [{"role": "user", "content": text}]})["messages"][-1]["content"][-1]["text"]
    assert "台式机" in shown and "call other_computer" in shown and "remote" not in shown


def test_the_home_is_told_apart_from_the_computers():
    """米家 has no screen: both kinds of model are told what belongs there, and only when it is connected."""
    line = relay.hint(["台式机", "米家"])
    assert "not a computer" in line and "curtains" in line
    assert "米家 is the user's home" in str(td.tool_payload({"messages": [{"role": "user", "content": "Task: x\n" + line + "\nConfirmed commands: none"}]}))
    assert "not a computer" not in relay.hint(["台式机"])
    assert relay.split("米家: 把客厅灯关了", ["台式机", "米家"]) == ("米家", "把客厅灯关了")
