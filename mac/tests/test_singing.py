"""Local change: the assistant sings (singing.py)."""

import asyncio
import json

from freefall import helpers, singing
from freefall.commands import Command, LineParser


def sing(tmp_path, args, **settings):
    (tmp_path / helpers.FILE_NAME).write_text(json.dumps(settings), encoding="utf-8")
    sent = []

    async def emit(kind, **data):
        sent.append((kind, data))

    async def go():
        tool = singing.tools(tmp_path, emit).get("sing")
        return None if tool is None else await helpers.Belt(tmp_path).call(tool, args)

    return asyncio.run(go()), sent


ON = {"singing": {"url": "http://127.0.0.1:19131/v1"}}


def test_it_only_sings_when_the_settings_say_so(tmp_path):
    assert sing(tmp_path, {"lyrics": "la"}) == (None, [])


def test_the_app_gets_the_song(tmp_path):
    (text, failed), sent = sing(tmp_path, {"title": " 晚 风 ", "lyrics": "[Verse]\n一\n二", "style": "ballad", "seconds": "x", "language": "ZH"}, **ON)
    assert not failed and "晚 风" in text
    assert sent == [("song", {"title": "晚 风", "lyrics": "[Verse]\n一\n二", "style": "ballad", "seconds": 20, "language": "zh"})]


def test_many_lines_get_the_time_they_need(tmp_path):
    _, sent = sing(tmp_path, {"lyrics": "\n".join("abcdefghijkl"), "seconds": 20}, **ON)
    assert sent[0][1]["seconds"] == 74 and sent[0][1]["title"] == "a"
    _, sent = sing(tmp_path, {"lyrics": "a", "seconds": 9999}, **ON)
    assert sent[0][1]["seconds"] == singing.MAX_SECONDS


def test_without_words_nothing_is_sung(tmp_path):
    (text, failed), sent = sing(tmp_path, {"lyrics": "[Chorus]\n \n"}, **ON)
    assert failed and "lyrics" in text and sent == []


def lines(text, **kw):
    p = LineParser(width=100, height=100, **kw)
    return [(c.verb, c.args) if isinstance(c, Command) else c.reason for c in p.feed(text) + p.flush()]


def test_the_word_tool_may_be_left_out():
    asked = ("tool", {"name": "sing", "values": {"title": "a", "lyrics": "一\n二"}})
    for line in ('sing {"title": "a", "lyrics": "一\\n二"}', 'tool sing {"title": "a", "lyrics": "一\\n二"}', '```sing {"title": "a", "lyrics": "一\\n二"}```'):
        assert lines(line.removesuffix("```"), tools={"sing": 1}) == [asked]
    assert lines('sing {"title": broken}', tools=["sing"])[0].startswith("the arguments of tool are not valid JSON")


def test_only_a_connected_tool_with_arguments_counts():
    assert lines('sing {"title": "a"}') == []  # not connected
    assert lines("sing a song for the user", tools=["sing"]) == []  # prose
    assert lines('open {"a": 1}', tools=["open"])[0][0] == "open"  # a command keeps its own meaning


def cover(tmp_path, args, monkeypatch, files=(), number=""):
    (tmp_path / helpers.FILE_NAME).write_text(json.dumps(ON), encoding="utf-8")
    asked, sent = [], []

    def mdfind(cmd, **_kw):
        asked.append(cmd[-1])
        return type("Out", (), {"stdout": "\0".join(str(tmp_path / f) for f in files).encode()})

    async def emit(kind, **data):
        sent.append((kind, data))

    async def go():
        return await helpers.Belt(tmp_path).call(singing.tools(tmp_path, emit)["cover"], args)

    for f in files:
        (tmp_path / f).parent.mkdir(parents=True, exist_ok=True)
        (tmp_path / f).write_bytes(b"x" * (len(f) + 1))
    monkeypatch.setattr(singing.subprocess, "run", mdfind)
    monkeypatch.setattr(singing, "sung_before", lambda _url, _title: number)
    (text, failed) = asyncio.run(go())
    return text, failed, [d for k, d in sent if k == "song"], asked


def test_a_named_song_is_found_among_the_files(tmp_path, monkeypatch):
    files = ("稻香村广告.mp3", "周杰伦 - 稻香.mp3", "翻弹/稻香.wav", "周杰伦 - 稻香.ncm", "Library/稻香.mp3")
    text, failed, sent, asked = cover(tmp_path, {"title": "稻香", "artist": "周杰伦"}, monkeypatch, files)
    assert not failed and sent == [{"title": "稻香", "lyrics": "", "style": "", "seconds": 0, "language": "", "cover": str(tmp_path / files[1])}]
    assert '"*稻香*"cd' in asked[0]
    _, _, sent, _ = cover(tmp_path, {"title": "稻香"}, monkeypatch, files)
    assert sent[0]["cover"] == str(tmp_path / files[2])


def test_a_title_cannot_change_the_question(tmp_path, monkeypatch):
    usual = cover(tmp_path, {"title": "a"}, monkeypatch)[3][0]
    odd = cover(tmp_path, {"title": 'a" || kMDItemFSName == "*\\'}, monkeypatch)[3][0]
    assert odd.count('"') == usual.count('"') and "\\" not in odd


def test_a_song_that_is_not_here_is_said_to_be_missing(tmp_path, monkeypatch):
    text, failed, sent, _ = cover(tmp_path, {"title": "稻香"}, monkeypatch, ("周杰伦 - 稻香.ncm",))
    assert failed and sent == [] and "protected" in text and "playing true" in text
    text, failed, sent, _ = cover(tmp_path, {"title": "晴天"}, monkeypatch)
    assert failed and sent == [] and "no sound file" in text
    _, failed, sent, _ = cover(tmp_path, {"title": "晴天"}, monkeypatch, number="0123456789ab")
    assert not failed and sent[0]["cover"] == "id:0123456789ab"
    assert cover(tmp_path, {}, monkeypatch)[1]


def test_what_is_playing_now(tmp_path, monkeypatch):
    _, failed, sent, asked = cover(tmp_path, {"title": "晴天", "playing": True}, monkeypatch)
    assert not failed and asked == [] and (sent[0]["cover"], sent[0]["seconds"]) == ("playing", 0)
    _, _, sent, _ = cover(tmp_path, {"playing": "true", "seconds": 9999}, monkeypatch)
    assert sent[0]["seconds"] == singing.LISTEN_MAX and sent[0]["title"] == ""


def test_only_the_users_own_server_is_asked():
    assert singing.sung_before("http://example.com/v1", "a") == ""


def test_the_model_reads_all_of_when_to_use_it(tmp_path):
    """It once clicked around for a song name it did not know: the part that says not to was cut off."""
    (tmp_path / helpers.FILE_NAME).write_text('{"singing": {"url": "http://127.0.0.1:1/v1"}}')
    hint = helpers.tools_hint(singing.tools(tmp_path, None))
    for text in ("never look for it on the screen", "放歌, 播放", "never translated", "do not open a music app"):
        assert text in hint
