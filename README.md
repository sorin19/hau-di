# hau-di

Voice dictation for macOS in the style of Wispr Flow: hold down a key combination (fn, ⌃, ⌥, ⌘, ⇧ - your choice), speak, release, and the text appears in the active field of any app.

- **100% local transcription with open models**, optimized for Apple Silicon (GPU and Neural Engine): **Whisper Large v3 Turbo** via [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) (the default; best accuracy for Romanian, 99 languages), plus its compressed variant (faster, but it changes words more often) and Small. Each part of Whisper runs on the chip that does it faster: the encoder (once per piece of audio) on the GPU, the decoder (once per word piece) on the Neural Engine. The model is warmed up when it loads and again when you start speaking after a pause, so neither the first dictation nor one after a long break is slower. A long dictation is cut at its pauses, from 12 s on, and each piece is transcribed while you go on speaking, so when you stop only the last piece is left; shorter dictations stay whole.
- **Correction by Claude** (Anthropic API): text (recognition errors, correct ș/ț diacritics, punctuation), data (amounts, calendar dates, times, phone numbers, emails, URLs) and intent (removes hesitations, applies self-corrections like "at 5, no, at 6", formats dictated lists). A described emoji becomes the emoji itself: "emoji cu facepalm" → 🤦, "emoji care ridică din umeri" → 🤷. Claude adds an emoji only when you say "emoji", "emoticon" or "smiley". If the API does not respond in time, the raw text is inserted.
- Push-to-talk, **double-tap for hands-free**, **Esc** cancels, floating pill with a waveform, personal dictionary, voice snippets.
- **History** with the transcribed text, the final text, the Claude model, **the cost of each correction** and **the time each dictation saved** compared with typing (200 characters per minute by default, adjustable). Filters by period (presets, or a range picked in a calendar), by app and by text; totals and CSV export for what is shown, named after its first and last dictation, the last to the second (so every new export has its own name). Nothing is deleted on its own: *Delete older than…* removes old dictations when you choose.
- **Dictation language** (*Transcription* or the menu bar menu): Romanian, English, German, French, Spanish, Italian or Hungarian, plus a **+ English** checkbox for people who mix in English terms (Romglish, Hunglish). Whisper always transcribes in the chosen language: it does not guess the language, so it does not translate a sentence with many English words by mistake. With *+ English*, Claude writes the words spoken in English correctly, in English (in Romanian: "diploi" → "deploy", "mitingul" → "meeting-ul"), and the rest stays in the chosen language, without translation. For text entirely in English, choose *English*.
- **With or without diacritics**, from the menu bar menu: without diacritics, Claude is instructed not to use them, and the final text is cleaned up locally anyway (even when Claude is turned off).

---

## Requirements

- A MacBook with Apple Silicon (tested target: M3), **macOS 14 Sonoma or later**
- **Xcode 16 or later** (Xcode 26 recommended)
- ~3 GB of free space for the models (Whisper Large v3 Turbo is 1.6 GB)
- Optional: an Anthropic API key from the [Claude Console](https://console.anthropic.com/settings/keys) for AI correction

## Steps in Xcode

1. **Get the source:** clone this repository (`git clone` with the URL from the green *Code* button on GitHub) or download it as a ZIP and unzip it. If you plan to commit, run `git config filter.noteam.clean Tools/git-clean-team.sh` and `git config filter.noteam.smudge cat` once in the clone: the signing Team you choose in Xcode then stays out of your commits.
2. **Open `hau-di.xcodeproj`** (double-click). Xcode automatically downloads the Swift package `argmax-oss-swift` 1.1.x (WhisperKit). Wait until "Resolving Package Graph" / "Fetching" disappears from the top bar (1-3 minutes the first time).
3. **Signing (important):** in the navigator on the left, click the **hau-di** project → target **hau-di** → **Signing & Capabilities** tab → **Team** → choose *Personal Team* (your Apple ID; if it is missing: Xcode → Settings → Accounts → +).
   Why: macOS ties the Accessibility and Microphone permissions to the app's signature. Without a Team, every rebuild looks like a new app and the permissions "disappear".
4. **Run: ⌘R** (Product → Run). The scheme runs in the *Release* configuration so that transcription is as fast as possible (for debugging: Product → Scheme → Edit Scheme → Run → Build Configuration → Debug).
5. **First launch** - the *Start* window opens:
   1. **Microphone** → *Allow*.
   2. **Accessibility** → *Request permission* → in System Settings → Privacy & Security → Accessibility, turn on **hau-di**. Come back to the app: key listening starts by itself (row 3 turns green).
   3. **The model** is downloaded and optimized for your Mac's chips. The first time this takes a few minutes (1.6 GB download + Core ML compilation); after that it starts in a few seconds.
   4. **Claude key** → *AI Correction* tab → paste the key → *Save* (it is tested automatically and kept in the Keychain).
6. **If you use fn (the default):** System Settings → Keyboard → **"Press 🌐 key to" → "Do Nothing"**, otherwise fn also opens Apple's Emoji/Dictation.
7. Try it in the *Try it here* box, then in any app: hold **fn**, speak, release.

### Permanent install (without Xcode open)

The app started with ⌘R runs under the Xcode debugger and quits along with it. For a standalone copy:

```
./Tools/install.sh                          # from the project folder: builds (Release, arm64) and installs into /Applications
./Tools/install.sh ~/Downloads/hau-di.zip   # first updates the sources from a new zip (the Team chosen in Xcode is kept)
```

- The script stops the running instance, copies `hau-di.app` into `/Applications` and launches it.
- Then turn on *General → Launch hau-di at login*.
- If the keys do not respond in the installed copy, remove hau-di from the Accessibility list (the − button), add it again and restart the app.
- Only one instance runs: the one started last (e.g. from Xcode) quits the old one.
- Alternatively, from Xcode: Product → **Archive** → Distribute App → **Custom → Copy App** → move `hau-di.app` to `/Applications`.

## Usage

| Action | What it does |
|---|---|
| Hold the key combination | Records; on release, transcribes, corrects and inserts |
| Double-tap the key combination | Hands-free: records until you press the key combination again |
| While holding it, press Space | Switches to hands-free: you can let go; press the key combination again to stop (*General → Lock while holding*: Space, Tab or off) |
| Esc | Cancels the recording or the processing in progress (nothing is inserted) |
| Short press / the key combination + another key | Ignored (does not interfere with your shortcuts, e.g. fn + arrow keys) |

The text goes into the field where you started dictating, even if you have moved to another window, tab or app in the meantime. Native apps (TextEdit, Notes, Mail) get it right away, wherever you are. Terminal and most browsers only take text when they are in front, so hau-di waits until you are back in that field (at most 10 minutes) and pastes it then; nothing moves on screen. Meanwhile the pill shows, for a few seconds, the app and the tab where the text waits; then the menu bar icon stays purple, and hovering over it lists the waiting texts, where each goes and until when. Optionally (*General → Picture of the window in the menu bar hint*, needs the Screen Recording permission), the list also shows where you were writing, at full size, and the whole window small, as they were when you started dictating; the pictures stay in memory only, until the text goes in. A right click on the menu bar icon discards the waiting texts (they stay in History). *General → If you've left the field* can instead switch to it, paste and come back.

The key combination is changed in *General*: presets (fn, right ⌥, right ⌘, ⌃⌥, fn⌃, ⌘⌥) or *Record a new hotkey…* (press any combination of fn/⌃/⌥/⌘/⇧, including the right-hand keys). A single left ⌘/⌃/⌥/⇧ is not recommended (you use it all the time in shortcuts).

The menu bar icon is the cx.ro logo drawn with stripes (white/black, like the rest of the menu bar); only the rhombus in the middle changes color with the state: white/black = ready, red = recording, green = transcribing locally, orange = correcting with Claude, purple = the text was inserted, or a text is waiting for you to return to its field. The same rhombus, in the same color, is the status icon in the pill at the bottom. When idle, the icon is just the shape, without the rhombus. Clicking it shows the status and the last dictated text, with a copy button.

**Whisper's per-word confidence:** in *Transcription*, the *Last dictation* section shows what Whisper heard in the last dictation: each word with its probability (red below 50%, orange below 80%). A word's probability is the geometric mean of its tokens' probabilities; it comes with every transcription, so it adds no time. It is kept with each dictation in the history, but not in the CSV export, and it is not sent to Claude.

**Dictionary:** terms appear as tags; × deletes, and dragging moves a term in front of the one you drop it on (right-click: to the start / to the end); new terms go at the start. Claude gets all the terms and writes them exactly as listed. The *Suggestions from your dictations* section proposes terms from the history: words that Whisper misheard and Claude corrected (e.g. "git hab" → GitHub), with how many times they appeared and Whisper's average score; + adds, the pencil lets you edit the term in place first, × hides it.

**Long dictations:** Whisper writes the text of each piece of audio in a context of 224 tokens. So hau-di splits longer recordings into pieces of up to 28 s. It uses as few pieces as possible and cuts each one in the longest pause available, which is usually the end of a sentence. Each cut gets at least 3 s in which to look for that pause, even if that takes one more piece: otherwise a 55 s dictation would have to be cut within 1 s, often in the middle of a word. If a piece still fills its tokens, it is split in two and transcribed again. A piece that comes out empty although it holds at least a second of speech is transcribed again. WhisperKit drops a piece whose first word is unlikely, for example when the piece starts in the middle of a word. The retry turns that check off and, if the piece is still empty, transcribes it in two halves. Each piece is transcribed on its own, so Whisper doesn't see the text of the piece before it; WhisperKit's own split didn't pass it on either, and Claude's correction sees the whole text. Before this, WhisperKit's 30 s pieces could silently lose their end.

**⌘Q in the settings window only closes the window**: hau-di stays in the menu bar. To quit the app: the menu bar icon → *Quit* (or Quit from the Dock).

## Correction with Claude

- Default model: **Claude Opus 5.5** (`claude-opus-5-5`), *Medium* effort, no fast mode: the best balance of quality, time and cost without fast mode (*Low* makes clearly more serious errors). In *AI Correction*, the model list comes from Anthropic (`GET /v1/models`, the models your key has access to, reloaded daily), grouped by family (Opus, Sonnet, Haiku, Fable, Mythos), with the list price next to each. You can choose a specific model or "Latest Opus / Sonnet / ...", which switches to the new model by itself when one comes out. A retired model is automatically replaced with the newest one from the same family.
- **Effort:** only the levels the chosen model has (from `/v1/models`: from *Low* to *Max*; some older models have fewer or none). If the chosen level does not exist on the model, the closest lower one is used.
- **Fast mode** (up to ~2.5x faster, double the price): only on the models that have it. `/v1/models` does not say this, so the information comes from the price list (below); if the API still rejects fast mode or the fallback on a model, the app remembers and stops sending them.
- **Prompt cache** (default *1 hour*): every dictation sends the same instructions and your dictionary. Anthropic can keep them in its cache, where reading them costs a tenth of the input price or less. Storing them costs 1.25x the input price for *5 minutes* or 2x for *1 hour*, and the time starts over with each dictation. An hour pays off if you often pause for 5 to 60 minutes between dictations; *Off* pays the full price every time.
- **Price list:** [pay.cx.ro/hau-di/pricing/](https://pay.cx.ro/hau-di/pricing/), maintained by the author from [Anthropic's pricing page](https://platform.claude.com/docs/en/about-claude/pricing) and fetched once a week. The settings show only the models that have a price there. Until the first fetch, or without a network connection, the copy in the app is used. The request sends the installation ID (a UUID v7 generated on first launch: the generation time plus random bits, unrelated to you or your Mac) and the app version, and the server records the date and the IP address; this is how the author sees how many installations use the app. Nothing else is sent to pay.cx.ro.
- Levels: **Minimal** (only errors, diacritics, punctuation, data formatting), **Standard** (+ hesitations, self-corrections, lists), **Polished** (+ rephrasing and a tone adapted to the app).
- What is sent: only the transcribed text, plus (optionally) the app name/window title and the text around the cursor: by default 75 words before it and none after it (up to 400 and 200, in *AI Correction → Context sent to Claude*). The text after it helps when you dictate into the middle of a text. The audio never leaves the Mac. Password fields are not read.
- Technical details: Messages API (`anthropic-version: 2026-10-21`), JSON response guaranteed by *structured outputs*, cached system prompt, server-side fallback if the model refuses a request (`server-side-fallback-2026-07-01`, on the models marked in the price list), with a fallback to the raw text if the response is late.
- **Maximum wait time**, separate for short and long dictations (*AI Correction*): by default, for up to 5 s of audio it waits 5 s, and for more than 5 s it waits 20 s. All three values can be changed.
- Approximate cost: under 1 cent per dictation with Opus 5.5; fractions of a cent with Haiku 5.5.
- **Monthly budget** (*AI Correction*, default $20): in the menu bar menu, a row shows today's dictations and Claude corrections and, on the right, the cost *today / this month / budget* (the month turns orange at 80%, red at 100%). The spending is estimated from tokens × list price and includes rejected corrections (they are paid for too) and the test in the settings; it is tracked separately from the history. At 80% a warning appears on the pill, and at 100% correction stops until the 1st of the next month (the text is inserted as Whisper transcribed it). If you raise the budget, correction resumes immediately. For a hard limit, also set a spend limit in the Claude Console.
- The *AI Correction* tab has a **Test the correction (no microphone)** field so you can see the result on a raw text.
- **Cost:** the API returns the tokens used (input, cache read/write, output); hau-di saves them and calculates the cost with the prices from the price list (Opus 5.5: $4 / $20 per million, cache read $0.20; Sonnet 5.5: $2 / $10; Haiku 5.5: $0.10 / $0.50; fast mode x2). The bundled copy is in `hau-di/Core/Pricing.swift` (identical to `price.json` on the server, served at `/hau-di/pricing/`, as of the date in `updated`); a model without a price shows its cost as "—". The exact billed amount is in the Console, under the dedicated API key.

## Project structure

```
hau-di.xcodeproj           Xcode project (synchronized folders: any file in hau-di/ is included in the build automatically)
Config/hau-di.entitlements no App Sandbox (required for CGEventTap + Accessibility)
hau-di/
  App/            HauDiApp (MenuBarExtra + service composition), DictationController (the full flow), AppSettings
  Core/           portable code, also tested on Linux: key combinations + state machine, prompt + Claude client, history
                  (BrandMark.swift = the cx.ro logo data, excluded from the license)
  Audio/          AVAudioEngine → 16 kHz mono, microphone selection (Core Audio)
  Transcription/  WhisperKitEngine, TranscriptionService (model download/loading)
  System/         HotkeyMonitor (CGEventTap on a dedicated thread), text insertion (⌘V with clipboard restore / Unicode typing), Accessibility, Keychain, permissions
  UI/             floating pill, menu bar menu, settings window, the logo drawings (BrandArt)
  Resources/Legal the license and the third-party notices, shown in Settings → General → About
Tools/
  install.sh      builds the app in Release and installs it in /Applications (optionally updating the project from a zip first)
  make_zip.sh     packs the project into dist/hau-di.zip, the archive install.sh can update from
  linux-check/    checks without a Mac: swiftc -parse on all the code + unit tests for hau-di/Core
  make_icon.py    regenerates the app icon (blue variant, opaque over the whole surface, so that macOS 26 crops it itself)
  publish.sh      commits and pushes your changes to GitHub, after checking that no signing Team, keys or private files go out
  git-clean-team.sh  git filter that keeps the signing Team (DEVELOPMENT_TEAM) out of commits (see .gitattributes)
```

The models are saved in `~/Library/Application Support/hau-di/WhisperKit`. The history: `~/Library/Application Support/hau-di/history.jsonl` (one entry per line, kept in full). Bundle ID: `ro.cx.app.hau-di`.

## Troubleshooting

- **Nothing happens when I hold fn** → check *Start*: Accessibility checked and "Key listener" green. After a rebuild without a Team (or after moving the app), remove hau-di from the Accessibility list and add it again, then *Retry*.
- **fn opens Emoji / Dictation** → System Settings → Keyboard → "Press 🌐 key to" → Do Nothing.
- **The text does not appear in a particular app** → *General → Method: Type character by character*. Fields with "secure input" (passwords, `sudo` in Terminal) block any synthetic text.
- **"Nothing heard"** → choose the right microphone in *Transcription*. Bluetooth headphones (AirPods) switch to call mode when you use their microphone; the MacBook's microphone is usually better.
- **The first dictation takes a long time** → the model is still loading (see the status in the menu bar menu).
- **"Inserted without AI correction"** → missing/invalid key, timeout or network error; the reason appears in the menu and in *History*. For "timed out", increase the time for short or long dictations in *AI Correction*.
- **Logs:** Console.app → filter by `ro.cx.app.hau-di`.

## Checks run on Linux (without a Mac)

`Tools/linux-check/run.sh` checks the syntax of all the Swift files and runs the unit tests for the portable logic (the key combination state machine, building the request and parsing Claude's response with a simulated HTTP server, transcript cleanup, the history). The macOS-specific code (AppKit, SwiftUI, Core ML) cannot be compiled on Linux - if Xcode reports build errors, please report the exact messages.

## License

Copyright (C) 2026 CEXA DIGITAL SRL [CIF 35370537] (https://cx.ro). Author: Sorin Buturugeanu.

hau-di is free software, released under the **GNU General Public License v3** (version 3 only). You can use, study,
modify and redistribute it; modified versions that you distribute must also stay under GPL v3, with the source code
available. hau-di comes **without any warranty**. Full text: [`LICENSE`](LICENSE).

**The cx.ro logo and the hau-di icons are excluded from the license** and may not be used: see [`BRANDING.md`](BRANDING.md).

Third-party components (WhisperKit and the components included in it) and their licenses: [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
In the app, the same texts are in *Settings → General → About*.

## Author

**Sorin Buturugeanu**, [CEXA DIGITAL SRL](https://cx.ro) [CIF 35370537] · made with [Claude Code](https://claude.com/claude-code).

If hau-di is useful to you, you can support its development: [pay.cx.ro/hau-di/](https://pay.cx.ro/hau-di/).
