"""Learning mode (learn.py) and what comes out of it (lessons.py). No model, no OS input."""

import asyncio
import json
import stat
from io import BytesIO

import pytest
from PIL import Image

from freefall.config import Config
from freefall.learn import FIX_S, IDLE_S, LessonLog, begins, circled, drops, ends, fixes
from freefall.lessons import LessonStore, for_app, for_task, note, parse, steps, title
from freefall.server.session import HEADER, Session
from freefall.types import Frame
from test_brain import make
from test_protocol_spec import DEFS, FakeWS, client_says, drive

ANSWER = """名字：发日报
别的说法：写日报、交日报、发今天的日报
步骤：
1. 在微信里点左边的「文件传输助手」，右边打开对话
2. 在输入框里输入【今天的日报】
3. 按回车
做完的样子：对话里出现刚写的日报
注意：发之前先问用户"""


@pytest.mark.parametrize(
    "text, topic",
    [
        ("米洛，学习模式", ""),
        ("打开学习模式，我教你发日报。", "发日报"),
        ("我教你怎么导出表格", "导出表格"),
        ("看我做一遍", ""),
        ("你看我怎么关灯", "关灯"),
        ("跟我学", ""),
        ("打开计算器", None),
        ("学习一下这篇文章", None),
        ("看看我的邮件", None),
        ("教我怎么用表格", None),
    ],
)
def test_words_that_start_learning(text, topic):
    assert begins(text) == topic


def test_words_that_end_drop_or_correct():
    for text in ("教完了", "好了，做完了。", "就这样", "搞定", "米洛，学完了", "你学会了吗", "结束学习模式"):
        assert ends(text), text
    for text in ("点完这个再点下面那个", "这样点一下", "做完这步要等一会儿"):
        assert not ends(text), text
    for text in ("算了", "不教了", "取消", "米洛，不学了吧"):
        assert drops(text), text
    assert not drops("取消按钮别点") and not drops("取消勾选")
    for text in ("不对，要点右边那个", "第三步错了", "漏了一步", "米洛，注意别自己发"):
        assert fixes(text), text
    assert not fixes("打开计算器")


# ------------------------------------------------------------------ what was seen
def jpeg(w=1280, h=800, color="white"):
    buf = BytesIO()
    Image.new("RGB", (w, h), color).save(buf, "JPEG")
    return buf.getvalue()


def shot(at=(640, 400)):
    return Frame(jpeg(), 1280, 800, 0.0), at


def lines(log):
    return [x.text for x in log.lines]


def test_clicks_typing_and_talk_in_order():
    now = [0.0]
    log = LessonLog(lambda: now[0])
    log.saw({"what": "app", "app": "微信", "bundle": "com.tencent.xinWeChat"})
    log.saw({"what": "click", "label": "搜索（输入框）", "app": "微信"}, shot())
    log.said("搜一下文件传输助手")
    log.saw({"what": "type", "label": "搜索", "text": "文件"})
    log.saw({"what": "type", "label": "搜索", "text": "文件传输助手"})
    log.saw({"what": "type", "label": "搜索", "text": ""})  # sent: the field is empty again
    log.saw({"what": "key", "label": "回车"})
    log.saw({"what": "key", "label": "回车"})
    now[0] = 1.0
    log.saw({"what": "click", "label": "报表.xlsx", "app": "访达"}, shot())
    log.saw({"what": "double", "label": "报表.xlsx", "app": "访达"}, shot())
    log.saw({"what": "scroll"})
    log.saw({"what": "scroll"})
    log.saw({"what": "click", "app": "访达"}, shot())
    log.saw({"what": "click", "app": "访达"}, shot(None))
    assert lines(log) == [
        "到了「微信」",
        "点「搜索（输入框）」",
        "用户说：搜一下文件传输助手",
        "在「搜索」里输入「文件传输助手」",
        "按 回车",
        "到了「访达」",
        "双击「报表.xlsx」",
        "滚动",
        "点红圈的地方",
        "点看不出是哪里",
    ]
    assert list(log.apps.values()) == ["微信", "访达"]


def test_secrets_are_not_written_down():
    log = LessonLog()
    log.saw({"what": "type", "label": "密码", "text": "hunter22"})
    log.saw({"what": "type", "label": "口令框"})
    log.saw({"what": "type", "label": "备注", "text": "密码是 abcd1234"})
    log.saw({"what": "type", "label": "号码", "text": "4111 1111 1111 1111"})
    assert all("没看内容" in x for x in lines(log)) and len(log.lines) == 4


def test_a_long_lesson_sends_few_pictures_but_every_step():
    log = LessonLog()
    for i in range(60):
        log.saw({"what": "click", "label": "" if i % 2 else f"第{i}个"}, shot())
    text, images = log.message("点很多下", Frame(jpeg(), 1280, 800, 0.0))
    assert len(images) == 20 and text.count("\n- ") == 61
    assert text.startswith("用户说要教的是：点很多下\n") and text.endswith("做完时的画面（图20）")
    assert max(images[0].width, images[0].height) == 1000


def test_the_ring_is_where_the_click_was():
    out = circled(*shot((320, 200)))
    im = Image.open(BytesIO(out.jpeg)).convert("RGB")
    x, y = 250, 156  # 1280 -> 1000
    r, g, b = im.getpixel((x + 18, y))
    assert r > 180 and g < 110 and b < 110
    assert min(im.getpixel((x, y))) > 230 and min(im.getpixel((800, 500))) > 230


# ------------------------------------------------------------------ what is kept
def test_an_answer_becomes_a_lesson():
    text = parse("好的：\n" + ANSWER.replace("名字：", "**名字**："), ["微信", "微信"])
    assert title(text) == "发日报" and steps(text) == 3
    assert "应用：微信\n步骤：" in text
    assert "应用：微信\n" in parse(ANSWER, ["系统设置", "微信"])
    vague = parse(ANSWER.replace("写日报、", "发日报、打开微信、用微信、微信、写日报、").replace("按回车", "按 * 号"), ["微信"])
    assert "别的说法：写日报、交日报、发今天的日报\n" in vague and "按 * 号" in vague
    named = parse(ANSWER, ["微信"], "交日报给老板")
    assert title(named) == "交日报给老板" and "别的说法：发日报、写日报、" in named
    assert title(parse(ANSWER, ["微信"], "一个特别特别特别长的说法放不下")) == "发日报"
    assert parse("没看懂") is None
    assert parse("名字：发日报\n做完的样子：好了") is None
    assert parse(ANSWER.replace("【今天的日报】", "密码是 abcd1234")) is None


def test_the_store_is_private_and_a_new_version_takes_the_place_of_the_old(tmp_path):
    store = LessonStore.in_data_dir(tmp_path / "data")
    assert store.all() == []
    first = store.keep(parse(ANSWER, ["微信"]))
    store.keep(parse(ANSWER.replace("名字：发日报", "名字：关灯").replace("日报", "灯"), ["家庭"]))
    again = store.keep(parse(ANSWER.replace("按回车", "点「发送」"), ["微信"]))
    assert [title(x.text) for x in store.all()] == ["发日报", "关灯"]
    assert "点「发送」" in store.all()[0].text and again.id != first.id
    assert stat.S_IMODE(store.path.stat().st_mode) == 0o600
    renamed = store.keep(parse(ANSWER.replace("名字：发日报", "名字：交日报"), ["微信"]), again)
    assert [x.id for x in store.all()][0] == renamed.id and len(store.all()) == 2
    store.path.write_text("not json")
    assert store.all() == []


def test_a_request_finds_the_lesson_it_sounds_like(tmp_path):
    store = LessonStore.in_data_dir(tmp_path)
    store.keep(parse(ANSWER, ["微信"]))
    store.keep(parse(ANSWER.replace("名字：发日报", "名字：导出销售表").replace("写日报、交日报、发今天的日报", "导表"), ["Numbers"]))
    all_ = store.all()

    def found(request):
        return [title(x.text) for x in for_task(request, all_)]

    assert found("把今天的日报发了") == ["发日报"]
    assert found("帮我写日报") == ["发日报"]
    assert found("把销售表导出来给我") == ["导出销售表"]
    assert found("打开计算器") == [] and found("看看今天的天气") == []
    assert [title(x.text) for x in for_app("微信.app", all_)] == ["发日报"]
    assert for_app("微信读书", all_) == []
    assert note([]) is None and "不等于用户同意发送" in note(for_task("发日报", all_))


# ------------------------------------------------------------------ the whole way through a session
def session(tmp_path, answer=ANSWER, **cfg):
    ws = FakeWS()
    s = Session(Config(provider="fake:demo", decider="fake", stt="fake:search", data_dir=str(tmp_path), **cfg), ws)
    asked = []

    async def ask(how, text, images):
        asked.append((how, text, images))
        if isinstance(answer, Exception):
            raise answer
        return answer

    s.teach.ask = ask
    return s, ws, asked


async def ready(s):
    create = {**DEFS["SessionCreate"]["examples"][0], "capabilities": ["learn"]}
    await s.create(create)
    s.media(HEADER.pack(1, 0.5, 17) + jpeg(128, 96))


def said(ws):
    return [e["data"]["text"] for e in ws.text if e["type"] == "say"]


def states(ws):
    out = []
    for e in ws.text:
        if e["type"] == "learn.state" and out[-1:] != [e["data"]["state"]]:
            out.append(e["data"]["state"])
    return out


def test_teach_once_and_the_next_task_knows(tmp_path):
    async def run():
        s, ws, asked = session(tmp_path)
        await ready(s)
        sent = []
        await client_says(s, "input.text.append", sent, text="学习模式，我教你发日报")
        assert s.teach.on and not s.turn_busy()
        await client_says(s, "learn.saw", sent, what="app", app="访达", bundle="com.apple.finder")
        await client_says(s, "learn.saw", sent, what="app", app="微信", bundle="com.tencent.xinWeChat")
        await client_says(s, "learn.saw", sent, what="click", label="文件传输助手", app="微信", x=200, y=100, at=0.6)
        await s.listen(b"", transcript="先点这个，点完就能打字了")
        with pytest.raises(ValueError, match="正在教"):
            await s.start("打开计算器", relayed=True)
        await s.listen(b"", transcript="教完了")
        await s.teach.writing
        assert states(ws) == ["watching", "writing", "off"]
        assert said(ws)[-1] == "学会了，发日报，一共3步。哪里不对现在告诉我。"
        how, text, images = asked[0]
        assert "用户说要教的是：发日报" in text and "点「文件传输助手」（图1）" in text and "用户说：先点这个" in text
        assert len(images) == 2 and not [e for e in ws.text if e["type"] == "task.updated"]
        kept = json.loads((tmp_path / "lessons.json").read_text())["lessons"]
        assert "应用：微信\n" in kept[0]["text"]

        # A correction right after changes it in place.
        await client_says(s, "input.text.append", sent, text="不对，第三步要点发送")
        await s.teach.writing
        assert "用户的更正：不对，第三步要点发送" in asked[1][1] and said(ws)[-1].startswith("改好了")
        assert len(s.lessons.all()) == 1

        await client_says(s, "client.state", sent, held=[], frontmost_app=None, pointer={"x": 1, "y": 1})
        await client_says(s, "input.text.append", sent, text="把日报发了")
        b = await planning(s)
        assert any("教过你的做法" in h and "发日报" in h for h in b.hints)
        assert any("教过你的做法" in h for h in b.private_hints)
        await drive(s, ws, sent, lambda ev: ev["type"] == "task.updated" and ev["data"]["state"] in ("done", "stopped"))
        await s.close()

    asyncio.run(run())


async def planning(s):
    async with asyncio.timeout(5):
        while s.planning is None:
            await asyncio.sleep(0)
    return s.planning


def test_dropping_it_or_doing_nothing_keeps_nothing(tmp_path):
    async def run():
        s, ws, asked = session(tmp_path)
        await ready(s)
        sent = []
        await client_says(s, "input.text.append", sent, text="看我做一遍")
        await client_says(s, "learn.saw", sent, what="click", label="文件", app="访达")
        await client_says(s, "input.text.append", sent, text="算了")
        assert not s.teach.on and "都没有留下" in said(ws)[-1]
        await client_says(s, "input.text.append", sent, text="学习模式")
        await client_says(s, "input.text.append", sent, text="教完了")
        assert said(ws)[-1] == "没看到你动手，这次没学。" and states(ws)[-1] == "off"
        await client_says(s, "input.text.append", sent, text="学习模式")
        await client_says(s, "computer.input.nack", sent, scope="escape", cmd_ids=[], released=[])
        assert not s.teach.on and not asked and not (tmp_path / "lessons.json").exists()
        await s.close()

    asyncio.run(run())


@pytest.mark.parametrize("answer", ["没看懂", RuntimeError("no model")])
def test_when_nothing_was_understood_it_says_so(tmp_path, answer):
    async def run():
        s, ws, _ = session(tmp_path, answer)
        await ready(s)
        sent = []
        await client_says(s, "input.text.append", sent, text="学习模式")
        await client_says(s, "learn.saw", sent, what="click", label="文件", app="访达")
        await client_says(s, "input.text.append", sent, text="教完了")
        await s.teach.writing
        assert "没记下来" in said(ws)[-1] and states(ws)[-1] == "off" and s.lessons.all() == []
        await s.close()

    asyncio.run(run())


def test_it_ends_by_itself_when_nothing_happens(tmp_path):
    async def run():
        s, ws, _ = session(tmp_path)
        await ready(s)
        now = [100.0]
        s.teach.clock = lambda: now[0]
        await s.teach.begin("")
        s.teach.saw({"what": "click", "label": "文件", "app": "访达"})
        watch = s.teach.watch
        now[0] += IDLE_S + 1
        async with asyncio.timeout(5):
            await watch
            await s.teach.writing
        assert not s.teach.on and len(s.lessons.all()) == 1
        await s.close()

    asyncio.run(run())


def test_an_app_that_cannot_watch_says_so(tmp_path):
    async def run():
        s, ws, _ = session(tmp_path)
        await s.create(DEFS["SessionCreate"]["examples"][0])
        await client_says(s, "input.text.append", [], text="学习模式")
        assert not s.teach.on and "学不了" in said(ws)[-1]
        await s.close()

    asyncio.run(run())


def test_the_picture_is_from_before_the_click(tmp_path):
    async def run():
        s, _, _ = session(tmp_path)
        await ready(s)
        s.media(HEADER.pack(1, 2.0, 18) + jpeg(128, 96, "black"))
        assert s.teach._before(1.0).seq == 17 and s.teach._before(3.0).seq == 18
        assert s.teach._before(0.1).seq == 17 and s.teach._before(None).seq == 18
        s.frames_held = ("resting", 1.0)
        assert s.teach._before(3.0) is None
        await s.close()

    asyncio.run(run())


def test_a_task_that_needed_correcting_leaves_a_lesson(tmp_path):
    async def run():
        s, ws, asked = session(tmp_path)
        t = s.teach
        now = [0.0]
        t.clock = lambda: now[0]
        t.task_began("把日报发了")
        t.task_ended(True, ["click"], ["微信"])
        assert not asked and t.writing is None
        t.task_began("把日报发了")
        t.task_ended(False, [], [])
        t.task_began("不对，是发给文件传输助手")
        t.task_ended(True, ["click 1 2 (ok)"], ["微信"])
        await t.writing
        assert "任务：把日报发了\n用户后来说：不对，是发给文件传输助手" in asked[0][1] and "click 1 2 (ok)" in asked[0][1]
        assert len(s.lessons.all()) == 1 and not said(ws) and t.last is None  # quietly
        t.task_began("把日报发了")
        now[0] = FIX_S + 1
        t.task_began("不对，换一个")
        t.task_ended(True, [], [])
        assert len(asked) == 1
        await s.close()

    asyncio.run(run())


def test_what_was_taught_in_an_app_comes_up_there(tmp_path):
    brain = make(['say "hi"\n', 'done "ok"\n'])[0]
    seen = []
    brain.app_lessons = lambda app: seen.append(app) or f"[教过：{app}]"
    brain.app_notes = None
    brain.frontmost_app = lambda: "微信"
    asyncio.run(brain.run("看看消息"))
    assert seen == ["微信"] and brain.hints.count("[教过：微信]") == 1 and "[教过：微信]" in brain.private_hints
