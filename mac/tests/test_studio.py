"""Pictures and films (studio.py): what the app is asked to make. No service, model or screen."""

import asyncio
import json

import pytest

from freefall import studio


def ask(tmp_path, name="picture", **args):
    sent = []

    async def emit(kind, **data):
        sent.append((kind, data))

    r = asyncio.run(studio.Maker(emit, tmp_path).call_tool(name, args))
    return r, sent


def test_a_picture_is_asked_for_and_its_place_is_told(tmp_path):
    r, sent = ask(tmp_path, title="春风/十里", prompt='A sign that says "春风十里"', shape="tall")
    kind, d = sent[0]
    assert kind == "work" and (d["what"], d["shape"], d["large"]) == ("image", "tall", False) and d["title"].startswith("春风 十里 ") and "picture" not in d
    assert f"{tmp_path / d['title']}.png" in r.content[0].text and "NOT ready" in r.content[0].text and not r.isError


def test_the_last_picture_is_changed_or_begins_to_move(tmp_path):
    assert ask(tmp_path, title="a", prompt="red", change="last")[0].isError
    (tmp_path / "old.png").write_bytes(b"x")
    assert ask(tmp_path, title="a", prompt="red", change="last")[1][0][1]["picture"] == str(tmp_path / "old.png")
    d = ask(tmp_path, "film", title="a", prompt="it walks", start=str(tmp_path / "old.png"), seconds=60)[1][0][1]
    assert (d["what"], d["seconds"], d["shape"], d["picture"]) == ("video", 15.0, "wide", str(tmp_path / "old.png"))


@pytest.mark.parametrize("args", [{"title": "a"}, {"title": "a", "prompt": "b", "change": "/etc/passwd"}, {"title": "a", "prompt": "b", "change": "/no/such.png"}])
def test_nothing_is_made_of_what_is_no_picture(tmp_path, args):
    r, sent = ask(tmp_path, **args)
    assert r.isError and not sent


def test_the_tools_are_there_only_when_switched_on(tmp_path):
    assert studio.tools(tmp_path, None) == {}
    (tmp_path / "helpers.json").write_text(json.dumps({"studio": {"url": "http://127.0.0.1:19132/v1"}}))
    (tmp_path / "helpers.json").chmod(0o600)
    assert set(studio.tools(tmp_path, None)) == {"picture", "film"}
