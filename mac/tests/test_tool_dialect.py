"""Local change: small local models answer with tool calls (providers/tool_dialect.py)."""

import asyncio
import json

import pytest

from freefall.brain.prompt import app_tip, build_context
from freefall.commands import parse_line
from freefall.config import Config
from freefall.providers import openai_compatible as oc
from freefall.providers.tool_dialect import in_calculator, is_first_turn, is_small_model, is_task_turn, read_calls, repeats
from freefall.types import Frame, Message


def turn_text(turn=2, **kw):
    frame = Frame(t=1.0, jpeg=b"x", width=1280, height=832)
    args = dict(task="算 7 乘 8", frame=frame, turn=turn, max_turns=60, held="none", confirmed=['open "Calculator" (ok)'], feedback=[])
    return build_context(**{**args, **kw})


@pytest.mark.parametrize(
    "name, args, lines",
    [
        ("open_app", {"name": "备忘录"}, ['open "备忘录"']),
        ("click", {"x": 500, "y": 250}, ["click 500 250 left"]),
        ("click", {"x": "775\n<parameter=y>\n380"}, ["click 775 380 left"]),
        ("click", {"x": [709, 409], "y": [756]}, ["click 709 409 left"]),
        ("click", {"x": 5000, "y": 250}, []),
        ("click", {"x": 10, "y": 20, "times": 2}, ["click 10 20 left x2"]),
        ("click_element", {"id": "#7"}, ["press #7"]),
        ("type_in_element", {"id": 3, "text": 'say "hi"\n'}, ['type #3 "say \\"hi\\""']),
        ("type_text", {"text": "明天买菜\n"}, ['type "明天买菜"']),
        ("press_keys", {"keys": "Command + N"}, ["press cmd+n"]),
        ("scroll", {"x": 500, "y": 500, "amount": 400}, ["scroll 500 500 0 400"]),
        ("calculate", {"expression": "7 × 8 ="}, ['open "Calculator"', "press escape", 'type "7*8="']),
        ("calculate", {"expression": "import os"}, []),
        ("search_web", {"query": "石家庄 天气"}, ["press cmd+l", 'type "https://www.baidu.com/s?wd=%E7%9F%B3%E5%AE%B6%E5%BA%84%20%E5%A4%A9%E6%B0%94"', "press return"]),
        ("done", {"summary": "好了"}, ['done "好了"']),
        ("look_closer", {"x": 100, "y": 200, "width": 300, "height": 100}, ["inspect 100 200 300 100"]),
        ("format_disk", {}, []),
    ],
)
def test_call_becomes_lines_the_parser_reads(name, args, lines):
    step, got = read_calls({0: [name, json.dumps(args)]})
    assert got == lines
    assert len(step.calls) == bool(lines)
    for line in got:
        parse_line(line)


def test_typed_text_never_ends_with_return():
    # A return would send a message or submit a form the user did not ask for.
    assert read_calls({0: ["type_text", '{"text": "hi\\n"}']})[1] == ['type "hi"']


def test_sum_typed_in_the_calculator_gets_its_equals_sign():
    assert read_calls({0: ["type_in_element", '{"id": 20, "text": "365*24+17"}']}, calculator=True)[1][-1] == 'type "365*24+17="'
    calls = {0: ["type_text", '{"text": "7*8+1"}']}
    assert read_calls(calls, calculator=True)[1][-1] == 'type "7*8+1="'
    assert read_calls(calls)[1] == ['type "7*8+1"']


def test_nothing_after_done():
    calls = {0: ["done", '{"summary": "x"}'], 1: ["click", '{"x": 1, "y": 1}']}
    assert read_calls(calls)[1] == ['done "x"']


def test_done_waits_for_the_screen_after_an_action():
    calls = {0: ["click", '{"x": 1, "y": 1}'], 1: ["done", '{"summary": "x"}']}
    assert read_calls(calls)[1] == ["click 1 1 left"]


def test_same_call_again_is_told_to_the_model():
    p = oc.OpenAICompatibleProvider("Qwen3.5-4B", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    same = read_calls({0: ["click", '{"x": 1, "y": 1}']})[0]
    p.steps = [read_calls({0: ["open_app", '{"name": "A"}']})[0], same]
    assert "in a row" not in p.payload([Message("user", turn_text())], [], 600)["messages"][-1]["content"][-1]["text"]
    p.steps.append(same)
    assert "2 times in a row" in p.payload([Message("user", turn_text())], [], 600)["messages"][-1]["content"][-1]["text"]
    assert repeats(p.steps) == 2 and repeats([]) == 0


def test_a_small_model_reads_fewer_controls():
    rows = [f'#{i} button "B{i}" @ 500 500' for i in range(1, 151)]
    for small, n in ((True, 70), (False, 150)):
        p = oc.OpenAICompatibleProvider("m", None, "http://127.0.0.1:1/v1")
        p.use_tools("zh", small=small)
        text = p.payload([Message("user", turn_text(elements=rows))], [], 600)["messages"][-1]["content"][-1]["text"]
        assert text.count(" button ") == n


def test_a_small_model_does_not_see_the_calculators_keys():
    state = 'Client state (untrusted): {"frontmost_app": "Calculator"}'
    p = oc.OpenAICompatibleProvider("m", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    out = p.payload([Message("user", turn_text(hints=[state], elements=['#7 button "7" @ 5 5']))], [], 600)
    text = out["messages"][-1]["content"][-1]["text"]
    assert "#7" not in text and "Elements" not in text and "call calculate" in text and in_calculator(out)
    assert "click_element" not in {t["function"]["name"] for t in out["tools"]}


def scripted(monkeypatch, replies, checks):
    """A server that answers turns with `replies` (one call each) and checks with `checks`; returns the payloads."""
    sent = []

    async def sse(url, *, payload, **_):
        sent.append(payload)
        if "tools" in payload:
            name, args = replies.pop(0)
            call = {"index": 0, "function": {"name": name, "arguments": json.dumps(args)}}
            yield {"choices": [{"delta": {"tool_calls": [call]}}]}
        else:
            yield {"choices": [{"delta": {"content": checks.pop(0)}}]}

    monkeypatch.setattr(oc, "sse_json", sse)
    return sent


def ask(p, text):
    async def run():
        frame = Frame(t=1.0, jpeg=b"x", width=1280, height=832)
        return [x async for x in p.stream([Message("user", text)], images=[frame])]

    return "".join(asyncio.run(run())).splitlines()


GUESS = ("done", {"summary": "M2, 16GB"})


def small_provider():
    p = oc.OpenAICompatibleProvider("Qwen3.5-4B", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    return p


def test_an_answer_that_is_not_on_the_screen_is_sent_back(monkeypatch):
    sent = scripted(monkeypatch, [GUESS, ("open_app", {"name": "系统设置"})], ["no"])
    p = small_provider()
    assert ask(p, turn_text(task="看看是什么芯片")) == ['open "系统设置"']
    assert "M2, 16GB" in sent[1]["messages"][0]["content"][-1]["text"] and sent[1]["max_tokens"] == 5
    assert "Never guess" in sent[2]["messages"][-1]["content"][-1]["text"]
    assert len(p.steps) == 1  # the guess is not in its history


def test_an_answer_never_found_goes_out_marked(monkeypatch):
    scripted(monkeypatch, [GUESS, GUESS, GUESS], ["no", "No.", "no"])
    assert ask(small_provider(), turn_text(task="看看是什么芯片")) == ['done "M2, 16GB（屏幕上没有核对到，请自己确认）"']


def test_an_answer_on_the_screen_goes_out_as_it_is(monkeypatch):
    sent = scripted(monkeypatch, [GUESS], ["yes"])
    assert ask(small_provider(), turn_text(task="看看是什么芯片")) == ['done "M2, 16GB"']
    assert len(sent) == 2


def test_a_plain_done_is_not_checked(monkeypatch):
    sent = scripted(monkeypatch, [("done", {"summary": "备忘录已打开"})], [])
    assert ask(small_provider(), turn_text(task="打开备忘录")) == ['done "备忘录已打开"']
    assert len(sent) == 1


def test_the_same_call_for_ever_stops_the_task(monkeypatch):
    scripted(monkeypatch, [("click", {"x": 5, "y": 5})] * 4, [])
    p = small_provider()
    got = [ask(p, turn_text(turn=t))[0] for t in range(1, 5)]
    assert got[:3] == ["click 5 5 left"] * 3 and got[3].startswith("say ")


def test_going_to_the_end_says_that_a_new_line_needs_return():
    p = oc.OpenAICompatibleProvider("m", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    for keys in ("Cmd + Down", "ctrl+end", "down"):
        p.steps.append(read_calls({0: ["press_keys", json.dumps({"keys": keys})]}, "")[0])
    out = p.payload([Message("system", "LINES"), Message("user", turn_text())], [], 600)
    said = [m["content"] for m in out["messages"] if m["role"] == "tool"]
    assert ["press return" in s for s in said] == [True, True, False]


def test_request_keeps_the_steps_before_the_screenshot():
    p = oc.OpenAICompatibleProvider("Qwen3.5-4B", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    p.steps.append(read_calls({0: ["calculate", '{"expression": "7*8"}']}, "先算")[0])
    state = 'Client state (untrusted): {"held": [], "frontmost_app": "计算器"}'
    text = turn_text(hints=[state], feedback=['open "Calculator" ran and the app came to the front, so the screenshot shows it.'])
    frame = Frame(t=1.0, jpeg=b"x", width=1280, height=832)
    out = p.payload([Message("system", "LINES"), Message("user", text)], [frame], 8000)
    assert [m["role"] for m in out["messages"]] == ["system", "user", "assistant", "tool", "user"]
    assert "LINES" not in out["messages"][0]["content"] and "Chinese" in out["messages"][0]["content"]
    assert out["messages"][1]["content"] == "Task: 算 7 乘 8"
    last = out["messages"][-1]["content"]
    assert last[0]["type"] == "image_url" and 'App in front now: "计算器"' in last[1]["text"]
    assert "came to the front" not in last[1]["text"]
    assert in_calculator(out)
    assert out["max_tokens"] == 400 and out["chat_template_kwargs"] == {"enable_thinking": False}
    names = {t["function"]["name"] for t in out["tools"]}
    assert "calculate" in names and "click_element" not in names


def test_element_tools_only_with_an_element_list():
    p = oc.OpenAICompatibleProvider("Qwen3.5-4B", None, "http://127.0.0.1:1/v1")
    p.use_tools()
    out = p.payload([Message("user", turn_text(elements=['#1 button "OK" @ 500 500']))], [], 600)
    assert "click_element" in {t["function"]["name"] for t in out["tools"]}
    assert '#1 button "OK"' in out["messages"][-1]["content"][-1]["text"]


def test_other_requests_stay_plain():
    p = oc.OpenAICompatibleProvider("Qwen3.5-4B", None, "http://127.0.0.1:1/v1")
    p.use_tools("zh")
    assert "tools" not in p.payload([Message("user", "Summarise this.")], [], 600)
    assert "tools" not in p.payload([Message("user", turn_text(guide=True))], [], 600)
    assert is_task_turn(turn_text()) and is_first_turn(turn_text(turn=1)) and not is_first_turn(turn_text(turn=11))


@pytest.mark.parametrize(
    "model, url, small",
    [
        ("Qwen3.5-4B-MLX-8bit", "http://127.0.0.1:21240/v1", True),
        ("Qwen4-35B-A3B-Uncensored-oQ4e-mtp", "http://127.0.0.1:21238/v1", False),
        ("Qwen3.5-4B-MLX-8bit", "https://example.com/v1", False),
    ],
)
def test_only_small_models_on_this_computer(model, url, small, monkeypatch):
    monkeypatch.setattr(Config, "base_url", lambda self, vendor: url)
    assert (oc.create(model, Config()).tools_language is not None) is small
    assert is_small_model("mlx-community/Qwen3.5-9B-MLX-4bit") and not is_small_model("Qwen3.5-35B-A3B")


def test_a_big_model_gets_tools_by_setting_and_keeps_its_thinking(monkeypatch):
    monkeypatch.setattr(Config, "base_url", lambda self, vendor: "http://127.0.0.1:21238/v1")
    p = oc.create("Qwen4-35B-A3B", Config(tool_calls=True, reasoning_effort="high"))
    out = p.payload([Message("user", turn_text())], [], 8000)
    assert out["tools"] and out["max_tokens"] == 8000 and out["reasoning_effort"] == "high"
    assert "chat_template_kwargs" not in out


def test_muse_gets_tools_without_a_setting_and_keeps_its_thinking(monkeypatch):
    monkeypatch.setattr(Config, "base_url", lambda self, vendor: "http://127.0.0.1:18309/v1")
    p = oc.create("muse-glimmer-1.5", Config(reasoning_effort="high"))
    out = p.payload([Message("user", turn_text())], [], 4000)
    assert p.coordinate_space == "norm1000" and out["tools"]
    assert out["max_tokens"] == 4000 and out["reasoning_effort"] == "high"
    assert oc.create("qwen4-35b-a3b", Config(reasoning_effort="high")).tools_language is None


def test_opening_the_calculator_is_no_calculation():
    assert app_tip("Claude", "打开计算器") is None and app_tip("计算器", "打开计算器") is None
    assert app_tip("计算器", "算 7 乘 8") and app_tip("Claude", "打开计算器，算 7 乘 8")


def test_a_web_search_goes_where_the_language_reads(monkeypatch):
    from freefall.brain.prompt import system_prompt
    from freefall.providers import tool_dialect as td

    for lang, address in (("zh", "https://www.baidu.com/s?wd="), ("de", "https://www.google.com/search?q=")):
        monkeypatch.setenv("MILO_LANG", lang)
        assert f'type "{address}a%20b"' in td.line_from_call("search_web", {"query": "a b"})
        assert f'type "{address}weather"' in system_prompt(app_client=True, platform="macos")


def test_a_windows_pc_gets_its_own_keys_and_words():
    from freefall.brain.prompt import system_prompt
    from freefall.providers import tool_dialect as td

    prompt = system_prompt(app_client=True, platform="windows")
    assert 'open "Notepad"' in prompt and "press ctrl+l, type" in prompt
    assert "Press win to open Start" not in prompt and "cmd+v" not in prompt and "copy X Y W H" not in prompt
    assert "Press win to open Start" in system_prompt(platform="windows")  # a client that cannot open anything

    def ask(system):
        text = 'Task: "open notes"\nScreenshot 1'
        return {"model": "m", "messages": [{"role": "system", "content": system}, {"role": "user", "content": text}]}

    payload = td.tool_payload(ask(prompt))
    system = payload["messages"][0]["content"]
    assert td.on_windows(payload) and "Windows PC" in system and "cmd" not in system and "Mac" not in system
    assert "cmd" not in str(payload["tools"])
    mac = td.tool_payload(ask(system_prompt(app_client=True, platform="macos")))
    assert not td.on_windows(mac) and "cmd+l address bar" in mac["messages"][0]["content"]

    calls = {0: ["press_keys", '{"keys": "cmd+n"}'], 1: ["search_web", '{"query": "a"}']}
    assert td.read_calls(calls, windows=True)[1][:2] == ["press ctrl+n", "press ctrl+l"]
    assert td.read_calls(calls)[1][:2] == ["press cmd+n", "press cmd+l"]
