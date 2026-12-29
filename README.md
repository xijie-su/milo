<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.ru.md">Русский</a></p>

<h1 align="center">Milo</h1>

<p align="center"><b>An open-source assistant that sees your screen and does the job for you, on Android phones, Macs and Windows PCs.</b></p>

<p align="center"><img src="docs/img/secretaries.webp" width="640" alt=""></p>

Say or type what you want. Milo looks at the screen, taps, types and moves between apps until it is done, and you can watch it or stop it at any moment. One of eight 3D secretaries talks with you while it works.

<p align="center"><img src="docs/img/demo.webp" width="860" alt=""></p>

<p align="center"><img src="docs/img/screens.webp" width="860" alt=""></p>

## What it can do

- **Do things in real apps.** It works from what is on the screen, so apps need no special support.
- **Talk hands-free.** Say “Milo”, or the name of the assistant you picked, and it listens. You can rename it. Interrupt it, change your mind, carry on.
- **Learn from you.** Do a job once in learning mode and it writes the steps down as a how-to you can read, edit and delete.
- **Pass jobs between devices.** Ask on the phone, let the Mac do it, or the other way round. It needs a small relay of your own for now, [here is how](docs/integrate.md#3-pass-jobs-between-devices).
- **Use the AI you like.** ChatGPT, Gemini, Claude, Grok, or a model running on your own computer. [How to connect one](docs/connect-ai.md)
- **Ask for help when it is hard.** Long jobs are split into steps, and a stronger model can be asked when it is stuck. It also uses tools you connect over MCP.
- **Speak your language.** English, 中文, 日本語, 한국어, Español, Français, Deutsch, Русский.

## Where it runs

|  | What you get | Needs |
|---|---|---|
| **Android** | Operates the phone, floating Milo, voice, learning mode | Android 11 or later. No root, no ADB |
| **Mac** | Operates the Mac in the background or with you, voice, learning mode, automations, long memory, songs | macOS 14 or later, Apple silicon |
| **Windows** (preview) | Operates the PC with you watching, floating Milo, voice. No learning mode or passing jobs yet | Windows 10 version 2004 or later, 64-bit |
| **iPhone** | Chat, voice and passing jobs to your other devices. Apple does not let apps operate other apps | iOS 18 or later, build it yourself in Xcode |

## Install

- **Android:** download the APK from Releases, open it, and turn on Milo under Accessibility. It is not on Google Play, whose rules don't allow this kind of app.
- **Mac:** build it from source for now, see below. A notarized download is planned.
- **Windows:** download `Milo-Setup.exe` from Releases and open it. It is not signed by Microsoft, so Windows warns you: More info → Run anyway. It needs no administrator rights.
- Then [connect an AI](docs/connect-ai.md). Milo does not come with one.

## Before you use it

- Milo asks before it pays, sends, posts or deletes, but AI makes mistakes. Watch it, and don't leave it alone with your bank.
- The screen goes to the AI you connected. Close what you would not want to send.
- On a Mac, touch the mouse or keyboard and it stops. On a phone, press Stop on the floating Milo.

## Privacy

No account and no ads. Once a day Milo tells the project one thing: that a device of this kind, version and language used it. No id and nothing about you. You can turn it off. [Everything about it](PRIVACY.md)

## Build it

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

Milo and Freefall share the folder `~/.freefall`, so don't run both at once on one Mac.

## Documentation

- [Getting started](docs/getting-started.md): install, permissions, the first job, how to stop it
- [Connect an AI](docs/connect-ai.md): plans, keys, your own model
- [One assistant, three models](docs/local-models.md): all of it at home, with measured speeds, Qwen4 against Muse, and how to start them
- [Connect Milo to other things](docs/integrate.md): your tools over MCP, Claude Code or a script giving it jobs, several devices
- [How it works](docs/how-it-works.md) · [FAQ](docs/faq.md) · [Helping out](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changes](CHANGELOG.md) · [Bugs fixed](docs/fixed-bugs.md)

## How it came about

Xijie is a doctor of traditional Chinese medicine in Beijing, not a programmer. Several things built from nothing never worked.
A friend said it is easier to start from an open-source project. So two of them were changed with Claude Opus 5.6, one for computers and
one for phones, and seven days later there was Milo. [How it differs from the two](docs/compare.md)

In medicine the details decide, and here too, so updates will not come fast. Can't wait? Take the code and let your AI change it.

## Beware of unofficial copies & malware

Milo is 100% open source and free for personal use. Because it can see your screen and press buttons, **never download unofficial or third-party repacked builds** — they carry severe risks of trojans, viruses, and malicious plugins.

- Download it only from [this project's releases](https://github.com/xijie-su/milo/releases), or [ModelScope](https://modelscope.cn/models/xijie233333/milo) in mainland China. Other download sites and shared files are not ours.
- Check it first: run `shasum -a 256 FILE` (on Windows `certutil -hashfile FILE SHA256`) and compare with the release page.
- Milo never asks for a bank PIN or a one-time code, and costs nothing for individuals and small teams.

## Write to us

In Milo, open Settings › About › Write to the developer. It goes straight to the project's server: one a day, up to 500 characters, with a way
to reach you if you want an answer. If you use GitHub, an issue is fine too.

Xijie is also fine-tuning models for medicine. If you know that field, or live in Beijing and want to meet, please write.

## Licence

**Free and open source for individuals and entities with annual revenue up to USD $1,000,000** (3D secretaries included). **Entities with annual revenue over USD $1,000,000 require a commercial license** negotiated via email — reach out through in-app Settings › About › Write to the developer or GitHub to obtain the licensing email. See [LICENSE](LICENSE). Milo grew out of MIT-licensed Freefall and OpenPhoneUse (upstream MIT notices kept intact); thank you to both. [Where everything comes from](THIRD_PARTY.md)
