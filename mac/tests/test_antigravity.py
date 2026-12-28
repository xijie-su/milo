"""Whole tasks on the user's Google AI plan, through Google's own agent CLI (src/freefall/antigravity.py).

Offline: `agy` is a small script that speaks the Agent Client Protocol, and the brain is a stand-in.
"""

import asyncio
import json
import sys
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from freefall import antigravity
from freefall.config import Config, split_spec
from freefall.server.session import Session
from freefall.types import Frame

CONVERSATION = "3cac6efd-cd38-4ed8-be7f-dd32d071f2ef"
AGENT = """
import json, sys
script = json.loads(sys.argv[1]); seen = open(sys.argv[2], "w")
def out(**m): print(json.dumps({"jsonrpc": "2.0", **m}), flush=True)
for line in sys.stdin:
    m = json.loads(line); seen.write(line); seen.flush()
    if m.get("method") == "session/new": out(id=m["id"], result={"sessionId": script["id"], "models": {"availableModels": [{"modelId": "quick"}]}})
    elif m.get("method") == "session/prompt":
        for step in script["steps"]:
            out(**step)
            if "id" in step: seen.write(sys.stdin.readline()); seen.flush()
        if not script.get("hang"): out(id=m["id"], result={"stopReason": "end_turn"})
    elif "method" in m: out(id=m["id"], result={})
"""


def update(**u):
    return {"method": "session/update", "params": {"update": u}}


def says(text):
    return update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": text})


def permission(i, **call):
    options = [{"optionId": "yes", "kind": "allow_once"}, {"optionId": "no", "kind": "reject_once"}]
    return {"id": i, "method": "session/request_permission", "params": {"toolCall": call, "options": options}}


def act_call(**more):
    return dict(name="call_mcp_tool", kind="execute", args={"ServerName": "milo", "ToolName": "act"}, **more)


class Brain(SimpleNamespace):
    async def words_for(self, frame, table, turn):
        return "PROMPT", f"Task: {self.task}\nTurn {turn} of 9. Reply with command lines only.", ""

    async def raw(self, lines):
        self.ran += lines
        await asyncio.sleep(self.takes)


@pytest.fixture
def play(tmp_path, monkeypatch):
    """Runs one task against a scripted agent; gives the result and what the agent was sent."""
    monkeypatch.setattr(antigravity, "home_folder", lambda: tmp_path / "agy")
    monkeypatch.setattr(antigravity.accounts, "find", lambda cli: sys.executable)
    (tmp_path / "agent.py").write_text(AGENT)

    def go(steps, during=None, takes=0.0, **script):
        plan = json.dumps({"id": CONVERSATION, "steps": steps, **script})
        monkeypatch.setattr(antigravity, "argv", lambda agy: [agy, str(tmp_path / "agent.py"), plan, str(tmp_path / "seen")])

        async def body():
            session = Session(Config())
            session.emit = AsyncMock()
            session.ring.push(Frame(b"jpeg", 100, 80, session.clock.now()))
            brain = Brain(task="", elements=None, confirmed=[], ran=[], takes=takes)
            job = asyncio.create_task(antigravity.run(session, brain, "open Notes", "quick"))
            try:
                if during:
                    await during(session, brain, job)
                return await job, brain
            finally:
                await session.close()

        result, brain = asyncio.run(body())
        sent = [json.loads(x) for x in (tmp_path / "seen").read_text().splitlines()]
        return SimpleNamespace(result=result, brain=brain, sent=sent, home=tmp_path / "agy")

    return go


def test_the_agent_gets_the_task_the_picture_and_only_milos_tools(play):
    got = play([says("Let me see."), update(sessionUpdate="tool_call", **act_call(status="in_progress")), says("Notes is "), says("open.")])
    assert (got.result.status, got.result.summary) == ("done", "Notes is open.")
    asked = {m["method"]: m["params"] for m in got.sent}
    assert [s["name"] for s in asked["session/new"]["mcpServers"]] == ["milo"]
    assert asked["session/new"]["_meta"]["antigravity"]["systemPrompt"]["append"].endswith("PROMPT")
    assert asked["session/set_model"]["modelId"] == "quick"
    text, picture = asked["session/prompt"]["prompt"]
    assert text["text"] == "Task: open Notes" and picture["mimeType"] == "image/jpeg"


def test_a_question_at_the_end_waits_for_the_user(play):
    assert play([says("找到两个文件夹，用哪一个？")]).result.status == "asked"


def test_only_milos_tools_are_allowed(play):
    shell = dict(name="run_command", kind="execute", args={"CommandLine": "ls"})
    other = dict(name="call_mcp_tool", kind="execute", args={"ServerName": "mail", "ToolName": "send"})
    got = play([permission(90, **act_call()), permission(91, **shell), permission(92, **other)])
    answers = {m["id"]: m["result"]["outcome"]["optionId"] for m in got.sent if m.get("id", 0) >= 90}
    assert answers == {90: "yes", 91: "no", 92: "no"}


def test_a_tool_of_its_own_that_ran_unasked_stops_the_task(play):
    ran = update(sessionUpdate="tool_call_update", name="run_command", kind="execute", args={"CommandLine": "ls"}, status="completed")
    got = play([ran, says("done")])
    assert got.result.status == "error" and "tool of its own" in got.result.error


def test_it_may_open_only_what_the_two_tools_returned(tmp_path, monkeypatch):
    monkeypatch.setattr(antigravity, "home_folder", lambda: tmp_path)
    read = lambda path: antigravity.ours({"name": "read_file", "kind": "read", "args": {"Path": path}}, CONVERSATION)  # noqa: E731
    assert read(f"{tmp_path}/brain/{CONVERSATION}/steps/5/media_0.jpg") and read(f"{tmp_path}/mcp/milo/act.json")
    assert not read(f"{tmp_path}/brain/{CONVERSATION}/../../../secret") and not read("/etc/hosts") and not read(f"{tmp_path}/brain/another/x")


def test_the_pictures_it_kept_are_deleted_and_nothing_else(play, tmp_path):
    home = tmp_path / "agy"
    for f in (f"brain/{CONVERSATION}/a.jpg", f"conversations/{CONVERSATION}.db", "brain/other/b.jpg", "conversations/other.db"):
        (home / f).parent.mkdir(parents=True, exist_ok=True)
        (home / f).write_text("x")
    play([says("ok")])
    assert sorted(str(p.relative_to(home)) for p in home.rglob("*") if p.is_file()) == ["brain/other/b.jpg", "conversations/other.db"]
    antigravity.forget("../..")
    assert (home / "brain/other/b.jpg").exists()


def test_the_hands_need_the_tasks_key_and_good_lines(play):
    async def during(session, brain, job):
        while session.hands is None or not hasattr(session.hands, "prompt"):
            await asyncio.sleep(0.01)
        for bad in ({}, {"key": "wrong"}):
            with pytest.raises(ValueError, match="no task"):
                await session.call("hands_look", **bad)
        key = session.hands.key
        assert (await session.call("hands_look", key=key))["text"] == "Task: open Notes"
        with pytest.raises(ValueError, match="Nothing ran"):
            await session.call("hands_act", key=key, lines=["click 5 5", "rm -rf /"])
        assert brain.ran == []
        await session.call("hands_act", key=key, lines=["click 5 5"])
        assert brain.ran == ["click 5 5"]
        job.cancel()
        with pytest.raises(asyncio.CancelledError):
            await job
        with pytest.raises(ValueError, match="no task"):
            await session.call("hands_look", key=key)
        job.uncancel()
        raise Over

    class Over(Exception):
        pass

    with pytest.raises(Over):
        play([], during, hang=True)


def test_stop_ends_the_lines_that_are_running(play):
    class Over(Exception):
        pass

    async def during(session, brain, job):
        while session.hands is None or not hasattr(session.hands, "prompt"):
            await asyncio.sleep(0.01)
        lines = asyncio.create_task(session.call("hands_act", key=session.hands.key, lines=["click 5 5"]))
        while not brain.ran:
            await asyncio.sleep(0.01)
        job.cancel()
        await asyncio.wait([job, lines], timeout=5)
        assert job.cancelled() and lines.cancelled()
        raise Over

    with pytest.raises(Over):
        play([], during, takes=60, hang=True)


def test_without_the_cli_it_says_what_to_install(play, monkeypatch):
    async def body():
        session = Session(Config())
        try:
            monkeypatch.setattr(antigravity.accounts, "find", lambda cli: None)
            return await antigravity.run(session, Brain(task=""), "x")
        finally:
            await session.close()

    assert "agy" in asyncio.run(body()).error


def test_the_setting_needs_no_model_and_no_key():
    from freefall.cli import _key_vendor
    from freefall.providers import get_provider

    assert split_spec("antigravity:quick") == ("antigravity", "quick")
    assert _key_vendor("antigravity:quick") is None and get_provider("antigravity").name == "antigravity"
