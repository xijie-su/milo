# Where Milo comes from

Milo stands on two MIT-licensed projects. Their copyright notices stay in place.

| Part | Built on | Author | License |
|---|---|---|---|
| `mac/`, `windows/` | [Freefall](https://github.com/walidboulanouar/freefall) | Freefall contributors | MIT, [`mac/LICENSE`](mac/LICENSE) |
| `android/` | [OpenPhoneUse](https://github.com/joungminsung/OpenPhoneUse) 1.0.0-beta.1 | joungminsung | MIT, [`android/LICENSE`](android/LICENSE) |
| Common Chinese words in `names.txt` (`mac/src/freefall/`, `android/app/src/main/resources/`) | [jieba](https://github.com/fxsjy/jieba) word frequencies | Sun Junyi | MIT |
| Telling voices apart: `mac/src/freefall/audio/speaker.onnx`, also inside the Android app | CAM++ from [3D-Speaker](https://github.com/modelscope/3D-Speaker), converted to ONNX at half precision | Alibaba | Apache-2.0 |

Milo is not run by, or affiliated with, either of them.

**Data with its own licence.** `android/app/src/main/assets/related.bin` is derived from ConceptNet Numberbatch and
wordfreq and is distributed under CC BY-SA 4.0. The full notice is next to it in `related-NOTICE.txt`.

**Libraries.** The Android app lists every bundled library with its licence in Settings › Open source licences.
The Mac brain's libraries are pinned in `mac/pyproject.toml` and `mac/scripts/brain-lock.txt`. Milo for Windows ships
the same brain with Python, next to `LICENSES.txt`, which holds the licences of everything inside `Milo.exe`.

**The secretaries** (`shared/secretaries/`) are original to this project: drawn with an image model, turned into 3D with
[TRELLIS.2](https://github.com/microsoft/TRELLIS.2), then rigged with the tools in `heads/`. They are not portraits of
real people. They are covered by the same [Milo license](LICENSE) as the project (free and open source for personal use and entities up to USD $1M annual revenue; commercial license required above USD $1M).

**Names.** ChatGPT, Codex, Gemini, Antigravity, Claude, Grok, OpenRouter, DeepSeek and Ollama belong to their owners.
Milo connects to them; none of them makes or endorses Milo.
