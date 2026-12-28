"""WorkBuddy 会员、火山和百炼的套餐。程序是假的：读一行问题，照着剧本回话。"""

import asyncio
import json
import sys

import pytest

from freefall.commands import NORM1000
from freefall.config import Config
from freefall.providers import get_provider, workbuddy
from freefall.providers.base import Message, ProviderError
from freefall.providers.openai_compatible import build_payload  # noqa: F401  (the module the plans share)
from freefall.types import Frame

FAKE = """
import json, sys, time
q = json.loads(sys.stdin.readline())["message"]["content"]
out = lambda m: print(json.dumps(m), flush=True)
event = lambda e: out({"type": "stream_event", "event": e})
out({"type": "system", "subtype": "init"})
what = q[-1]["text"]
if "TOOL" in what:
    event({"type": "content_block_start", "content_block": {"type": "tool_use", "name": "Bash"}})
elif "REFUSED" in what:
    out({"type": "result", "is_error": True, "errors": ["400 model [x] is not allowed for user type [personal_free_user]"]})
elif "LOGIN" in what:
    out({"type": "result", "is_error": True, "errors": ["401 Authentication required. Please use /login"]})
elif "WHOLE" in what:
    out({"type": "result", "result": "say hi", "usage": {}})
else:
    event({"type": "content_block_delta", "delta": {"type": "thinking_delta", "thinking": "hm"}})
    for t in (f"click {len(q)} ", "20\\n"):
        event({"type": "content_block_delta", "delta": {"type": "text_delta", "text": t}})
    event({"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"input_tokens": 9, "output_tokens": 3}})
    event({"type": "message_stop"})
time.sleep(30)
"""


def _jpeg(w=1280, h=800):
    import io

    from PIL import Image

    out = io.BytesIO()
    Image.new("RGB", (w, h)).save(out, "JPEG")
    return Frame(jpeg=out.getvalue(), width=w, height=h, t=0.0)


def _ask(*texts, images=(), vendor="workbuddy-ai"):
    async def run():
        p = workbuddy.WorkBuddyProvider("m", vendor=vendor, argv=[sys.executable, "-c", FAKE])
        await p.warm()
        said = []
        try:
            for t in texts:
                said.append("".join([d async for d in p.stream([Message("system", "S"), Message("user", t)], images=images)]))
            return said, p.timing
        finally:
            await workbuddy.close_all()

    return asyncio.run(asyncio.wait_for(run(), 20))


def test_one_run_per_turn_and_no_wait_for_its_goodbye():
    said, timing = _ask("one", "two", images=[_jpeg()])  # the fake stays for 30 s after its answer
    assert said == ["click 2 20\n"] * 2 and (timing.input_tokens, timing.output_tokens) == (9, 3)
    assert _ask("WHOLE")[0] == ["say hi"]


@pytest.mark.parametrize("what, status", [("TOOL", None), ("REFUSED", 403), ("LOGIN", 401)])
def test_a_tool_or_a_refusal_ends_the_turn(what, status):
    with pytest.raises(ProviderError) as e:
        _ask(what)
    assert e.value.status == status


def test_the_chinese_app_uses_its_own_sign_in(monkeypatch):
    monkeypatch.setenv("CODEBUDDY_API_KEY", "ck_secret")
    monkeypatch.setattr(workbuddy, "find", lambda vendor: ("/usr/bin/true", "script"))
    p, other = get_provider("workbuddy:", Config()), get_provider("workbuddy-ai:", Config())
    assert (p.name, other.name) == ("workbuddy:mimo-v2.6-pro", "workbuddy-ai:fast-model")
    assert get_provider("workbuddy:auto", Config()).model == p.model  # what the settings held before
    assert p._command()[-2:] == ["--effort", "low"] and "--effort" not in other._command()
    env = workbuddy._env("/usr/bin/true", "workbuddy")
    assert env["CODEBUDDY_INTERNET_ENVIRONMENT"] == "internal" and "CODEBUDDY_API_KEY" not in env
    assert "登录 WorkBuddy" in str(p._refused("401 Authentication required"))


SERVER = """
import json, os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class H(BaseHTTPRequestHandler):
    log_message = lambda *a: None
    def go(self, body, kind="text/event-stream"):
        assert self.headers["Authorization"] == "Bearer " + os.environ["CODEBUDDY_GATEWAY_PASSWORD"]
        self.send_response(200); self.send_header("Content-Type", kind); self.end_headers()
        self.wfile.write(body.encode()); self.wfile.flush()
    def do_POST(self):
        q = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path.endswith("connect"):
            return self.go('{"connectionId": "c"}', "application/json")
        assert self.headers["acp-connection-id"] == "c"
        if q["method"] == "session/new":
            ok = ANSWER == "already"
        elif q["method"] == "authenticate":
            assert q["params"] == {"methodId": "internal"} and ANSWER != "already"
            self.go("data: " + json.dumps({"method": "_auth", "params": {"authUrl": "https://example.cn/login"}}) + "\\n\\n")
            ok = ANSWER == "yes"
            return self.wfile.write(("data: " + json.dumps({"id": q["id"], "result" if ok else "error": {}}) + "\\n\\n").encode())
        else:
            ok = True
        self.go("data: " + json.dumps({"id": q["id"], "result" if ok else "error": {}}) + "\\n\\n")
s = ThreadingHTTPServer(("127.0.0.1", 0), H)
print("  CodeBuddy\\n\\n  Endpoint    http://127.0.0.1:%d" % s.server_port, flush=True)
s.serve_forever()
"""


@pytest.mark.parametrize(
    "answer, said",
    [("yes", ["page https://example.cn/login", "ok"]), ("no", ["page https://example.cn/login", "error"]), ("already", ["ok"])],
)
def test_signing_in_is_left_to_its_own_program(monkeypatch, tmp_path, capsys, answer, said):
    from freefall import cli

    script = tmp_path / "codebuddy.py"
    script.write_text(SERVER.replace("ANSWER", repr(answer)))
    monkeypatch.setattr(workbuddy, "find", lambda vendor: (sys.executable, str(script)))
    assert cli.main(["workbuddy-login"]) == (1 if answer == "no" else 0)
    out = capsys.readouterr().out.splitlines()
    assert out[:-1] == said[:-1] and out[-1].startswith(said[-1])


@pytest.mark.parametrize(
    "spec, key, host, off",
    [
        ("ark-plan:doubao-seed-2.2-turbo", "ARK_PLAN_API_KEY", "ark.cn-beijing.volces.com/api/plan/v3", {"thinking": {"type": "disabled"}}),
        ("bailian-plan:qwen4-35b-a3b", "BAILIAN_PLAN_API_KEY", "token-plan.cn-beijing.maas.aliyuncs.com", {"enable_thinking": False}),
    ],
)
def test_the_plans_get_a_square_picture_and_do_not_think_first(monkeypatch, spec, key, host, off):
    monkeypatch.setenv(key, "sk")
    p = get_provider(spec, Config())
    assert host in p.base_url and p.headers()["authorization"] == "Bearer sk" and p.coordinate_space == NORM1000
    body = p.payload([Message("user", "Screenshot: 1280x800 px")], [_jpeg()], 100)
    assert body.items() >= off.items() and "1000x1000" in json.dumps(body["messages"])
    p.reasoning_effort = "high"  # asked as the expert it may think
    assert not body.keys() - p.payload([Message("user", "x")], [], 100).keys() - off.keys()
    assert not off.keys() & p.payload([Message("user", "x")], [], 100).keys()
