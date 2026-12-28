# Privacy

[中文在下面](#隐私)

Milo has no account, no ads and no analytics library.

## What leaves your device

**To the AI you chose.** While Milo works, it sends what you asked and pictures or text of the screen to the AI service you
connected. If you connect a model on your own machine, this stays on your machine. How that service treats the data is set
by its own terms.

**To services you ask it to use.** A web search, a map lookup for a place routine, or an account you connect yourself, such
as Gmail or Notion. Nothing goes to them until you use them.

**One count a day.** On a day you use Milo, it says so once to the project's server, in Beijing for people in mainland China and in Tokyo
for everybody else (told by your device's time zone):

```json
{"p": "android", "v": "1.0.0", "l": "de"}
```

That is the kind of device, the app's version and its language. There is no user id, no device id, no name, nothing you
said and nothing from your screen. The server adds one to that day's number. It does not write down your IP address; the
address is held in memory for a short while only to stop one address from flooding the counter. Two days cannot be linked to one
person. The code is in [`server/`](server), about 150 lines.

**Turn it off** in Settings, under Privacy. Milo works the same without it. Versions you build in debug mode never send it.

**A note, if you write one.** Settings › About › Write to the developer sends your text, the contact you typed, and the same three words to the
same server. Only the developer reads it. It is deleted after a year, or earlier if you ask. To stop floods, how many notes came
from an address is kept in memory for up to a day, never on disk.

## What stays on your device

Your chats, what Milo remembers, what you taught it, the token count and your keys. Keys are kept in the system keychain
(Mac, iPhone), the Windows Credential Manager or the Android keystore. Password fields are not read in learning mode.

## Questions

Open an issue. Please do not put keys, screenshots of private chats or other personal details in it.

---

# 隐私

米洛没有账号、没有广告，也没有接任何统计平台。

**会发给你选的 AI**：干活时，把你说的话、屏幕的画面或文字发给你自己接上的那个 AI 服务。接的是自己电脑上的模型，就不出你的电脑。
对方怎么处理，看它自己的条款。

**你让它用的服务**：网上搜索、按地点提醒时查地图，或者你自己连上的账号（比如 Gmail、Notion）。你不用，就什么都不会发过去。

**每天一次计数**：用到米洛的那天，它会告诉项目的服务器一次（中国大陆送到北京，别处送到东京，按设备的时区分），只有三样：设备种类、版本号、界面语言（就是上面那一行）。没有用户编号、
设备编号、名字，也没有你说的话和屏幕内容。服务器只把当天的数字加一，不记录 IP 地址；地址只在内存里短暂留一会儿，用来挡住有人恶意刷数。
代码在 [`server/`](server)，大约 150 行。

**关掉它**：设置 → 隐私。关了以后功能完全一样。自己用调试模式编译的版本从不发送。

**你写的留言**：在 设置 › 关于 › 留言给开发者 里写了并点发送，才会把留言、你填的联系方式和上面那三样送到同一台服务器。只有开发者看，
一年后删除，想早点删就说一声。为了防止有人刷屏，一个地址今天发了几条会在内存里记最多一天，不写进硬盘。

**只留在你设备上的**：聊天、它记住的事、你教它的做法、用量数字和密钥。密钥放在系统钥匙串（Mac、苹果手机）、Windows 凭据管理器或安卓的密钥库里。学习模式不看密码框。
