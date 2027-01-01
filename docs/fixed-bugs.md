# Bugs fixed

[中文](fixed-bugs.zh-CN.md) · [Changes](../CHANGELOG.md) · [Home](../README.md)

Every bug that gets fixed is written down here: what you saw, why it happened, what was changed. Newest first.
If you see one of these, check first that you have the latest version. If it is still there, tell us in **Settings › About › Write to the developer** or open an issue.

## 1.2.0 (2027-01-01)

### Mac

- **“Something went wrong” popped up next to the avatar without a reason, and sometimes stayed there.**
  Why: right after an error Milo goes back to idle, which cleared the reason before it was drawn, so only the bare word was left. There was a single chance to take that word away; when it was missed, the word stayed.
  Now: the bubble gives the reason, stays at least 5 seconds and then goes away by itself. It goes at once when you click the avatar or when Milo starts on something new, and Milo keeps checking that no old text is left while it is idle.
- **When the model server was broken, all it said was “That did not work”.**
  Why: replies such as “not running” or a graphics card error were not recognised.
  Now: it says that the model isn't available right now.
- **The “What happened” card in the window was still there while the next task ran.**
  Why: only its Close button took it away.
  Now: it goes when new work starts.

### Android

- **In card and board games every step took about ten seconds, and turns ran out.**
  Why, four things. Each step replaced the previous screenshot in the record; your own model can only go on from a beginning that has not changed, so it read everything again, and longer each time.
  Every touch waited a fixed second or more. Picking several cards waited after each one. And every step was thought through from the start.
  Now: old screenshots are cut a few at a time; the picture itself is watched, and the wait ends when it stands still; the touches of one move run back to back; the game is thought through once at the start and then played at a glance, until two touches in a row change nothing.
- **In a game a touch that worked was reported as “no visible change” or “loop”, and pressing Play a third time was refused.**
  Why: games list no controls, and only the list was compared. It is always empty.
  Now: screens without a list are compared by their picture. A ticking clock is not a change, a raised card is.
- **While others were playing, it looked and asked again and again.**
  Why: it could not tell when its turn came.
  Now: at the start it names the button that shows only on its turn, and looks again when that button is back. If it named the wrong one, it stops waiting for it.
- **One move took several steps, and sometimes the cards were picked but not played.**
  Why: the model sent several touches at once and only the first ran (right in ordinary apps, where one tap changes the screen).
  Now: on a screen that is only a picture, the touches of one answer are one move and run back to back. A touch wrapped once too often is understood too.
- **The opening was thought about for so long that the first turn ran out.**
  Why: thinking had no limit at the start, and took over fifteen seconds.
  Now: about eight seconds at most, at the start and when stuck.
- **In a game it tried to tap by element number and lost a step.**
  Why: games have no numbers, and the error did not say so.
  Now: it says that only positions work.

## 1.1.0 (2026-12-29)

### Mac

- **“Sing a song” did nothing, or failed after a while.**
  Why: the model often wrote `sing {…}` instead of `tool sing {…}`. The brain threw that away as chatter and asked again every two seconds.
  Now: the short form is understood too, for every connected tool.
- **In takeover mode the task vanished without a word if you touched a key or the mouse before Milo had done anything.**
  Why: from the moment it began to think, any key or click counted as you taking over.
  Now: until it touches the screen only Esc cancels, and its first step waits until your hands have been off for a second (ten at most). Once it is acting, your touch still stops it.
- **Asked for a cover, it wrote a song of its own and passed it off as one.**
  Why: there was a tool for writing songs and none for covers.
  Now: there are real covers, and its own songs may not be called covers.
- **Asking again while waiting piled up songs, for more than ten minutes.**
  Why: the app moved on to the new song without telling the singing server to stop the old one.
  Now: a new song or Stop ends the old one as well.
- **“Is it ready?” got a wrong answer.**
  Why: only the app knew how far the song was.
  Now: the app tells the brain, and Milo answers from that.
- **“Play a song by …” started a cover, and song titles were translated.**
  Why: only the first 220 characters of a built-in tool's description reached the model, so it never saw the rules after that.
  Now: up to 900. Playing music means the music app, and titles stay as they are.
- **“Tokens today” at the bottom stood still.**
  Why: it watched how many recent entries there were. There are never more than three, so after the third nothing changed.
  Now: the book is read every second and the full number is shown.
- **A method led to the wrong place at its first step.**
  Why: when Milo wrote down how it had done something, it saw which button it had pressed but not where that was, and guessed.
  Now: it also gets the planned steps and its final answer, and writes “look for it on the screen” where it does not know.
- **`control-*.sock` files piled up in `~/.freefall`.**
  Why: nobody removed them when the brain had not ended normally.
  Now: those nobody listens on are removed at the start.
- **Recordings, songs and videos stayed in the temporary folder.**
  Now: anything older than a day is removed at the start.

### Building

- **The Windows app did not compile from source while songs were being added.**
  Why: two new messages were added to a list in the Rust client whose length is written beside it, and the length was not changed. This never reached a release.
  Now: corrected, and the Rust tests are run before every release.

### All versions

- **The note about official downloads named only GitHub, which many people in mainland China cannot open.**
  Now: it names both places: ModelScope in mainland China, GitHub elsewhere.

## Fixed before 1.0.0 (and part of it)

### Hitting the right spot

- **Clicks landed a little beside the button.** With thinking on, Qwen4 took positions that were already in thousandths for pixels and converted them again. It now gets a 1000×1000 picture, where both are the same number: 96 hits instead of 71 on the same 100 questions.
- **“Seven times eight” gave 49.** Calculator keys sit close together, and it overestimated the distance and hit the gap between 8 and 9. It now gets a numbered list of buttons and presses the middle of the one it names.
- **Only the first digit of a long sum was typed.** Up to 20 characters went out as one key event, and Calculator takes only the first. They are now typed one by one.
- **Editing a document wiped what was there.** The cursor stood at the beginning, the text came out as “1088price”, and Milo tried to repair it by rewriting everything. The cursor now goes where it clicked, an untouched document is continued at its end, and replacing all of a text is asked about first.
- **An app was opened but stayed behind your windows.** Newer macOS ignores the old way of bringing an app to the front. There is a new way, and a switch for it.

### Hearing and speaking

- **“The model gave no answer.”** The limit for an answer was so low that thinking was cut off. It went from 600 to 4000 tokens, and an empty answer is asked for again.
- **It never spoke.** Four causes at once: speech was off by default, live mode skipped it, results were only shown, and no voice was chosen. All four are fixed.
- **It took its own voice for your orders.** The microphone was open while it spoke. It no longer listens then.
- **In long tasks it forgot the beginning.** Each step carried only the last five notes. All of them are carried now, and it notes things down before it leaves a screen.
- **It got the year wrong.** Nobody had told it the date. Every step now has the date, weekday and time.
- **With some connections it called itself another assistant.** That path had instructions of its own without the name. They have it now.

### Asking too much, or not stopping

- **You wrote “do not delete” and it asked whether it may delete.** The word alone was enough. It now asks only at the step that really deletes, sends, pays or quits.
- **Allowing a job sent from another device had no effect.** A question nobody answered within 3 seconds counted as no, which is too short on a phone. Such jobs now wait 120 seconds.
- **It did the same thing on the same screen over and over.** It is now reminded, then asks a stronger model, and finally stops and says that it is stuck.
- **It kept the graphics chip busy with nothing to do.** Screen recording ran from start to quit. It now rests after 20 idle seconds.

### On screen

- **The phone flickered when you changed pages or characters.** For a moment the 3D head was drawn at the wrong size, and every page was rebuilt each time. A new picture now replaces the old one only when it is really there, and opened pages are kept.
- **The portrait drifted away when you typed on the phone.** Its size followed the height that was left, and the keyboard takes some. It now follows the height without the keyboard.
- **After folding or turning the phone the bubble was off the screen, and the keyboard covered the input.** Both are placed anew.
- **The lowest row of buttons on the phone could not be tapped while it worked.** The status strip had a window across the whole edge. It is now only as wide as the strip.
- **No Milo icon on the Mac.** The system hides menu bar icons when there are too many. There is a Dock icon now.
- **The Mac's settings window could not be enlarged and did not look scrollable.** It can, and the scroll bar is always shown.

### Memory

- **You said “remember” on the phone and it did not.** It was stored as “to be confirmed” and never used, and a whole Chinese sentence was looked up as one word. Your own “remember” now counts at once, and Chinese is looked up by pairs of characters.
- **Every step in a game took five seconds longer.** Game screens do not answer accessibility questions, and each one was waited for in full. Such windows are now remembered and not asked again.

### Windows

- **Shortcuts did not work while Milo's own window was in front.** The system gave the keys to the window first. They are now received another way.

## Still open

- **There is no ready-made installer for the Mac**; you build it yourself. It still has to be notarized by Apple.
- **Windows** has no Microsoft signature, no learning mode and no songs. Automations can be set up by voice but are not in Settings yet and have not been tried on a real Windows PC; long memory has no switch.
- **Android** has no automations, long memory or songs.
