# Readr

A macOS menu-bar app that helps you read any text, in any app.

- **Speak** reads text aloud in a floating karaoke panel that highlights each word as it is spoken.
- **Pacer** puts a thin underline under the words as you move, like a finger guiding your eyes.

Everything runs on device by default: Apple's speech voices, and Vision for OCR.
Speak can optionally send text to a voice server you choose.

## First run

The first time Readr opens, a small practice window shows a few lines of text.
Hold Option and swipe sideways across them.
When the guide comes up, pick a preset, then press Done to open Settings.
Open it again any time from the menu bar, under "Pacer tutorial...".

## Speak

| Shortcut | What it does |
|---|---|
| `⌘⇧6` | Drag a box over any part of the screen and Readr reads the text inside it. With the pacer's read-along on, an underline follows each spoken word on the real text. |
| `⌘⇧7` | Reads the text selected in the frontmost app. While Readr is reading, pressing it with nothing selected stops. |
| `⌘⇧8` | Reads the clipboard: text, or the text in a copied image. |
| Space / Esc | Pause or stop, once you've clicked into the panel. |

In the panel, click any word to read from there, and use the footer to change the voice or speed.
A short swish plays as each read starts, so you know Readr is about to speak; turn it off in Settings → Speak.

**Speed.**
Speeds run from 0.75x to 3x, in the footer menu and in Settings.
With the Apple voice, 1.5x and above are spread over the top of the system's rate scale, and 3x is its maximum.

**Sleep timer.**
The "..." button in the panel footer sets a sleep timer: off, 5, 15 or 30 minutes, or the end of this read.
When it runs out, Readr stops reading and closes the panel.
The timer resets when a read stops.

**Save as audio.**
The "..." menu also has Save as audio.
It writes the panel's text to an .m4a or .caf file you pick, using the Apple voice and your current speed.
With a remote provider, files still use the Apple voice, on this Mac, and the text is not sent to the server.

**Comfort.**
Settings → Speak → Reading panel text sets theme (light, dark, sepia, follow system), text size, line spacing, letter spacing, word spacing and line width for the panel's full-text view.
A narrower line width means shorter lines.
Changes show in an open panel right away.
The defaults match the original look.

**Gist.**
On a Mac with Apple Intelligence (macOS 26 or later), the sparkles button in the full panel makes a three-bullet summary of the text with Apple's on-device model.
Quiz me then writes up to three recall questions, and Show answers reveals them.
Nothing leaves your Mac, and nothing appears unless you click the button.
Long text is summarized from its first part, because the on-device model has a small context window.
The button is hidden when the model is not available.

**Voices.** Apps can't use Siri voices.
The most natural voices Readr can use are the free Premium ones.
To get them, go to System Settings → Accessibility → Spoken Content → System Voice → Manage Voices, and download Ava (Premium) or Zoe (Premium).
"Auto" then picks the best one you have.
Personal Voices are listed too, but they're only used when you pick one by name.

**Voice providers.**
Speak can use a better voice than Apple's.
Pick a provider in Settings, on the Speak tab.
Apple is the default and runs on your Mac.
OpenAI and Custom server send the text you read to that server and play back the audio it returns.
Both speak through an OpenAI-compatible `POST {base}/v1/audio/speech` endpoint (JSON `model`, `input`, `voice`, `speed`, `response_format: "wav"`).
The base URL is prefilled per provider, and Custom server starts at `http://100.86.228.89:8765`.
The API key is kept in the macOS Keychain, never in preferences or logs.
Servers that list `GET {base}/v1/voices` get a voice picker, and the Test button speaks a sentence and shows how long the audio took to arrive.
If the server also answers `POST {base}/v1/audio/speech_with_timestamps`, Readr uses its word timings for the highlight.
Readr checks that once per base URL and remembers it, and without timings it estimates them from the clip length.
Text is cut into sentence chunks, and the next chunk is fetched while the current one plays, so the first audio comes quickly.
While audio is being made the panel shows "Generating voice..." with pulsing dots, and with Reduce Motion on the dots fade in place instead.
If the server fails (network, a rejected key, a timeout), the panel shows one line saying why and offers "Use Apple voice" for the rest of that read.

**Selected text in any app.** Readr first asks the app through Accessibility.
Apps that don't answer that way, like Chrome or Slack, get a quick Cmd+C instead, and Readr puts your clipboard back afterward.

## Pacer

Hold Option (you can change the key) over any text and swipe sideways on the trackpad or mouse.
A thin underline locks onto the line and follows your hand at your own pace, like a finger on paper.
Nothing moves on its own.

- **Movement:** the guide follows how far your hand moves, not where the pointer is, so a short swipe covers a whole line. The pointer is hidden and held near where you started while you hold the key, and reappears where the underline ended.
- **Sticky lines:** sideways motion cancels vertical wobble, so only a deliberate push up or down changes lines.
- **Push to next line:** at the end of a line, a short push right wraps the guide to the start of the next line. Keep going right and it reads on line after line; it only wraps again once you have covered most of the new line, so a flick never skips one.
- **Line return:** at the end of a line, swing back left and the guide drops to the next line. A quick flick left from mid-line does the same.
- **Latch:** double-tap the key to keep the guide on without holding it.
- **Dismiss:** pressing the key again, or Esc, always takes the guide down and gives the pointer back, latched or not.
- **Mark:** Underline, Pointer (a small triangle above the words), Dot, Highlight, Box, or Driver (a slim screwdriver pointing down at the word from the upper right). Size (Small, Medium, Large, Extra large) scales every mark.
- **Guide:** Underline (just the bar), Band (a soft tint across the whole line, like a reading ruler), or Spotlight (everything but the current line is dimmed). See `docs/research/2026-11-24-visual-pacer-styles.md` for why these three.
- **Lines shown (Spotlight):** pick 1, 3 or 5 lines to keep clear. The current line stays in the middle, with one or two neighbors on each side, in one smooth rounded window.
- **Step back:** while the guide is up, Left arrow moves it back one stop, word, or word-width (by Moves), and Right arrow moves it forward. At the start of a line, Left goes to the end of the line above. The arrow keys are used only while the guide is up, and nothing moves on its own.
- **Moves:** Smoothly (follows the hand), Word by word (snaps to each word), or Chunk jump (snaps to stops of about 3.5 words, planned by character count so a short word never gets a stop of its own; a typical book line gets 3). Chunk size is a dial in Readr words (6 characters, an average word plus its space). Jump picks Slide (the mark moves to the next stop), Hop (it jumps there along a small arc) or Appear (it is just there). Small faint grey dots above every line mark all the stops, so you always see where the mark will land; they stay put while you read (Show the stops, on by default). See `docs/research/2026-11-28-chunk-jump-pacer.md`.
- **Exact words (Speak):** when Speak reads a selection in an app that shares its text through Accessibility (TextEdit, Notes, Pages), the read-along underline uses each word's exact on-screen box from Accessibility, with no OCR; Chrome, Slack and other apps that do not, or any time the boxes look wrong, fall back to OCR.
- **Any app:** text is found by on-device OCR of a band around the pointer, so it works in browsers, PDFs and Electron apps too.

**Presets.**
Settings → Pacer starts with three one-click presets.
Ruler is Smoothly with an Underline mark and a Band guide.
Focus is Smoothly with an Underline mark and a Spotlight guide.
Chunk is Chunk jump with the Driver mark hopping between stops, and the faint stops on.
Settings shows which preset your dials match, or "Custom".
The Feel dials (Reach, Line lock, push, line return, flick) sit under "Advanced", closed by default.

The dials (hold key, Reach, Line lock, push, line return, flick, mark, guide, smooth, word by word or chunk jump, chunk size, lines shown, size, color, weight) are in Settings → Pacer.

## Permissions

Readr → Settings → General shows what each feature needs, with a button for each.

- **Accessibility:** reads selections and word positions, and watches the hold key.
- **Screen Recording:** OCR of the region you pick, and of the text under the pointer. macOS applies this permission only after Readr restarts, so there's a Restart button.

## URL scheme

Use these from scripts, Shortcuts or Raycast:

```bash
open -g "readr://speak/read?text=Hello%20there"
open -g "readr://speak/screen"      # same as ⌘⇧6
open -g "readr://speak/selection"   # same as ⌘⇧7
open -g "readr://speak/clipboard"   # same as ⌘⇧8
open -g "readr://speak/stop"
open "readr://settings"
```

## Build and install

```bash
git clone https://github.com/seanx10m/readr.git
cd readr
```

You need macOS 15 or later, plus Xcode or the Command Line Tools.

```bash
./build.sh             # builds build/Readr.app
./build.sh --install   # also installs to ~/Applications and relaunches
swift test             # runs every test suite
```

`build.sh` signs the app with your first valid code-signing identity, so permission grants survive rebuilds.
With no identity, it falls back to ad-hoc signing, and macOS asks for permissions again after every build.

## Layout

Each feature is its own SwiftPM library, so the features build and break independently.

| Target | Contents |
|---|---|
| `ReadrKit` | Shared pieces: the `ReadrFeature` protocol, `Permissions`, `HotKeyCenter`, `AXText`, `OCR`, `TextFlow`, `OverlayWindow`, `ScreenGrab`, `Toast` |
| `ReadrSpeak` | Speak: selection and screen capture, voices, the karaoke panel |
| `ReadrPacer` | Pacer: the engine, the text locator, the overlay |
| `Readr` | The executable: menu bar, Settings window, `readr://` routing |

A feature's settings live in `UserDefaults` under its own prefix (`speak.*`, `pacer.*`).
To add a feature, conform to `ReadrFeature` and add it to the list in `AppDelegate`.

## Privacy

Speech and OCR run on your Mac. Readr has no analytics or accounts.
The only network traffic is the text you read, sent to the voice server you choose when Speak's provider is OpenAI or Custom server.
Diagnostic logs contain event metadata, not the words you read, and are stored at
`~/Library/Logs/Readr/readr.log`. Review logs before attaching them to a bug report.

## Contributing

Bug reports and pull requests are welcome. Include your macOS version, steps to
reproduce, and the feature involved. Run `swift test` and `./build.sh` before
submitting a change. Screen capture, Accessibility, voices, and trackpad behavior
also need a manual check on a Mac with the relevant permissions.

## License

MIT © 2026 Sean Muse. See [LICENSE](LICENSE).
