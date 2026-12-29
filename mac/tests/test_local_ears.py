"""Hands-free voice while speech stays on the user's machines (live/local.py),
and the Calculator rules (local changes). No TCP, model or OS input."""

import array
import asyncio
import json
import math
from types import SimpleNamespace

import numpy as np
import pytest

from brain_host import as_brain_host
from freefall.brain.prompt import app_tip
from freefall.commands import parse_line
from freefall.decide.local import LocalDecider
from freefall.live import local
from freefall.live.local import RATE, LocalEars, addressed
from freefall.safety.gate import SafetyGate
from freefall.server.session import LiveStartError
from freefall.providers.fake import FakeProvider
from test_server import ack, client, send, until


@pytest.mark.parametrize(
    "text, awake, want",
    [
        ("米洛,打开计算器。", False, ("request", "打开计算器。")),
        ("小菲小菲,帮我打开备忘录,写一行字。", False, ("request", "帮我打开备忘录,写一行字。")),
        ("黑米洛,现在几点了?", False, ("request", "现在几点了?")),
        ("嘿，晓飞！停一下。", False, ("stop", "")),
        ("米洛", False, ("wake", "")),
        ("孝菲", False, ("wake", "")),
        ("消费降级了", False, ("", "")),
        ("小费给了吗", False, ("", "")),
        ("停", False, ("stop", "")),
        ("打开计算器", True, ("request", "打开计算器")),
        ("打开计算器", False, ("", "")),
        ("我们电脑上那个文件你处理了没有?", False, ("", "")),
        ("米罗打开计算器", False, ("request", "打开计算器")),
        ("小飞，打开计算器。", False, ("request", "打开计算器。")),
        ("昨天米洛来过", False, ("", "")),
        ("迷路了怎么办", False, ("", "")),
        ("米诺地尔怎么用", False, ("", "")),
        ("(音乐)", True, ("", "")),
        ("谢谢大家", False, ("", "")),
    ],
)
def test_only_what_is_said_to_freefall_counts(text, awake, want):
    assert addressed(text, awake) == want


def tone(seconds, level=9000):
    n = int(RATE * seconds)
    return array.array("h", (int(level * math.sin(i * 0.2)) for i in range(n))).tobytes()


class FakeSession:
    def __init__(self, texts, busy=False):
        self.texts, self.busy, self.log = list(texts), busy, []
        self.teach = SimpleNamespace(on=False, heard=self.taught)

    async def taught(self, text):
        self.log.append(("taught", text))

    async def transcribe(self, pcm):
        return self.texts.pop(0)

    def turn_busy(self):
        return self.busy

    async def stop(self):
        self.busy = False
        self.log.append("stop")

    async def listen(self, pcm, transcript=None):
        self.log.append(transcript)

    async def emit(self, kind, **data):
        self.log.append(kind)


def test_while_teaching_everything_said_is_the_explanation():
    async def run():
        s = FakeSession(["先点文件菜单", "(音乐)", "米洛，教完了"])
        s.teach.on = True
        ears = LocalEars(s, pause_s=0.01)
        for _ in range(3):
            await ears.hear(tone(0.5))
        await ears.close()
        assert s.log == [("taught", "先点文件菜单"), ("taught", "米洛，教完了")]

    asyncio.run(run())


def test_utterances_wake_window_and_replacing_a_running_task():
    async def run():
        s = FakeSession(["米洛", "打开计算器", "打开备忘录", "米洛，打开备忘录", "停止", "停止"])
        ears = LocalEars(s, pause_s=0.01)
        await ears.hear(tone(0.5))
        await ears.hear(tone(0.5))  # within the window: no wake word needed
        await ears.hear(tone(0.5))  # the window closed with that request
        assert s.log == ["say", "打开计算器"]
        s.busy = True
        await ears.hear(tone(0.5))
        assert s.log[2:] == ["stop", "打开备忘录"]
        s.busy = True
        await ears.hear(tone(0.5))
        await ears.hear(tone(0.5))  # nothing runs any more
        assert s.log[4:] == ["stop"]
        await ears.close()

    asyncio.run(run())


def test_the_wake_window_ends():
    async def run():
        s = FakeSession(["米洛", "打开计算器"])
        ears = LocalEars(s, pause_s=0.01)
        await ears.hear(tone(0.5))
        play(ears, quiet(9))
        await ears.hear(tone(0.5))
        assert s.log == ["say"]
        await ears.close()

    asyncio.run(run())


def play(ears, *parts):
    stream = b"".join(parts)
    step = RATE * 2 // 50  # 20 ms
    for i in range(0, len(stream), step):
        ears.feed(stream[i : i + step])


def quiet(seconds):
    return bytes(int(RATE * seconds) * 2)


def test_a_pause_does_not_cut_a_request_in_two():
    async def run():
        s = FakeSession(["米洛，打开计算器。", "算七乘以八。", "米洛，打开备忘录。", "停一下"])
        ears = LocalEars(s, pause_s=0.2)
        play(ears, quiet(1), tone(1), quiet(0.7), tone(0.3))
        await asyncio.sleep(0.05)
        assert s.log == []  # still being said
        play(ears, tone(0.7), quiet(0.7))
        await asyncio.sleep(0.4)
        assert s.log == ["打开计算器，算七乘以八。"]
        # A stop word right after the request drops all of it.
        play(ears, tone(1), quiet(0.7), tone(1), quiet(0.7))
        await asyncio.sleep(0.4)
        assert len(s.log) == 1
        # Noise after the request does not hold it back or change it.
        s.texts = ["米洛，打开备忘录。", "(咳嗽)"]
        play(ears, tone(1), quiet(0.7), tone(0.5), quiet(0.7))
        await asyncio.sleep(0.4)
        assert s.log[1:] == ["打开备忘录。"]
        await ears.close()

    asyncio.run(run())


def test_the_microphone_stream_is_cut_into_utterances():
    async def run():
        s = FakeSession(["米洛，打开计算器", "米洛，打开备忘录"])
        ears = LocalEars(s, pause_s=0.05)
        for _ in range(2):
            play(ears, quiet(1), tone(1), quiet(1))
            await asyncio.sleep(0.2)
        assert s.log == ["打开计算器", "打开备忘录"]
        await ears.close()

    asyncio.run(run())


def test_live_starts_hands_free_only_while_speech_stays_local(monkeypatch):
    async def run():
        async with client("dry-run") as (ws, s):
            with pytest.raises(LiveStartError):
                await s.live_start("local:voice")
            assert s.ears is None and (await until(ws, "live.state"))["on"] is False
            s.cfg.stt = "whisper-local"
            await send(ws, "live.start", provider="local:voice")
            state = await until(ws, "live.state")
            assert state["on"] is True and state["provider"] == "local:voice"
            assert s.ears is not None and s.live is None
            await send(ws, "live.stop")
            assert (await until(ws, "live.state"))["on"] is False
            assert s.ears is None

    asyncio.run(run())


def test_return_in_calculator_needs_no_confirmation(monkeypatch):
    as_brain_host(monkeypatch, "macos")

    async def run():
        gate = SafetyGate(decider=LocalDecider())
        calc = "com.apple.calculator"
        assert (await gate.assess(parse_line("press enter"), app=calc)).action == "allow"
        assert (await gate.assess(parse_line("press enter"), app="com.tinyspeck.slackmacgap")).action == "confirm"
        assert (await gate.assess(parse_line("press enter"))).action == "confirm"
        assert (await gate.assess(parse_line("press cmd+enter"), app=calc)).action == "confirm"

    asyncio.run(run())


def test_return_in_notepad_needs_no_confirmation(monkeypatch):
    as_brain_host(monkeypatch, "windows")

    async def run():
        gate = SafetyGate(decider=LocalDecider(), platform="windows")
        text = {"role": "document", "title": "Text editor"}
        for app, asks in [("microsoft.windowsnotepad", False), ("winword.exe", False), ("slack.exe", True), (None, True)]:
            v = await gate.assess(parse_line("press enter"), app=app, targets=[text])
            assert (v.action == "confirm") is asks, app
        assert (await gate.assess(parse_line("press enter"), app="microsoft.windowscalculator")).action == "allow"
        # Line breaks typed into the document are new lines; a command among them is still read.
        pad = {"app": "microsoft.windowsnotepad", "targets": [text]}
        assert (await gate.assess(parse_line('type "a\\nb"'), **pad)).action == "allow"
        assert (await gate.assess(parse_line('type "a\\nb"'), app="slack.exe", targets=[text])).action == "confirm"
        assert (await gate.assess(parse_line('type "a\\nb"'), app="microsoft.windowsnotepad")).action == "confirm"
        assert (await gate.assess(parse_line('type "x\\nrm -rf /"'), **pad)).action == "deny"
        # Checked again in command order: still no question, unless a key is held by then.
        line = parse_line('type "a\\nb"')
        gate.live = True
        assert (await gate.finalize(line, await gate.assess(line, **pad))).action == "allow"
        late = await gate.assess(line, **pad)
        gate.held.add("shift")
        assert (await gate.finalize(line, late)).action == "deny"
        gate.held.clear()

    asyncio.run(run())


def test_calculator_tip():
    assert app_tip("计算器") == app_tip("Calculator") and "=" in app_tip("Calculator")
    assert app_tip("备忘录") is None and app_tip(None) is None
    # Background mode: `open` leaves Calculator behind the front app, so the task's words bring the tip.
    assert app_tip("Claude", "打开计算器，算 7 乘 8") == app_tip("Safari", "Use the calculator") == app_tip("Calculator")
    assert app_tip("Claude", "打开备忘录，写上明天买菜") is None


def test_hands_free_confirmation_is_said_and_waits():
    """Someone talking to the Mac cannot click within the few seconds set in Settings."""

    async def go():
        async with client(decider="fake") as (_, s):
            asked, said = [], []

            async def request(key, kind, timeout, **data):
                asked.append((timeout, data["countdown_s"]))

            async def emit(kind, **data):
                said.append((kind, data.get("text")))

            s.request, s.emit = request, emit
            await s.ask_user("k1", "delete", "c")
            assert asked == [(60, 60)] and not said
            s.ears = object()
            try:
                await s.ask_user("k2", "delete", "c")
            finally:
                s.ears = None
            assert asked[1] == (120, 120) and said[0][0] == "say" and "允许" in said[0][1]

            # The wait is the user's time, not the task's: the task's own limit moves on by it.
            async def slow(key, kind, timeout, **data):
                await asyncio.sleep(0.2)
                return True

            s.request = slow
            before = s.waited
            async with asyncio.timeout(0.1) as s.limit:
                end = s.limit.when()
                assert await s.ask_user("k3", "delete", "c") is True
                assert 0.15 < s.limit.when() - end < 1 and s.waited - before > 0.15
            await s.ask_user("k4", "delete", "c")  # after the task: nothing left to move

    asyncio.run(go())


@pytest.mark.parametrize(
    "script, hands_free, heard",
    [
        ('say "今天是星期五，十二月二十五日。"\ndone "已告知用户今天是星期五"\n', True, ["今天是星期五，十二月二十五日。"]),
        ('say "好，我来算"\ndone "结果是五百七十九"\n', True, ["好，我来算", "结果是五百七十九"]),
        ('answer "冬天会暖和一点。"\ndone "冬天会暖和一点。"\n', True, ["冬天会暖和一点。"]),  # a card nobody looks at
        ('answer "冬天会暖和一点。"\ndone "冬天会暖和一点。"\n', False, []),
    ],
)
def test_the_answer_is_heard_once(monkeypatch, script, hands_free, heard):
    monkeypatch.setattr("freefall.server.session.get_provider", lambda *_: FakeProvider(script=[script]))
    said = []

    async def go():
        async with client(capabilities=["draw", "draw.visible"]) as (ws, s):
            s.ears = object() if hands_free else None
            await send(ws, "input.text.append", text="问一句")
            try:
                while True:
                    e = json.loads(await asyncio.wait_for(ws.recv(), 1.0))
                    if e["type"] == "say":
                        said.append(e["data"]["text"])
                    for c in e["data"].get("cmds", []) if e["type"] == "computer.commands" else []:
                        await ack(ws, c)
            except TimeoutError:
                s.ears = None

    asyncio.run(go())
    # The app reads every `say` it gets: the command line and its event are one utterance.
    assert list(dict.fromkeys(said)) == heard


# ---- the conversation goes on (ears.json)


@pytest.fixture
def people(monkeypatch):
    """What is heard is written as "who: words"; the voice is worked out from who."""
    who = []

    def print_of(_pcm, _rate):
        v = [0.0] * 4
        v["abcd".index(who.pop(0))] = 1.0
        return np.array(v), 2.0

    monkeypatch.setattr(local.speaker, "print_of", print_of)
    return who


def talk(tmp_path, people, lines, **settings):
    (tmp_path / local.FILE_NAME).write_text(json.dumps(settings))
    s = FakeSession([x[3:] for x in lines])
    s.cfg = SimpleNamespace(data_dir=str(tmp_path))
    people += [x[0] for x in lines]
    return s, LocalEars(s, pause_s=0.01)


def test_called_once_the_same_person_goes_on_without_the_name(tmp_path, people):
    async def run():
        s, ears = talk(tmp_path, people, ["a: 米洛，打开计算器", "a: 算七乘以八", "b: 晚上吃什么", "a: 嗯……", "a: 再加上九"], stay=30)
        for _ in range(3):
            await ears.hear(tone(0.5))
        play(ears, quiet(20))  # someone else's words and a pause do not close it
        for _ in range(2):
            await ears.hear(tone(0.5))
        assert [x for x in s.log if x != "live.state"] == ["打开计算器", "算七乘以八", "再加上九"] and ears.unnamed
        play(ears, quiet(31))
        s.texts, people[:] = ["打开备忘录", "米洛，打开备忘录"], ["a", "a"]
        await ears.hear(tone(0.5))
        assert "打开备忘录" not in s.log
        await ears.hear(tone(0.5))
        assert s.log[-1] == "打开备忘录" and not ears.unnamed
        await ears.close()

    asyncio.run(run())


def test_the_seconds_count_only_when_there_is_time_to_speak(tmp_path, people):
    async def run():
        s, ears = talk(tmp_path, people, ["a: 米洛，打开计算器", "a: 算七乘以八", "a: 好了"], stay=30)
        await ears.hear(tone(0.5))
        s.busy = True
        play(ears, quiet(60))
        await ears.hear(tone(0.5))  # at work: the name is needed, except to stop it
        assert s.log == ["打开计算器"] and ears.left == 30
        s.busy = False
        play(ears, quiet(5))
        await asyncio.sleep(0)
        assert ears.awake() and s.log[-1] == "live.state"
        await ears.close()

    asyncio.run(run())


def test_somebody_else_who_calls_is_listened_to_from_then_on(tmp_path, people):
    async def run():
        s, ears = talk(tmp_path, people, ["a: 米洛", "b: 米洛，几点了", "a: 打开计算器", "b: 明天呢", "b: 没事了", "b: 后天呢"], stay=30)
        for _ in range(6):
            await ears.hear(tone(0.5))
        assert [x for x in s.log if x != "live.state"] == ["say", "几点了", "明天呢", "say"]
        await ears.close()

    asyncio.run(run())


def test_any_voice_may_go_on_when_the_settings_say_so(tmp_path, people):
    async def run():
        s, ears = talk(tmp_path, people, ["a: 米洛，几点了", "b: 明天呢"], stay=30, same_voice=False)
        await ears.hear(tone(0.5))
        await ears.hear(tone(0.5))
        assert s.log == ["几点了", "明天呢"]
        await ears.close()

    asyncio.run(run())


@pytest.mark.parametrize("text, over", [("没事了", True), ("好了，没事了。", True), ("谢谢，你休息吧", True), ("That's all.", True), ("Ok, bye!", True),
                                        ("没事了就关机", False), ("好了没有", False), ("不用了，换成蓝色", False), ("休息五分钟后提醒我", False), ("say goodbye to Tom", False)])
def test_what_ends_a_conversation(text, over):
    assert bool(local.REST.match(text)) == over


def voiced(pitch, tilt, seconds=2.0):
    """A buzz through fixed resonances: enough for two different "people"."""
    t = np.arange(int(RATE * seconds)) / RATE
    y = sum(np.sin(2 * np.pi * pitch * k * t * (1 + 0.01 * np.sin(5 * t))) * k**-tilt * (1 + np.cos(k * pitch / 300)) for k in range(1, 40) if k * pitch < 7000)
    y = y * (0.6 + 0.4 * np.sin(2 * np.pi * 3 * t)) + np.random.default_rng(1).standard_normal(len(t)) * 0.01
    return (y / np.abs(y).max() * 9000).astype(np.int16).tobytes()


def test_the_voice_model_runs_and_tells_voices_apart():
    speaker = pytest.importorskip("onnxruntime") and local.speaker
    a, again, b = speaker.print_of(voiced(110, 1.0), RATE), speaker.print_of(voiced(112, 1.0, 1.2), RATE), speaker.print_of(voiced(240, 0.4), RATE)
    v = speaker.Voice()
    assert v.is_same(a)  # nobody yet
    v.learn(a, calling=True)
    assert v.is_same(again) and v.likeness(again) > v.likeness(b)
    assert speaker.print_of(bytes(100), RATE) is None and v.is_same(None)
