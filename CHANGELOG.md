# Changes

## 1.2.0

2027-01-01. What each bug looked like, why it happened and how it was fixed: [docs/fixed-bugs.md](docs/fixed-bugs.md) · [每个毛病的样子、原因和改法](docs/fixed-bugs.zh-CN.md)

New:

- **Android: a plan for games.** On a screen that is only a picture, Milo first settles how the game is played and which button shows on its turn, then plays at a glance, and changes the plan when it does not work.

Fixed:

- **Mac:** the bare “Something went wrong” next to the avatar, which could stay there; now it gives the reason and goes away. A broken model server is named as such.
- **Android:** ten seconds a step in card games; “no visible change” and “loop” where the touch had worked; asking again and again during the others' turns; tapping by number where there are none.

新功能：玩游戏先定打法，再快看快出，不灵了就换（安卓）。

修好的：头像旁边只写“出错了”、还可能赖着不走，现在写明原因、到点就收（Mac）；打牌一步十来秒；点成了却说没变、兜圈；别人出牌时反复问；按编号点空（安卓）。

## 1.1.0

2026-12-29. What each bug looked like, why it happened and how it was fixed: [docs/fixed-bugs.md](docs/fixed-bugs.md) · [每个毛病的样子、原因和改法](docs/fixed-bugs.zh-CN.md)

New:

- **Mac and Android: keep talking.** Say the name once and go on for 30 seconds after each answer; only the person who called is followed.
- **Mac: automations.** “Every morning at 8 …”, “in 20 minutes remind me …”: split into steps, done by itself, and the way that worked is kept as a method for next time.
- **Mac: long memory (off until you switch it on).** What you told Milo and what it did for you on earlier days, on this Mac only; every entry can be deleted.
- **Mac: songs and covers,** with your own singing server. A cover begins after a few seconds; “cover what is playing” mutes the original and sings along with it to the end.
- **Mac: Create.** Pictures and videos made by your WorkBuddy, ChatGPT or Google plan, or by your own machine.
- **Mac: its own volume.** The speaker button changes how loud Milo speaks and sings, not the Mac.
- **Mac: old covers, recordings and leftovers are cleared by themselves;** Settings shows how much is kept and for how long.

Fixed:

- **Mac:** songs that never started; a task that vanished at the first key press; an own song passed off as a cover; songs piling up; wrong answers to “is it ready?”; “play a song” taken for a cover; tokens at the bottom standing still; methods with guessed places; leftover files.
- **All:** the note about official downloads names both places, ModelScope and GitHub.

新功能：喊一次名字接着聊（Mac、安卓）；自动化任务、长记忆、唱歌和翻唱、创作页、单独的音量、旧文件自动清理（Mac）。

修好的：唱歌没反应；一碰键盘任务就没了；自编一首冒充翻唱；歌越排越多；问进度答不对；“放歌”变成翻唱；底部 token 不动；做法里乱写位置；残留文件越攒越多（Mac）。官方下载两处都写（所有版本）。

## 1.0.0

The first public version. 第一个公开版本。

- **Android:** operates the phone, floating Milo, hands-free voice, learning mode, clean up photos in batches.
- **Mac:** works in the background or with your mouse, live voice, learning mode, jobs passed between devices.
- **Windows (preview):** operates the PC, floating Milo, voice. No learning mode, renaming or jobs between devices yet.
- **iPhone (from source):** chat, voice, passing jobs to your other devices.
- Eight 3D assistants you can rename; each answers to its own name. Eight languages.
- ChatGPT, Gemini, Claude, Grok, OpenRouter, DeepSeek or a model of your own. WorkBuddy is experimental.
- One assistant, three models: one works the screen, one gives advice, one speaks. Tokens and speed are counted for each.
- A stronger model to ask when a job is hard, tools over MCP, and long jobs split into steps.
- **Settings › About › Write to the developer:** one note a day, up to 500 characters, contact optional. No email needed.
