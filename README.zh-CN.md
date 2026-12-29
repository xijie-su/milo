<p align="center"><a href="README.md">English</a> · <b>简体中文</b> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">米洛 Milo</h1>

<p align="center"><b>米洛：看得懂屏幕、能替你动手的开源助理，安卓手机、Mac 和 Windows 电脑都能用。</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

说一句或打一行字，米洛就看着屏幕去点、去输入、在应用之间切换，直到办完。你随时能看着它做，也随时能叫停。八位三维秘书任选一位，边干活边跟你说话。

<p align="center"><img src="docs/img/demo.zh.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## 它能做什么

- **在真实的应用里办事。** 它照着屏幕上看到的来做，应用不需要专门适配。
- **不用手，只用说。** 喊“米洛”，或你选的那位秘书的名字，它就听；名字可以自己改。可以打断它、改主意、接着说。
- **跟你学。** 开学习模式做一遍，它把步骤写成“做法”，你能看、能改、能删。
- **设备之间派活。** 在手机上说，让 Mac 去做，反过来也行。目前要自己搭一个小中转，[做法在这](docs/integrate.zh-CN.md#3-设备之间派活)。
- **用你喜欢的 AI。** ChatGPT、Gemini、Claude、Grok，或者自己电脑上跑的模型。[怎么接](docs/connect-ai.zh-CN.md)
- **难的事会想办法。** 长任务自己拆成几步做；想不明白时去问一个更强的模型；你用 MCP 接上的工具，它也会用。
- **会八种语言。** English、中文、日本語、한국어、Español、Français、Deutsch、Русский。

## 在哪儿能用

|  | 有什么 | 要求 |
|---|---|---|
| **安卓** | 操作手机、悬浮米洛、语音、学习模式 | 安卓 11 以上，不用 root，不用 ADB |
| **Mac** | 在后台或跟你一起操作电脑、语音、学习模式、自动化任务、长记忆、唱歌 | macOS 14 以上，苹果芯片 |
| **Windows**（预览版） | 当着你的面操作电脑、悬浮米洛、语音。暂时没有学习模式和设备之间派活 | Windows 10 2004 版以上，64 位 |
| **苹果手机** | 聊天、语音、把活派给别的设备。苹果不允许应用操作别的应用 | iOS 18 以上，自己用 Xcode 编译 |

## 安装

国内从[魔搭](https://modelscope.cn/models/xijie233333/milo)下载，国外从 [Releases](https://github.com/xijie-su/milo/releases) 下载，两边是同一批文件。

- **安卓：** 下载 `Milo-Android.apk`，打开安装，再到“无障碍”里打开米洛。Google Play 的规则不允许这类应用，所以那里没有。
- **Mac：** 目前要自己从源码编译，见下面。以后会放出经过苹果公证的安装包。
- **Windows：** 下载 `Milo-Setup.exe`，双击安装，不需要管理员权限。它没有微软签名，Windows 会拦一下：点“更多信息”→“仍要运行”。
- 然后[接上一个 AI](docs/connect-ai.zh-CN.md)。米洛自己不带。

## 用之前请知道

- 付款、发送、发布、删除之前米洛会先问你，但 AI 会出错。请看着它，别让它单独碰银行。
- 屏幕内容会发给你接上的那个 AI。不想发的先关掉。
- 在 Mac 上碰一下鼠标或键盘，它就停；在手机上点悬浮米洛的停止。

## 隐私

没有账号，没有广告。米洛每天只告诉项目一件事：有一台这种设备、这个版本、这种语言的用过它。没有编号，也没有关于你的任何内容，可以关掉。[全部细节](PRIVACY.md#隐私)

## 自己编译

```sh
# Android: JDK 17+ and the Android SDK
cd android && ./gradlew :app:assembleDebug

# Mac: Xcode or its command line tools, Python 3.11+
cd mac && make dmg

# Windows, on a Mac or Linux: Rust, mingw-w64, uv, Python 3.13
python3 windows/pack.py out

# iPhone
open ios/Milo.xcodeproj
```

米洛和 Freefall 共用 `~/.freefall` 这个文件夹，同一台 Mac 上别同时开。

## 文档

- [上手](docs/getting-started.zh-CN.md)：安装、权限、第一件事、怎么叫停
- [接上一个 AI](docs/connect-ai.zh-CN.md)：会员、密钥、自己的模型
- [一个助手，三个模型](docs/local-models.zh-CN.md)：全放在自己家里跑，有实测速度、Qwen4 和 Muse 的成绩、启动参数
- [对接说明](docs/integrate.zh-CN.md)：接你的工具（MCP）、让 Claude Code 或脚本派活、几台设备互联
- [它怎么工作](docs/how-it-works.zh-CN.md) · [常见问题](docs/faq.zh-CN.md) · [一起做](CONTRIBUTING.md#一起做) · [安全问题](SECURITY.md#安全问题) · [更新记录](CHANGELOG.md) · [修过的毛病](docs/fixed-bugs.zh-CN.md)

## 怎么来的

作者熙杰是北京海淀的一位中医大夫，写代码是外行，自己从头做过不少东西，都没做成。有位朋友说，在开源项目上改，更容易做成。
于是有了这次：用 Claude Opus 5.6 改了两个项目，一个管电脑，一个管手机，七天做成了米洛。[和原来的两个项目有什么不同](docs/compare.zh-CN.md)

看病讲究细节，做软件也一样，所以更新不会太快。等不及的，可以拿走代码，让你的 AI 帮你改。

## 当心非正版与木马病毒

米洛纯开源、纯免费（个人与小团队），能看屏幕、能点按钮。**切勿下载任何非正版或第三方二次打包版本**，极易遭遇木马病毒、恶意插件与窃密远控风险！

- 只从[魔搭](https://modelscope.cn/models/xijie233333/milo)或[本项目的发布页](https://github.com/xijie-su/milo/releases)下载。网盘、群文件、别人的下载站，都不是我们放的。
- 装之前核对一下：在终端运行 `shasum -a 256 文件名`（Windows 用 `certutil -hashfile 文件名 SHA256`），和 `SHA256SUMS.txt` 里写的一样再装。
- 米洛不会找你要银行卡密码、验证码，个人使用永久免费。

## 留言与合作

在米洛里打开 设置 › 关于 › 留言给开发者，直接送到作者的服务器：每天一条，最多 500 字，想要回复就留个联系方式。
会用 GitHub 的，也可以开一个 issue。

作者正在微调医疗方向的模型，欢迎懂行的人一起交流，也欢迎在北京的朋友见面聊。

## 许可证

**个人与年营收 100 万美元以下团队纯开源、纯免费**（八位三维秘书也包括在内）；**年营收超过 100 万美元的商业机构需要商业授权**，请通过应用内「设置 › 关于 › 留言给开发者」或在 GitHub 联系获取商业授权邮箱协商。详见 [LICENSE](LICENSE)。米洛是从 MIT 许可的 Freefall 和 OpenPhoneUse 长出来的，上游部分保留原 MIT 声明，感谢两边的作者。[都来自哪里](THIRD_PARTY.md)
