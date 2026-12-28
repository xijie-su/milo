# Connect an AI

[中文](connect-ai.zh-CN.md)

Milo has no AI of its own. You connect one, and you pay that service (or nothing, if the model runs on your machine).

| | Android | Mac | iPhone |
|---|---|---|---|
| **ChatGPT plan** (sign in) | ✓ | ✓ through the Codex CLI | – |
| **OpenAI API key** | ✓ | ✓ | – |
| **Gemini API key** | ✓ | ✓ | – |
| **Google AI plan** | – | ✓ through Google's Antigravity CLI | – |
| **Claude API key** | ✓ | ✓ | – |
| **Grok API key** | ✓ | – | – |
| **OpenRouter, DeepSeek key** | – | ✓ | – |
| **Tencent WorkBuddy plan** | – | Experimental, through the program inside WorkBuddy | – |
| **Volcengine Agent Plan (Doubao), Alibaba Token Plan (Qwen)** | ✓ pick the preset address | ✓ | – |
| **A model on your own machine** (Ollama, vLLM, LM Studio…) | ✓ any OpenAI-compatible address | ✓ | ✓ any OpenAI-compatible address |

Milo needs a model that can **see pictures** and is good at **pointing at things on a screen**. A model that is only good at
chatting will miss buttons.

## ChatGPT

- **With your plan.** Android: Settings › AI › OpenAI › sign in with ChatGPT. Mac: install the Codex CLI, sign in there once, then
  pick “ChatGPT plan” in Milo.
- **With a key.** Create one at platform.openai.com and paste it into Milo.
- **Let the ChatGPT plan read replies aloud** (Mac): Settings › Voice › pick “ChatGPT plan”, nine voices. It uses a feature Codex
  still marks as experimental; when it fails, the Mac's own voice reads.

## Gemini

- **With a key.** Create one at aistudio.google.com and paste it into Milo. This is the simplest way.
- **With a Google AI plan, on a Mac.** Install Google's own [Antigravity CLI](https://antigravity.google/docs/cli), run `agy`
  once and sign in there. Then pick “Google plan” in Milo. Google's program does the thinking and Milo gives it eyes and
  hands. Milo never sees your Google password or token. It uses the Antigravity share of your plan, not the Gemini app's.

**What Milo will not do.** It does not copy cookies from gemini.google.com or tokens out of Google's programs. Google's
terms don't allow it, and people have reported their accounts being restricted after using tools that do. Please don't
send pull requests for it.

## WorkBuddy

It connects, but treat it as **experimental**:

- **We don't know whether Tencent allows this.** We found nothing official that says a plan may be used by another program, and nothing that
  says it may not. It could stop working, or your account could be affected.
- **We don't know how credits are charged either.** Every step Milo takes is one question with a screenshot in it. Go by what WorkBuddy
  shows, and try a small job first.
- What is on your screen while it works goes to Tencent.

Install WorkBuddy and sign in. Tencent's own `codebuddy` program does the thinking; Milo hands it the question and never sees your sign-in.

- **The Chinese app:** pick “WorkBuddy” in Milo, click “Sign in to WorkBuddy” and confirm on the page that opens. The WorkBuddy app shares
  this sign-in. The default model is `mimo-v2.6-pro`.
- **WorkBuddy AI (international):** pick “WorkBuddy AI” in Milo. A free account gets `fast-model` (points at the screen) and
  `balanced-model` (better for questions).

What we saw with one account of the Chinese app in December 2026:

| | WorkBuddy itself | Inside Milo |
|---|---|---|
| Reads the screen, presses buttons | – | Works |
| Answers hard questions | Yes | Works |
| Turns speech into text | Yes | Not connected; Milo uses the system's or a model of your own |
| Reads aloud | No | No; Milo uses the system's voice or ChatGPT's |
| Makes pictures | Yes, it says about 5–10 credits each | Not connected; Milo makes no pictures |

## Doubao and Qwen plans

Use the plan's **own key** and pick “Volcengine Agent Plan” or “Alibaba Bailian Token Plan” in Milo. Both companies say a plan may
only be used in the tools they list, and Milo is not on those lists: **your plan could be suspended**. That is your decision. The
memberships in the Doubao and Qwen phone apps have no interface for other programs.

## Your own model

Give Milo the address, for example `http://127.0.0.1:11434/v1` for Ollama, and the model's name. A phone needs an `https`
address it can reach.

To give seeing, advice and speech a model each, or to see which one to pick and how fast it is, read [Your own models: one assistant, three models](local-models.md). It has the Qwen4 and Muse results on the same exam, what each of them needs, and how to start them.
