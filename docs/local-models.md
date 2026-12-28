# Your own models: one assistant, three models

[中文](local-models.zh-CN.md)

Milo can run on models in your own home, so neither the picture of your screen nor what you say leaves it. This is how we use it ourselves:
three models, each with one job, on three machines. This page says what they are, how fast they are, how the two that can work a
screen compare, and what each of them needs.

One computer is enough to start: connect the first model and leave out the other two, or use a service for them.

## Who does what

| | Sees and acts | Expert | Voice |
|---|---|---|---|
| Model | Qwen4-35B-A3B | DeepSeek V4.1 Flash (1214) | ZONOS3-Small |
| Size | 35B parameters, 3B at a time | 432 GB on disk, quantized | 61B parameters, 3.9B at a time |
| Quantized | 4-bit (Q4_K_M), 33 GB | 4-bit, with multi-token prediction | nvfp4, 40 GB |
| Where we run it | an RTX 4090 with 48 GB | Mac Studio M3 Ultra, 512 GB | Mac Studio M4 Max, 128 GB |
| Memory in use | 38.5 GB for four jobs at once; 24.4 GB for one | over 430 GB | about 40 GB, given back after two idle minutes |
| Called | at every step | when stuck, or to split a long job | when Milo speaks |
| Speed | **0.57 s** from seeing a screen to the click | **8 s** for a hard question | **0.8 s** to the first sound |

These are the versions we run. Our Qwen4 and DeepSeek are 4-bit builds by the community; we tested the official Qwen4 as well, see below.

## How fast it is

Medians, over a home network.

| What you notice | How long |
|---|---|
| Your sentence becomes text (Whisper turbo, on the 4090) | 0.1–0.25 s |
| Looks at a screen and says where to click | 0.57 s (the answer starts after 0.31 s) |
| A small job: open an app, switch a page, fill in a word | 2.25 s |
| Asks the expert a hard question (low thinking) | 8 s; the five we timed took 3.6 to 31 s |
| Starts to speak | 0.8 s, and goes on without a gap |
| The voice model was asleep | 11–18 s, once. Another voice reads that line, so you do not wait |

**One real run with all three models** ("ask the expert for the formula for 2,680 at 25% off plus 13% tax, then work it out on the Calculator"): **41 s** from sending the request to finishing (`2,271.3`), followed by voice starting in **0.83 s** (6.8 s of speech generated in 4.49 s, no gaps). Tokens for that single job:
- Sees and acts (Qwen4-35B-A3B): 4 calls, 32,308 in / 545 out
- Expert (DeepSeek V4.1 Flash): 1 call, 3,680 in / 424 out
- Voice (ZONOS3-Small): 1 call, 101 in / 112 out

Passing a job to another Mac (spoken on a laptop, worked out on a desktop Calculator, `2680 × 0.75 = 2,010`): **7.7 s** end to end.

A real desktop is slower than a test: apps have to open, animations have to end, and Milo stops to ask before it changes something of yours.
Ten seconds to half a minute for a job of three to five steps is normal.

## Qwen4 or Muse for the screen

Muse Glimmer 1.5 30B runs on one 4090 too, so both sat the same exam.

| Same 4090, same questions | Qwen4-35B-A3B (official, 4-bit) | Muse Glimmer 1.5 30B (official, 4-bit) |
|---|---|---|
| Clicks that hit, of 200 | 182 | **198** |
| One click | **0.57 s** | 1.71 s |
| Answer starts after | **0.31 s** | 1.06 s |
| Whole jobs done, of 30 | 30 | 30 |
| One whole job | **2.25 s** | 5.0 s |
| Graphics memory | 38.5 GB, four jobs at once | 34 GB, one at a time |

**We use Qwen4.** Both finish the jobs and it is more than twice as fast. **Muse aims better**, which helps on screens full of small buttons.
The two do not fit on a 48 GB card together; changing over takes 65–80 seconds.

On an M4 Max it looks different: Qwen4 takes 1.99 s a click and did all 30 jobs, Muse takes 22.7 s and did 19. **Muse wants an NVIDIA card.**

How we tested:

- Clicks: 100 new questions, twice each, on 10 screens never used for tuning. The browser gave the right area; 2 pixels of slack.
- Jobs: 10 jobs, three times each, Milo's real brain on a drawn desktop. Right result, finished by itself, within 60 seconds.
- Qwen4 did not think for the clicks and thought hard for the jobs. Muse cannot stop thinking and used its low setting.
- The community build of Qwen4 hit 187 of the same 200. That is within the margin: no difference we can show.
- Our questions, our machines. Yours will give other numbers.

## What Qwen4 needs

Milo does all of this by itself when the model's name contains `qwen4`. It is written down for anyone who connects it to something else or changes the code.

1. **It thinks of places on a grid from 0 to 1000, not in pixels.** Told that a picture is 1280 wide, it often converts a grid number once more and lands 1.28 times off to the side.
2. **So the screenshot is squeezed to 1000×1000 first**, and the size in the prompt with it. Now grid and pixels are the same number. On the same 146 questions hits went from 79% to 97%.
3. **Only for a single picture no longer than 2:1.** An ultrawide screen would turn to mush.
4. Do not just leave the size out of the prompt. We tried: 8 to 16 points worse.
5. Thinking has four settings: `none`, `low`, `high`, `xhigh`. Use `high` for jobs.
6. Temperature 0.2. Now and then it answers nothing; Milo asks again, the last time without thinking.
7. Not below 4 bits: at 3 bits hits fell from 90% to 24%.

## What Muse needs

1. **Give orders through tool calls**, not coordinates in text. Milo does so when the name contains `muse-glimmer`.
2. **Always say how hard to think** (`reasoning_effort`). Left out, it thinks as hard as it can and runs into the token limit: 19 of the 22 misses in our first run were answers cut off. `low` is enough.
3. Thinking cannot be turned off. With thinking off in Milo it gets `low` and 400 more tokens.
4. One job at a time; the next one waits.
5. Read the log after starting it and make sure it found the card (`CUDA0`). If not, it says nothing and runs on the processor, far slower.

## Small models

With 16 GB of memory there is Qwen3.5-4B (4-bit, 3.8–7.3 GB). On the M4 Max it hit 160 of 200 and did 28 of 30 jobs, 5.2 s each. We have not tried a real 16 GB machine.
On a 32 GB M5 laptop it starts to answer after 1.8 s and opens the Calculator in 6.8 s.

Qwen3.5 2B, 4B and 9B get these rules by themselves:

- No thinking, at most 400 tokens an answer, tool calls.
- An answer must match what is on the screen, or it has to look again, twice at most.
- The same step three times without getting anywhere, and it stops and tells you.

## Setting it up

### Sees and acts

Any server with an OpenAI-style API that takes pictures: vLLM, llama.cpp, Ollama, LM Studio. Ours is Seppia 0.6.4 on the 4090:

```sh
seppia serve Qwen4-35B-A3B-Q4_K_M.gguf --vision mmproj-F16.gguf \
  --drafter dflash2 --drafter-path DFlash2 --quant kv=seal2 \
  --ctx 1048576 --max-image-tokens 65536 --port 8310 --model-id qwen4-35b-a3b
```

Muse, with llama.cpp (b13642):

```sh
llama-server -m Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf --mmproj mmproj.gguf --image-max-tokens 4096 \
  -md dflash.gguf --spec-type draft-dflash2 --spec-draft-n-max 7 -ngld 999 \
  -ngl 999 -fa on -c 1048576 -np 1 --cache-ram 2048 --jinja
```

Then in Milo: Settings › Models, your own server, its address and the model's name. If it runs on another computer, bring the port over with SSH:
`ssh -N -L 8310:127.0.0.1:8310 your-host`, and the address stays `http://127.0.0.1:8310/v1`.

### Expert

Settings › Models › who to ask when it is hard: address and model name. It is only called when Milo is stuck, when a long job has to be split, or when you say so.
It gets the question and sometimes the text on the screen. **It gets no picture and cannot click.**

### Voice

Settings › Voice, choose your own speech server and fill in three things:

| | Ours |
|---|---|
| Server address | `http://127.0.0.1:19129/v1` |
| Model name | `zonos3-small` |
| Sample rate | 44100 Hz |

The server has to speak OpenAI's `/v1/audio/speech`. If it knows `stream_format: "sse"`, Milo speaks while the rest is still being made and learns the token count;
if not, it waits for the whole sentence. A plain `http` address must be this computer (`127.0.0.1`), because what is read aloud can be private. Empty means `127.0.0.1:8179`.

Each assistant has a voice: Anna `gentle`, Erin `bright`, Leon `calm`, Ethan `butler`, Freya `bright`, Clara `gentle`, Oscar `deep`, Felix `warm`.
Your server must know these names, or pick another voice in Milo.

## Where the tokens went

**Settings › Usage.** On the Mac the three models are counted apart: tokens read and written, requests, and the average time. The phone counts the first two, not the voice.

The numbers stay on your devices. On the Mac they are in `~/.freefall/usage.json`, by day and model:

```json
{"2026-12-27": {
  "qwen4-35b-a3b": {"input": 36303, "output": 2631, "requests": 6, "first": 1860, "took": 9120, "timed": 6},
  "deepseek1214":  {"input": 6804,  "output": 529,  "requests": 2, "role": "expert", "first": 5210, "took": 21900, "timed": 2},
  "zonos3-small":  {"input": 340,   "output": 208,  "requests": 4, "role": "voice",  "first": 3240, "took": 9040, "timed": 4}
}}
```

`first` and `took` are sums in milliseconds; divide by `timed`. The numbers above show the format, they are not results.

## Which one for your computer

| You have | Try |
|---|---|
| A 48 GB card | Qwen4 at 4 bits, four jobs at once |
| A 24 GB card | We have not tried. One job took 24.4 GB with the longest context, so it needs a shorter one |
| A Mac with 64 GB or more | Qwen4 at 4 bits (about 34 GB); 2 s a click on an M4 Max |
| A Mac with 16–32 GB | Qwen3.5-4B. It works and makes mistakes. Or use a service |
| None of these | [A plan or a key](connect-ai.md), ready in minutes |
