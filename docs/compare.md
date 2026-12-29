# How Milo differs from the two projects it is built on

[中文](compare.zh-CN.md)

Milo was not written from nothing. The computer version is built on [Freefall](https://github.com/walidboulanouar/freefall), the phone
version on [OpenPhoneUse](https://github.com/joungminsung/OpenPhoneUse), both under the MIT license. Reading the screen, pressing the
buttons, asking first: the hardest parts are theirs. Without them there would be no Milo.

This compares the versions we started from, Freefall 0.3.0 and OpenPhoneUse 1.0.0 Beta 1. Both keep moving, so look at their own pages for today's state.

| | Freefall 0.3.0 | OpenPhoneUse 1.0.0 Beta 1 | Milo 1.1.0 |
|---|---|---|---|
| Runs on | Mac; Windows and Linux previews | Android | Android, Mac; Windows preview; iPhone if you build it |
| App languages | English | English, Korean | Chinese, English, Japanese, Korean, Spanish, French, German, Russian |
| Calling it | Hold a shortcut, or live voice | Open it, then type or talk | Also by saying its name, once for a whole conversation |
| Looks like | A pointer that flies | A chat in an app | Eight 3D assistants with faces; names and voices can be changed |
| Models at work | A main one, and one for quick decisions | One | One each for the screen, for advice and for speech |
| Local models | Can be connected | Can be connected | Can be connected, and the rules Qwen4, Muse and small Qwen3.5 models need are in the code |
| Between devices | Each on its own | Each on its own | The phone can pass a job to the computer, and back |
| Teaching it | No | Routines by time and place | By time (phone, Mac) and by place (phone), and it learns a job you show it once |
| Usage | Times every step | Shows how much of a plan is used | Tokens, requests and average time for each model |
| Counting users | No | No, and no server at all | Once a day, [can be turned off](../PRIVACY.md) |

## Where they are better

- Freefall runs on Linux. Milo does not.
- They follow new models and fix bugs faster. Milo is one person's evenings.
- OpenPhoneUse talks to no server of its own. Milo has a counter and a letter box.

## What we worked on most

- **Local models that hit the button.** Used as it is, Qwen4 lands beside it. With the screenshot squeezed to a square, the same 146 questions went from 79% to 97%. [How](local-models.md)
- **Speed.** 0.57 s from seeing a screen to the click, 2.25 s for a small job.
- **Chinese.** Dictation, wake words, app names and every message were redone for it.
- **Fewer misunderstandings.** It stops and asks before overwriting what you wrote, and tells buying something in a game from paying real money.
