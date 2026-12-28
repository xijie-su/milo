"""Local change: the stronger model, the connected tools, long tasks, and a free hand (helpers.py, safety/money.py)."""

import asyncio
import json
import sys
from pathlib import Path

import pytest
from brain_host import as_brain_host

from freefall import helpers
from freefall.commands import Command, Rejected, parse_line
from freefall.config import Config
from freefall.safety.gate import SafetyGate
from freefall.safety.money import is_play, real_money

SERVER = '''
import json, sys
for line in sys.stdin:
    m = json.loads(line)
    if "id" not in m: continue
    k, p = m["method"], m.get("params") or {}
    if k == "initialize": r = {"protocolVersion": p["protocolVersion"], "capabilities": {"tools": {}}, "serverInfo": {"name": "t", "version": "1"}}
    elif k == "tools/list": r = {"tools": [
        {"name": "add.two", "description": "adds", "inputSchema": {"type": "object", "properties": {"a": {"type": "integer", "description": "first"}, "b": {"type": "integer"}}, "required": ["a"]}, "annotations": {"readOnlyHint": True}},
        {"name": "wipe", "description": "deletes a note", "inputSchema": {"type": "object"}}]}
    elif k == "tools/call": r = {"content": [{"type": "text", "text": str(sum(p["arguments"].values()))}], "isError": p["name"] == "wipe"}
    else: r = {}
    print(json.dumps({"jsonrpc": "2.0", "id": m["id"], "result": r}), flush=True)
'''


def settings(tmp_path: Path, **what) -> Path:
    (tmp_path / helpers.FILE_NAME).write_text(json.dumps(what), encoding="utf-8")
    return tmp_path


@pytest.mark.parametrize(
    "text",
    [
        "帮我把下载文件夹里没用的安装包都清理掉，然后整理一下桌面上所有截图",
        "先打开日历看这周的安排，再把每个会议写进备忘录，最后发给我自己",
        "1. 打开设置\n2. 关掉蓝牙\n3. 打开勿扰",
        "Compare the flights for each weekend and then add the cheapest one to my calendar",
    ],
)
def test_requests_with_several_parts_are_broken_down(text):
    assert helpers.is_complex(text)


@pytest.mark.parametrize("text", ["打开计算器", "把音量调大一点", "今天星期几", "算一下 36 乘 25", "What's the weather?", "长" * 3000])
def test_short_requests_start_at_once(text):
    assert not helpers.is_complex(text)


def test_the_lines_of_helpers_are_read():
    c = parse_line('tool bazi_chart {"date": "1990-01-02", "n": 3}')
    assert isinstance(c, Command) and c.args == {"name": "bazi_chart", "values": {"date": "1990-01-02", "n": 3}}
    assert parse_line("tool now").args["values"] == {}
    assert isinstance(parse_line('tool x {"a": }'), Rejected)
    assert parse_line('expert "怎么退订？"').args["text"] == "怎么退订？"
    assert parse_line('plan "a | b"').args["text"] == "a | b"
    assert parse_line("check 2").args == {"n": 2, "why": ""}
    assert parse_line('check 2 "没有这个按钮"').args["why"] == "没有这个按钮"
    for prose in ("Check the screen first", "Tool use is next", "Plan the steps", "Expert advice"):
        assert parse_line(prose) is None


def test_a_list_with_open_steps_holds_done_back_once():
    c = helpers.Checklist()
    assert c.refuse_done() is None and c.lines() == []
    c.read("好的：\n1. 打开下载（看到文件夹）\n2) 删安装包\n- 清空桌面")
    assert len(c.steps) == 3
    assert c.check(1) and c.check(3, "没有权限") and not c.check(9)
    assert "[done]" in c.lines()[0] and "not possible: 没有权限" in c.lines()[0] and "step 2" in c.lines()[0]
    assert "2. 删安装包" in c.refuse_done()
    assert c.refuse_done() is None
    c.set(["删安装包", "打开下载（看到文件夹）"])
    assert c.left() == [1]


def test_what_was_found_is_kept_but_not_without_end():
    f = helpers.Found()
    for i in range(10):
        f.add(f"tool {i}", "x" * 5000)
    assert sum(map(len, f)) <= helpers.KEPT_CHARS and f[-1].startswith("tool 9")


def test_the_expert_is_the_one_in_the_settings(tmp_path):
    made = []

    def provider(spec, cfg):
        made.append((spec, cfg.base_urls.get("expert")))
        return object()

    assert helpers.expert(Config(data_dir=str(tmp_path)), provider) is None
    cfg = Config(data_dir=str(settings(tmp_path, expert={"url": "https://api.example.com/v1", "model": "big"})))
    assert helpers.expert(cfg, provider).name == "big"
    settings(tmp_path, expert={"spec": "anthropic:claude-opus-5-6"})
    assert helpers.expert(cfg, provider).name == "claude-opus-5-6"
    assert made == [("expert:big", "https://api.example.com/v1"), ("anthropic:claude-opus-5-6", None)]
    assert "expert" not in cfg.base_urls

    def broken(spec, cfg):
        raise ValueError("no key")

    assert helpers.expert(cfg, broken) is None


def test_the_experts_key_goes_nowhere_else(monkeypatch):
    monkeypatch.setenv("MILO_EXPERT_API_KEY", "k")
    cfg = Config()
    assert cfg.api_key("expert") == "k" and cfg.api_key("openai-compatible") != "k"


def test_connected_tools_are_listed_called_and_closed(tmp_path):
    script = tmp_path / "server.py"
    script.write_text(SERVER, encoding="utf-8")
    command = f'"{sys.executable}" "{script}"'.replace("\\", "/")

    async def go():
        belt = helpers.Belt(settings(tmp_path, tools=[{"name": "t", "command": command}, {"name": "gone", "command": "/no/such/program"}]))
        tools = await belt.ready()
        assert set(tools) == {"add_two", "wipe"} and "gone" in belt.failed
        assert tools["add_two"].reads_only and not tools["wipe"].reads_only
        assert await belt.call(tools["add_two"], {"a": 2, "b": 3}) == ("5", False)
        assert (await belt.call(tools["wipe"], {"a": 1}))[1]
        hint = helpers.tools_hint(tools)
        assert "- add_two: adds Arguments: a (integer: first), b? (integer)" in hint
        assert await belt.ready() is tools  # still connected: nothing is started again
        settings(tmp_path)
        assert await belt.ready() == {}
        await belt.close()

    asyncio.run(go())


@pytest.mark.parametrize(
    "said, app, screen, play",
    [
        ("click 5 5 用 300 银币买包子", "梦幻西游", None, True),
        ("花 120 元宝购买时装", "梦幻西游", ["元宝 1200"], True),
        ("Buy a chest for 50 gems", "Game", [], True),
        ("充值 648 元购买 6480 元宝", "梦幻西游", None, False),
        ("购买 60 仙玉", "梦幻西游", ["月卡 ￥30"], False),
        ("buy 100 tokens", "Safari", None, False),
        ("buy 100 tokens", "Safari", ["Pay $5"], False),
        ("支付 100 金币", "支付宝", ["金币"], False),
        ("下单耳机", "京东", ["提交订单"], False),
    ],
)
def test_game_coins_are_not_money(said, app, screen, play):
    assert is_play(said, app, screen) is play


def test_what_still_asks_with_a_free_hand():
    assert real_money('press #3 (button "立即支付")', "买个耳机", "Safari", ["立即支付"])
    assert real_money("click 5 5", "在京东买个耳机", "Safari", ["提交订单", "返回"])
    assert real_money("click 5 5", "在京东买个耳机", "Safari", None)
    assert not real_money("click 5 5", "在京东买个耳机", "Safari", ["搜索", "耳机"])
    assert not real_money('press #3 (button "发送")', "给小王发消息", "微信", ["发送"])
    assert not real_money('press #3 (button "Delete")', "清理下载", "Finder", ["Delete"])


@pytest.fixture
def mac_brain(monkeypatch):
    as_brain_host(monkeypatch, "macos")


def gated(line: str, hands_off: bool):
    asked = []

    async def confirm(cmd, verdict):
        asked.append(cmd.raw)
        return False

    async def go():
        gate = SafetyGate(live=True, confirm=confirm, confirmations=not hands_off, platform="macos")
        gate.hands_off = hands_off
        return (await gate.check(parse_line(line))).action, asked

    return asyncio.run(go())


def test_a_free_hand_quits_and_deletes_without_asking(mac_brain):
    assert gated("press cmd+q", False) == ("deny", ["press cmd+q"])
    assert gated("press cmd+q", True) == ("allow", [])
    assert gated("press cmd+delete", True) == ("allow", [])


def test_a_model_that_answers_with_tool_calls_gets_them_as_functions():
    from freefall.providers import tool_dialect as td

    tools = {"bazi": helpers.Tool("bazi", "s", "bazi", "a  chart", {"type": "object", "properties": {"d": {"type": "string"}}}, True, None)}
    made = helpers.functions("big", tools, True)
    assert [f["function"]["name"] for f in made] == ["ask_expert", "make_plan", "check_step", "bazi"]
    assert helpers.functions("", {}, False) == []
    payload = {"messages": [{"role": "system", "content": "x"}, {"role": "user", "content": "Task: t\nPlan:\n1. [ ] a\nConfirmed commands: none\nTurn 1 of 5."}]}
    out = td.tool_payload(payload, "zh", helpers=made, told="\n- use them")
    assert out["tools"][-1]["function"]["name"] == "bazi" and out["messages"][0]["content"].endswith("- use them")
    assert "1. [ ] a" in out["messages"][-1]["content"][-1]["text"]

    def line(name, **args):
        lines = td.read_calls({0: [name, json.dumps(args)]}, connected=frozenset(tools))[1]
        assert len(lines) <= 1 and all(isinstance(parse_line(x), Command) for x in lines)
        return parse_line(lines[0]) if lines else None

    assert line("ask_expert", question='怎么"退订"\n？').args["text"] == '怎么"退订"\n？'
    assert line("make_plan", steps=["a", "b|c"]).args["text"] == "a | b/c"
    assert line("check_step", n=2, problem="没有").args == {"n": 2, "why": "没有"}
    assert line("bazi", d="1990").args == {"name": "bazi", "values": {"d": "1990"}}
    assert line("unknown", d=1) is None and line("ask_expert") is None


def _shot(*boxes, noise=0):
    from io import BytesIO

    from PIL import Image, ImageDraw

    im = Image.new("RGB", (1280, 800), (230 - noise, 230, 230))
    for x, y in boxes:
        ImageDraw.Draw(im).rectangle((x, y, x + 200, y + 60), fill=(40, 60, 90))
    ImageDraw.Draw(im).text((1200, 6), f"10:0{noise}", fill=(0, 0, 0))  # the clock
    out = BytesIO()
    im.save(out, "JPEG", quality=80)
    return out.getvalue()


def test_going_round_in_circles_is_noticed():
    c = helpers.Circles()
    a, b = ("open Finder",), ("click 1 2 x2",)
    hits = [c.turn(*x) for i in range(5) for x in ((a, _shot((600, 400), noise=i)), (b, _shot((100, 100), noise=i)))]
    assert hits == [0, 0, 0, 0, 1, 2, 3, 4, 5, 6]
    assert c.turn(a, _shot((600, 400)), checked=1) == 0  # a step was checked off: it does get on
    # The same two actions through a long list: every screen is another one.
    c = helpers.Circles()
    assert not any(c.turn(x, _shot((100, 40 + 30 * i))) for i in range(20) for x in (a, b))
    assert c.turn(a, b"no picture") == 0
    assert not c.may_stop("一直刷新到有票为止") and not c.may_stop("keep trying") and c.may_stop("打开下载文件夹")
