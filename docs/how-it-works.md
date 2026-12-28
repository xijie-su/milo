# How it works

[简体中文](how-it-works.zh-CN.md)

Look at the screen, think of the next step, do it, look again, until the job is done.

```mermaid
flowchart LR
  A["You ask"] --> B["Look at the screen<br/>picture + list of buttons"]
  B --> C["The AI picks the next step"]
  C --> D{"Ask you first?"}
  D -- "pay, send, delete" --> E["Wait for your yes"]
  D -- "an ordinary step" --> F["Tap, type, scroll"]
  E --> F
  F --> G["Look again: did it change?"]
  G -- "not done" --> B
  G -- "done" --> H["Tell you the result"]
```

## Looking

The AI gets two things: a screenshot, and the list of buttons and text the system reports. A button on the list is pressed by its number, so
nothing is guessed. Only a button without a name is pressed by where it is in the picture.

## Thinking

The thinking is done by the AI you connected; Milo has none of its own. A long job is first split into steps and ticked off one by one.
When it is stuck it can ask a stronger model, if you set one.

## Doing

| Device | What moves |
|---|---|
| Android | The system's accessibility service. No root, no ADB |
| Mac, Background mode | Clicks go straight to the app. Your mouse stays yours |
| Mac, Drive mode, and Windows | The real mouse and keyboard. Milo lets go when you move them |

## Asking first

Before it pays, sends, posts or deletes, the program stops and asks you. This is code, not the AI's good manners. A yes counts once.

## Checking

After each step it looks again. If nothing changed it tries another way, and if the same step keeps failing it stops and says where it is
stuck.

## The faces

The eight assistants are real 3D models of about half a million triangles each, drawn on your device. The mouth follows the sound being
played; it is not a video. [How they are made](../heads/README.md)

## Where the code is

| Folder | What |
|---|---|
| [`android/`](../android) | The Android app, Kotlin |
| [`mac/app/`](../mac/app) | The Mac app, Swift |
| [`mac/src/freefall/`](../mac/src/freefall) | The brain for computers, Python. Mac and Windows share it |
| [`windows/`](../windows) | The Windows app, Rust |
| [`ios/`](../ios) | The iPhone app, Swift |
| [`heads/`](../heads), [`shared/`](../shared) | The faces and the tools that make them |
| [`server/`](../server) | The small counter of daily users |
