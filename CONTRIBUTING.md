# Helping out

[中文在下面](#一起做)

Issues and pull requests are welcome in any of the eight languages.

- **Something broke?** Open an issue with your device, its system version, which AI you connected, what you asked and what happened.
  Please leave out keys, private chats and patients', customers' or friends' names.
- **A better translation?** Edit the right-hand column in `i18n/<language>.tsv` and run `tools/i18n.py check`. No code needed.
- **An app Milo gets wrong?** [Write notes for it](docs/integrate.md#5-write-notes-for-an-app): what buttons are called and look like,
  never where they are.
- **Code?** Keep a pull request to one thing and say how you tested it. Tests: `cd mac && make test`,
  `cd android && ./gradlew :app:testDebugUnitTest`, `cd windows && cargo test`.

Not accepted: notes or scripts for games, anything that copies cookies or tokens out of another company's app, faces that look like a real
person, and anything that skips the question before paying.

By sending a change you agree that it is released under the project's [licence](LICENSE).

---

# 一起做

提问题、提改动，用八种语言里的哪一种都行。

- **坏了？** 开一个 issue，写明设备、系统版本、接的哪个 AI、你说了什么、结果怎样。请不要贴密钥、私人聊天，也不要出现病人、客户、朋友的名字。
- **译文不顺？** 改 `i18n/<语言>.tsv` 右边那一列，跑一下 `tools/i18n.py check`。不用会写代码。
- **有个应用它老弄错？** [给它写几行说明](docs/integrate.zh-CN.md#5-给应用写说明书)：按钮叫什么、长什么样，不写坐标。
- **改代码？** 一次只改一件事，写清楚怎么测的。测试：`cd mac && make test`、`cd android && ./gradlew :app:testDebugUnitTest`、
  `cd windows && cargo test`。

不收这些：游戏的说明书和脚本、从别家程序里抄 cookie 或令牌的改动、长得像真人的脸、绕过付款前那句提问的改动。

提交改动就表示同意按项目的[许可协议](LICENSE)公开。
