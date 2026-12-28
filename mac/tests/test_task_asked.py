"""#94: a run that ends by asking the user is not reported as a failure."""

import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock

from freefall.brain import RunResult
from freefall.config import Config
from freefall.server.session import Session


def test_asked_is_noted_not_an_error():
    async def run():
        session = Session(Config())
        session.emit = AsyncMock()
        task = session.tasks.add("continue", activate=True)
        session.current = task.id

        async def asks(_):
            return RunResult("asked", summary="What would you like me to continue?", turns=1)

        try:
            await session.plan(SimpleNamespace(run=asks, cfg=SimpleNamespace(guide=False), said=[], last_words=""), task)
            assert not [c for c in session.emit.await_args_list if c.args == ("error",)]
            assert session.tasks.notes(task.id) == ["What would you like me to continue?"]
            assert session.describe(session.tasks.get(task.id))["state"] != "stopped"
        finally:
            await session.close()

    asyncio.run(run())


def test_a_task_gets_its_helpers(tmp_path, monkeypatch):
    """Local change (helpers.py): the stronger model breaks a long request down, and the planner is told what it can ask."""
    import json

    from freefall import helpers
    from freefall.server import session as module

    (tmp_path / helpers.FILE_NAME).write_text(json.dumps({"expert": {"spec": "fake:big"}}))
    real = module.get_provider

    class Big:
        vendor, reasoning_effort = "expert", "high"

        async def stream(self, messages, images, max_tokens):
            assert images == [] and self.reasoning_effort == "low"  # the steps are wanted soon
            assert "empties the trash" in messages[0].content
            yield "1. 打开下载\n2. 删安装包\n"

    monkeypatch.setattr(module, "get_provider", lambda spec, cfg: Big() if spec == "fake:big" else real(spec, cfg))

    async def run():
        session = Session(Config(provider="fake:demo", decider="fake", data_dir=str(tmp_path), max_turns=60))
        session.emit = AsyncMock()
        try:
            b = session.brain(planning=True)
            await session.equip(b, "打开计算器")
            assert 'expert "QUESTION"' in b.abilities and "check N" not in b.abilities and b.cfg.max_turns == 60
            b = session.brain(planning=True)
            await session.equip(b, "先把下载文件夹里没用的安装包都清理掉，然后整理桌面")
            assert b.expert.provider.reasoning_effort == "high"
            assert b.steps.steps == ["打开下载", "删安装包"] and "check N" in b.abilities
            assert b.cfg.max_turns == helpers.LONG_TURNS and b.cfg.max_seconds == helpers.LONG_SECONDS
            b.task = "x"
            assert (await b.words_for(SimpleNamespace(display=None, width=10, height=10, t=0.0, meta={}), None, 1))[0].endswith(b.abilities)
            session.confirmations = False
            assert await session.allow_tool("s: wipe", "wipe")
            session.ask_user = AsyncMock(return_value=False)
            assert not await session.allow_tool("s: pay", "pay the bill")
        finally:
            await session.close()

    asyncio.run(run())
