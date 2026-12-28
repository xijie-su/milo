#!/usr/bin/python3 -I
"""米洛传话程序：每台电脑各跑一个，替别的设备把一件事交给这台电脑的米洛，或者转给下一台。

~/.freefall/relay.json   {"name": "笔记本", "next": {"台式机": "/Users/…/desktop.sock"}, "phone": "手机", "key_sha256": "…"}
                         排在后面的那台写 "up": {"path": "…/laptop.sock", "names": ["笔记本", "手机"]}，才能往回派
~/.freefall/relay.sock   本机和下一台用：一行 JSON 进、一行 JSON 出（文件夹 0700，只有本人能连）
~/.freefall/relay-net.sock  手机用：HTTP POST，必须带密钥（这里只存密钥的 sha256）

手机不能从外面连进去，所以反过来：手机上的米洛开着时一直来问“有活吗”（inbox），做的过程用 report 报回来。

只用系统自带的 python3，不装任何东西。
"""
import asyncio
import glob
import hashlib
import hmac
import json
import os
import re
import subprocess
import sys
import time

HOME = os.path.expanduser("~/.freefall")
CONF = json.load(open(HOME + "/relay.json", encoding="utf-8"))
NAME, NEXT, KEY = CONF["name"], CONF.get("next", {}), CONF.get("key_sha256", "")
PHONE = CONF.get("phone", "")
UP = CONF.get("up", {})  # 往回派：前一台，以及它那边的手机
MAX_WAIT = 45
MAX_TASK = 4000


class Bad(Exception):
    pass


def log(*parts):
    print(time.strftime("%F %T"), *parts, flush=True)


async def line(path, request, timeout):
    reader, writer = await asyncio.wait_for(asyncio.open_unix_connection(path, limit=1 << 20), 5)
    try:
        writer.write(json.dumps(request).encode() + b"\n")
        await writer.drain()
        return json.loads(await asyncio.wait_for(reader.readline(), timeout) or b"{}")
    finally:
        writer.close()


async def brain(op, **args):
    """问本机米洛的大脑。没开返回 None。"""
    for path in sorted(glob.glob(HOME + "/control-*.sock"), key=os.path.getmtime, reverse=True)[:6]:
        try:
            answer = await line(path, dict(op=op, **args), 30)
        except (OSError, ValueError, asyncio.TimeoutError):
            continue
        if answer.get("offline"):
            continue
        if answer.get("error"):
            raise Bad(say(answer["error"]))
        return answer.get("value")
    return None


def say(error):
    if "busy" in error:
        return NAME + "的米洛正在忙别的事"
    if "consent" in error or "drive" in error:
        return NAME + "的米洛没有打开“接管”权限"
    return NAME + "的米洛说：" + error[:200]


async def awake():
    """米洛没开就打开它，最多等 25 秒。"""
    if await brain("tasks") is not None:
        return
    log("米洛没开，正在打开")
    subprocess.run(["/usr/bin/open", "-g", "-b", os.environ.get("MILO_BUNDLE_ID", "io.github.milo.assistant")], check=False)
    for _ in range(50):
        await asyncio.sleep(0.5)
        if await brain("tasks") is not None:
            return
    raise Bad(NAME + "上的米洛没有打开")


VERBS = {"press": "按", "click": "点", "double": "双击", "type": "输入", "open": "打开", "drag": "拖动", "hold": "按住"}
ROLES = {"button": "按钮", "link": "链接", "menu item": "菜单项", "menuitem": "菜单项", "checkbox": "勾选框", "textfield": "输入框"}
KEYS = {"cmd": "⌘", "shift": "⇧", "option": "⌥", "control": "⌃", "return": "回车", "delete": "删除键", "backspace": "删除键", "escape": "Esc", "space": "空格"}


def plain(summary):
    """要确认的那一步，换成看得懂的中文：press cmd+delete -> 按 ⌘+删除键。认不出的部分原样留着。"""
    verb, _, rest = summary.partition(" ")
    if verb not in VERBS:
        return summary
    inside = re.search(r'\(\s*([a-z ]+?)\s*"(.*)"', rest)
    if inside and (inside[1] in ROLES or verb != "press"):
        return "%s%s“%s”" % (VERBS[verb], ROLES.get(inside[1], ""), inside[2])
    if verb == "press":
        keys, _, more = rest.partition(" ")
        rest = "+".join(KEYS.get(k, k) for k in keys.split("+")) + ("（光标在“%s”里）" % inside[2] if inside else " " + more if more else "")
    return VERBS[verb] + " " + rest.replace("(replaces all the text there)", "（原来写的文字会全部没了）")


def told(task):
    """一件事现在怎样了。"""
    out = dict(device=NAME, id=task["task_id"], result=(task.get("notes") or [""])[-1][:4000])
    if "was not confirmed" in out["result"]:
        out["result"] = "这一步要你同意才能做，你没有同意或者没来得及点，所以停下了"
    if task.get("confirm"):
        return dict(out, state="confirm", confirm=dict(task["confirm"], summary=plain(task["confirm"]["summary"])))
    return dict(out, state={None: "running", "completed": "done"}.get(task.get("outcome"), task.get("outcome")))


async def wait(task_id, seconds):
    end = time.monotonic() + min(MAX_WAIT, max(0, float(seconds or 0)))
    while True:
        task = await brain("task_status", id=task_id)
        if task is None:
            raise Bad(NAME + "上的米洛中途关掉了")
        now = told(task)
        if now["state"] != "running" or time.monotonic() >= end:
            return now
        await asyncio.sleep(0.3)


async def local(req):
    op = req.get("op")
    if op == "run":
        text = str(req.get("task") or "").strip()
        if not text or len(text) > MAX_TASK:
            raise Bad("要做的事是空的，或者太长")
        await awake()
        task = await brain("run_task", text=text, relayed=True)
        log("开始", task["task_id"])
        return await wait(task["task_id"], req.get("wait"))
    if op == "wait":
        return await wait(int(req["id"]), req.get("wait"))
    if op == "answer":
        yes = req.get("approved") is True
        done = await brain("confirm", confirm_id=str(req["confirm_id"]), approved=yes)
        log("允许" if yes else "不允许", "" if done else "（问题已经关了，没用上）")
        return dict(device=NAME, answered=bool(done))
    if op == "stop":
        await brain("stop")
        return dict(device=NAME, state="stopped")
    raise Bad("不认识的请求")


class Phone:
    """手机的信箱。一次只放一件事。"""

    PICKUP_S = 20  # 这么久没来领，就算没接到
    LOST_S = 100  # 做到一半这么久没消息，就算断了

    def __init__(self):
        self.job = None
        self.seen = -1e9
        self.asking = 0
        self.changed = asyncio.Event()

    def ready(self):
        return self.asking > 0 or time.monotonic() - self.seen < 15

    def touch(self):
        self.changed.set()
        self.changed = asyncio.Event()

    async def until(self, end):
        """等到有变化，或者到点。"""
        try:
            await asyncio.wait_for(self.changed.wait(), max(0.0, min(end - time.monotonic(), 5)))
        except asyncio.TimeoutError:
            pass

    # ---- 手机这边

    async def inbox(self, req):
        """手机来领活。没活就等着；doing 是它手上正在做的那件。"""
        end = time.monotonic() + min(MAX_WAIT, max(0, float(req.get("wait") or 0)))
        self.asking += 1
        try:
            while True:
                self.seen = time.monotonic()
                job = self.job
                if job and job["state"] in ("running", "confirm"):
                    if req.get("doing") == job["id"]:
                        job["taken"] = True
                    if job["stop"]:
                        if job["taken"]:
                            return dict(stop=job["id"])
                    elif not job["taken"]:
                        # 手机说了“在做”才算领走：这一趟回话要是丢了，下次再给，手机自己认得出重复的
                        return dict(task=dict(id=job["id"], text=job["text"]))
                    elif job["reply"]:
                        said, job["reply"] = job["reply"], None
                        return dict(answer=said)
                if time.monotonic() >= end:
                    return {}
                await self.until(end)
        finally:
            self.asking -= 1
            self.seen = time.monotonic()

    def report(self, req):
        self.seen = time.monotonic()
        job, state = self.job, req.get("state")
        if job and req.get("id") == job["id"] and state in ("running", "confirm", "done", "stopped"):
            card = req.get("confirm") if state == "confirm" and isinstance(req.get("confirm"), dict) else None
            job.update(taken=True, state=state, result=str(req.get("result") or "")[:4000])
            job["confirm"] = card and dict(id=str(card.get("id")), summary=str(card.get("summary") or "")[:500])
            self.touch()
        return {}

    # ---- 派活的这边

    def told(self):
        job = self.job
        out = dict(device=PHONE, id=job["id"], state=job["state"], result=job["result"])
        return dict(out, confirm=job["confirm"]) if job["state"] == "confirm" and job["confirm"] else out

    async def wait(self, task_id, seconds):
        end = time.monotonic() + min(MAX_WAIT, max(0, float(seconds or 0)))
        while True:
            job = self.job
            if not job or job["id"] != task_id:
                raise Bad(PHONE + "上没有这件事了")
            if job["state"] == "running" and not job["taken"] and time.monotonic() - job["at"] > self.PICKUP_S:
                job.update(state="stopped", result=PHONE + "没有接到，可能刚好断网了")
            if job["state"] == "running" and not self.asking and time.monotonic() - self.seen > self.LOST_S:
                job.update(state="stopped", result=PHONE + "断线了，做没做完不清楚")
            if job["state"] != "running" or time.monotonic() >= end:
                return self.told()
            await self.until(end)

    async def handle(self, req):
        op = req.get("op")
        if op == "run":
            text = str(req.get("task") or "").strip()
            if not text or len(text) > MAX_TASK:
                raise Bad("要做的事是空的，或者太长")
            if not self.ready():
                raise Bad(PHONE + "上的米洛没开着，在手机桌面点一下“米洛”再派")
            if self.job and self.job["state"] in ("running", "confirm") and not self.job["stop"]:
                raise Bad(PHONE + "的米洛正在忙别的事")
            self.job = dict(id=int(time.time() * 1000), text=text, state="running", result="", confirm=None, reply=None,
                            taken=False, stop=False, at=time.monotonic())
            log("派给", PHONE, self.job["id"])
            self.touch()
            return await self.wait(self.job["id"], req.get("wait"))
        if op == "wait":
            return await self.wait(int(req["id"]), req.get("wait"))
        if op == "answer":
            job = self.job
            if not job or not job["confirm"] or job["confirm"]["id"] != str(req.get("confirm_id")):
                return dict(device=PHONE, answered=False)
            job.update(state="running", confirm=None, reply=dict(confirm_id=str(req["confirm_id"]), approved=req.get("approved") is True))
            self.touch()
            return dict(device=PHONE, answered=True)
        if op == "stop":
            if self.job and self.job["state"] in ("running", "confirm"):
                self.job["stop"] = True
                if not self.job["taken"]:
                    self.job["state"] = "stopped"  # 还没领走，直接作废
                self.touch()
            return dict(device=PHONE, state="stopped")
        raise Bad("不认识的请求")


async def above():
    """前一台和它那边的手机在不在。只问它自己那一层，不会来回绕。"""
    try:
        found = {d["name"]: d["ready"] for d in (await line(UP["path"], dict(op="devices", near=True), 6))["devices"]}
    except (OSError, ValueError, KeyError, TypeError, asyncio.TimeoutError):
        found = {}
    return [dict(name=n, ready=bool(found.get(n))) for n in UP["names"]]


async def devices(net=False, near=False):
    async def far(name, path):
        try:
            answer = await line(path, dict(op="devices", near=True), 6)
            return [dict(name=name, ready=bool(answer["devices"][0]["ready"]))]
        except (OSError, ValueError, KeyError, IndexError, asyncio.TimeoutError):
            return [dict(name=name, ready=False)]

    async def here():
        try:
            return [dict(name=NAME, ready=await brain("tasks") is not None)]
        except Bad:
            return [dict(name=NAME, ready=True)]

    found = await asyncio.gather(here(), *(far(n, p) for n, p in ({} if near else NEXT).items()), *([above()] if UP and not near else []))
    # 手机自己来问时不把它自己列进去
    mine = [dict(name=PHONE, ready=phone.ready())] if PHONE and not net else []
    return dict(devices=[d for part in found for d in part] + mine)


async def answer(req, net=False):
    try:
        if not isinstance(req, dict):
            raise Bad("看不懂的请求")
        if req.get("op") == "devices":
            return await devices(net, req.get("near") is True)
        if net and PHONE and req.get("op") == "inbox":
            return await phone.inbox(req)
        if net and PHONE and req.get("op") == "report":
            return phone.report(req)
        device = str(req.get("device") or NAME)
        if device == NAME:
            return await local(req)
        if PHONE and device == PHONE and not net:
            return await phone.handle(req)
        if device in UP.get("names", []):
            try:
                return await line(UP["path"], req, MAX_WAIT + 45)
            except (OSError, ValueError, asyncio.TimeoutError):
                raise Bad("笔记本没开，或者跟" + NAME + "断开了，派不到" + device) from None
        if device not in NEXT:
            raise Bad("没有叫“%s”的电脑，现在有：%s" % (device[:20], "、".join([NAME, *NEXT, *UP.get("names", [])] + ([PHONE] if PHONE and not net else []))))
        try:
            # 下一台只认识自己，所以不带名字转过去
            there = await line(NEXT[device], {k: v for k, v in req.items() if k != "device"}, MAX_WAIT + 45)
        except (OSError, ValueError, asyncio.TimeoutError):
            raise Bad(device + "没开机，或者跟" + NAME + "断开了") from None
        return dict(there, device=device) if not there.get("error") else there
    except Bad as exc:
        return dict(error=str(exc))
    except Exception as exc:  # 只记类型，不把内容写进日志
        log("出错", type(exc).__name__)
        return dict(error=NAME + "的传话程序出错了：" + type(exc).__name__)


async def on_line(reader, writer):
    try:
        req = json.loads(await asyncio.wait_for(reader.readline(), 10) or b"null")
        writer.write(json.dumps(await answer(req)).encode() + b"\n")
        await writer.drain()
    except (OSError, ValueError, asyncio.TimeoutError):
        pass
    finally:
        writer.close()


async def on_http(reader, writer):
    status, body = "400 Bad Request", {"error": "看不懂的请求"}
    try:
        head = (await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 10)).decode("latin-1").split("\r\n")
        fields = {k.strip().lower(): v.strip() for k, _, v in (h.partition(":") for h in head[1:])}
        kind, _, key = fields.get("authorization", "").partition(" ")
        if not KEY or kind.lower() != "bearer" or not hmac.compare_digest(hashlib.sha256(key.encode()).hexdigest(), KEY):
            status, body = "401 Unauthorized", {"error": "密钥不对"}
        elif not head[0].startswith("POST "):
            status = "405 Method Not Allowed"
        else:
            size = int(fields.get("content-length", "0"))
            if 0 < size <= 64 << 10:
                req = json.loads(await asyncio.wait_for(reader.readexactly(size), 10))
                if isinstance(req, dict) and req.get("op") not in ("inbox", "report"):
                    log("手机", req.get("op"), req.get("device") or NAME)
                status, body = "200 OK", await answer(req, net=True)
        data = json.dumps(body, ensure_ascii=False).encode()
        writer.write(
            ("HTTP/1.1 %s\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % (status, len(data))).encode()
            + data
        )
        await writer.drain()
    except (OSError, ValueError, asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError):
        pass
    finally:
        writer.close()


async def main():
    global phone
    phone = Phone()
    os.umask(0o177)
    servers = []
    for name, handler in (("relay.sock", on_line), *([("relay-net.sock", on_http)] if KEY else [])):
        path = HOME + "/" + name
        if os.path.exists(path):
            os.unlink(path)
        servers.append(await asyncio.start_unix_server(handler, path, limit=1 << 17))
    log(NAME, "传话程序已启动，下一台：", "、".join(NEXT) or "没有")
    await asyncio.gather(*(s.serve_forever() for s in servers))


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
