# Getting started

[简体中文](getting-started.zh-CN.md)

Install it, allow what it needs, connect an AI, ask for a first job. Four steps, about ten minutes.

## 1. Install

| Device | How |
|---|---|
| Android | Download the APK from [Releases](https://github.com/xijie-su/milo/releases) ([ModelScope](https://modelscope.cn/models/xijie233333/milo) in mainland China) and open it. Allow "unknown sources" once if Android asks |
| Windows | Download `Milo-Setup.exe` and open it. If Windows stops you: More info → Run anyway |
| Mac | Build it for now: `cd mac && make dmg`, open `dist/Milo.dmg`, drag Milo to Applications |
| iPhone | Open `ios/Milo.xcodeproj` in Xcode, pick your own signing team, run it on the phone |

## 2. Allow what it needs

Milo has to see the screen and press buttons, so these are needed. It asks for anything else only when a job calls for it.

| Device | Permission | What for |
|---|---|---|
| Android | Accessibility | See the screen, tap, type |
| Android | Microphone (optional) | Talk to it |
| Mac | Screen Recording, Accessibility | See the screen, click, type |
| Mac | Input Monitoring (optional) | In Drive mode it lets go as soon as you move the mouse |
| Mac | Microphone (optional) | Talk to it |
| Windows | One "Allow" inside Milo | Use the mouse and keyboard. No administrator rights |

**Milo is greyed out in Android's list?** Settings › Apps › Milo › ⋮ at the top right › Allow restricted settings, then go back
and turn it on.

## 3. Connect an AI

Milo does not come with one. The two easiest ways:

- You have a **ChatGPT plan**: sign in with it.
- You don't: create a Gemini key at [aistudio.google.com](https://aistudio.google.com) and paste it in.

Everything else is in [Connect an AI](connect-ai.md).

## 4. Ask for a first job

Start small and watch it work:

> Open the calculator and work out 1280 times 0.85

> Read the prices in this document, work out the discounted one with the calculator and fill it in

> Open Settings and tell me how much storage is left

Say which app and what result you want. It is quicker and misses less.

## How to stop it

| Device | Stop |
|---|---|
| Mac | Press Esc twice. In Drive mode, moving the mouse works too |
| Windows | Press Esc twice. If you use the mouse or keyboard yourself, it waits |
| Android | Tap Stop on the floating Milo |

## Hands-free

Turn on live mode and say "Milo", or the name of the assistant you picked, then what you want. You can rename it. It does not
answer when you don't say the name.

Once you have called it, it listens for another 30 seconds after each answer, so just keep talking; say "never mind" to finish. It
only follows the person who called and ignores others nearby. Voices are compared on your own device and never saved. You can make it
60 or 120 seconds, or go back to saying the name every time: **Settings › Voice › Live mode** on the Mac, **Settings › Voice** on
Android. Milo for Windows cannot tell voices apart yet.

## Teach it a job

Turn on learning mode, do the job yourself, talk while you do it if you can, and say you are finished. Milo writes a how-to and
follows it the next time you ask. The how-to says what the buttons are called and look like, never where they are in pixels, so it
still works on another screen size.

## When it asks first

Before it pays, sends, posts or deletes. There is a "Hands-off" switch in Settings, off by default: with it on, Milo only asks before
spending real money.

Something is wrong? See the [FAQ](faq.md).
