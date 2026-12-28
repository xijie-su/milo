# 对接说明

[English](integrate.md)

有五个地方可以接。

| 你想要 | 用什么 | 能用的设备 |
|---|---|---|
| 米洛会用我的服务，不用去屏幕上点 | [外接工具（MCP）](#1-让米洛用你的工具mcp) | 安卓、Mac |
| Claude Code、Codex 或我的脚本能指挥米洛 | [米洛自己当 MCP 服务](#2-让别的-ai-指挥米洛) | Mac |
| 手机、几台电脑互相派活 | [传话程序](#3-设备之间派活) | 安卓、Mac、苹果手机 |
| 难题交给更强的模型想 | [难题问谁](#4-难题问谁) | 安卓、Mac |
| 米洛更懂某个应用 | [应用说明书](#5-给应用写说明书) | 安卓、Mac |

只想换一个 AI？那是[接上一个 AI](connect-ai.zh-CN.md)。

## 1. 让米洛用你的工具（MCP）

[MCP](https://modelcontextprotocol.io) 是把工具交给 AI 用的通用接口。接上以后，有合适的工具米洛就直接用，会改东西的工具先问你一声。

- **Mac**：设置 › 模型 › 外接工具（MCP）› 添加。填一条命令，或者一个 `https` 地址。
- **安卓**：设置 › 连接器 › MCP 服务器地址。要 `https`；需要登录时会打开浏览器。

最小的一个工具，存成 `clinic.py`：

```python
from mcp.server.fastmcp import FastMCP

m = FastMCP("clinic")

@m.tool()
def opening_hours(day: str) -> str:
    """诊所某一天几点开门。"""
    return "周日休息" if day == "周日" else "9:00–18:00"

m.run()
```

在 Mac 上添加工具时填 `/usr/bin/env uv run --with mcp /路径/clinic.py`，然后问米洛“诊所周六几点开门”。

命令会在你的电脑上运行，只加你信得过的。

## 2. 让别的 AI 指挥米洛

Mac 版的大脑自己也是一个 MCP 服务。米洛开着时，别的 AI 能看屏幕、派活、查进度、叫停。

Claude Code：

```sh
claude mcp add milo -- /Applications/Milo.app/Contents/Resources/brain/python/bin/python3 -m freefall mcp
```

Codex，写进 `~/.codex/config.toml`：

```toml
[mcp_servers.milo]
command = "/Applications/Milo.app/Contents/Resources/brain/python/bin/python3"
args = ["-m", "freefall", "mcp"]
```

| 工具 | 做什么 |
|---|---|
| `freefall_run_task` | 派一件事，`text` 是要做的事，`mode` 可选 `background`、`drive`、`guide`、`dry-run` |
| `freefall_task_status`、`freefall_tasks` | 查一件事或所有事的进度 |
| `freefall_observe` | 拿最新一张屏幕图 |
| `freefall_act` | 直接执行几行动作 |
| `freefall_point` | 点一个用话描述的按钮 |
| `freefall_decide` | 只看不动，回答关于屏幕的问题 |
| `freefall_stop` | 停下 |
| `freefall_set_mode` | 换模式。`drive`（接管鼠标）要先在米洛里同意 |

走 HTTP 也行：设好环境变量 `FREEFALL_MCP_TOKEN`（至少 32 个字符），运行 `… -m freefall mcp --http 127.0.0.1:8766`，
请求带 `Authorization: Bearer <token>`。

付款、发送、删除这类步骤照样会在米洛里问你，别的 AI 替你点不了同意。

## 3. 设备之间派活

[`mac/scripts/relay_service.py`](../mac/scripts/relay_service.py) 是一个小传话程序，只用苹果开发工具自带的 Python。每台 Mac 各跑一个。

**单台 Mac**，写好 `~/.freefall/relay.json` 就能用：

```json
{"name": "笔记本"}
```

```sh
python3 mac/scripts/relay_service.py
```

另开一个终端派一件事：

```sh
echo '{"op":"run","task":"打开计算器，算 36 乘 25","wait":40}' | nc -U -w 45 ~/.freefall/relay.sock
```

回来的是一行 JSON：

```json
{"device": "笔记本", "id": 1526972673900001, "state": "running", "result": "…"}
```

| 请求 | 意思 |
|---|---|
| `{"op":"devices"}` | 有哪些设备、在不在线 |
| `{"op":"run","task":"…","device":"台式机","wait":40}` | 派活，最多等 45 秒先回话 |
| `{"op":"wait","id":…,"wait":40}` | 接着等 |
| `{"op":"answer","confirm_id":"…","approved":true}` | 回答它的提问 |
| `{"op":"stop"}` | 停下 |

`state` 有 `running`、`confirm`（等人同意，要问的话在 `confirm.summary`）、`done`、`stopped` 等几种。

**接第二台 Mac**：把那台的 `relay.sock` 用 SSH 转到本机，再在 `next` 里写上：

```sh
ssh -N -L ~/.freefall/desktop.sock:/Users/你/.freefall/relay.sock 你@第二台
```

```json
{"name": "笔记本", "next": {"台式机": "/Users/你/.freefall/desktop.sock"}}
```

**接手机**：手机走 HTTPS。

1. 在 `relay.json` 里加 `"phone": "手机"` 和 `"key_sha256"`（你自己定的密钥的 SHA-256，不要写密钥本身）。
2. 用带证书的网页服务器，把 `<你的 AI 地址>/computers` 转给 `~/.freefall/relay-net.sock`。
3. 手机上“自己的服务器”填这个地址和密钥。

请求格式和上面一样，用 `POST`，带 `Authorization: Bearer <密钥>`。

拿到密钥的人等于能操作你的电脑：密钥要长、要随机，别把它直接开在公网上不加密。

## 4. 难题问谁

看屏幕点按钮要快，想清楚一件复杂的事要慢。可以让两个模型分工：平时干活用快的，遇到难题问一个更强的。

- **Mac**：设置 › 模型 › 难题问谁。
- **安卓**：设置 › AI 模型 › 请教更聪明的 AI。

可以选已经接上的另一家，也可以填自己的服务器（兼容 OpenAI 的 `https` 地址加模型名）。发过去的是问题，有时还有屏幕上的文字，不发画面。

## 5. 给应用写说明书

有些应用的按钮只有图标，AI 会猜错。写几行字告诉它就好。

- **安卓**：新建 `android/app/src/main/assets/guides/<包名>.txt`。
- **Mac**：`… -m freefall notes add Mail "署名写 小陈"`。

只写按钮叫什么、长什么样、点了会怎样。**不要写坐标**，换个屏幕就不对了。

```
底部有五个图标，从左数第三个加号是“发布”。
右上角的放大镜是搜索。搜完要点键盘上的“搜索”，不会自动出结果。
```

## 6. 自己做一个客户端

应用和大脑之间说的话都写在 [`mac/protocol`](../mac/protocol)，走本机的 WebSocket。Windows 版就是照着它用 Rust 另写的一个客户端，
代码在 [`windows/`](../windows)。先看[它怎么工作](how-it-works.zh-CN.md)。
