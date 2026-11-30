# Making Readr better - evidence, competitors, platform, polish

Date: 2026-11-28.
Scope: the highest-leverage next improvements to Readr, judged on reading-science evidence, what competitors actually ship, what macOS offers, and what the code and README show today.
Constraint: Readr draws on a click-through overlay, knows OCR boxes only in a band around the pointer, and cannot restyle the glyphs of other apps.
Builds on: [visual pacer styles](2026-11-24-visual-pacer-styles.md) and [chunk-jump pacer](2026-11-28-chunk-jump-pacer.md).
Those two are not repeated here: line focus, BeeLine gradients, colored overlays, RSVP harm, chunk size and the fixation-span limit are already covered there.

Labels: **Evidence** is what a source says.
**Opinion** is my judgment.
**Unverified** means I could not open the primary page and the claim comes from a search summary or from memory.

## TL;DR

- Evidence: forced pacing and hiding passed words hurt comprehension, so Readr's "nothing moves on its own" design is the right base ([Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148), [Benedetto et al. 2015](https://doi.org/10.1016/j.chb.2014.12.043)).
  Adaptive pacing that drives the reader is the wrong direction.
  Adaptive aids that follow the reader are safe.
- Evidence: the one place Readr fully controls typography is the Speak panel, and the strongest dyslexia and line-length findings apply there (wider spacing, shorter lines).
  The panel has a fixed font and no text controls today.
- Evidence: Apple's own Accessibility Reader (macOS 26) now offers theme, color, font, three spacing dials, readable width, playback highlighting, Summarize, Translate and reformat.
  Readr's Speak panel is weaker on comfort than the system it competes with, and stronger on "any app, on the real text".
- Evidence: Readr already calls `kAXBoundsForRangeParameterizedAttribute` for selections, but not for live word geometry.
  Native text views can give exact word boxes without Screen Recording ([Apple](https://developer.apple.com/documentation/applicationservices/kaxboundsforrangeparameterizedattribute)).
- Observation from the code: there is no tutorial.
  First launch only opens Settings.
  The hold gesture is explained in one line of Settings text and in the README.
  The Pacer tab has about 15 dials.
- Opinion: the best next step is not a new guide style.
  It is onboarding and presets (discoverability), then comfort controls in the Speak panel, then more accurate text geometry.
- Weakest ideas, despite looking exciting: mind-wandering detection from hand motion, comprehension quizzes, and any speed-training claim.

## 1. Reading science that bears on features Readr lacks

### 1.1 Regressions (going back)

- Readers move their eyes backward to reread words, and that is a feature, not a flaw.
  Readers made fewer regressions when they knew information was no longer available for rereading, which supports "regressions are for rereading" ([Booth and Weger 2013, Memory & Cognition](https://link.springer.com/content/pdf/10.3758/s13421-014-0424-z.pdf), abstract via search; the PDF at this URL is the paper).
  Unverified detail: I read the abstract summary, not the full text.
- Removing the chance to reread (each word vanishes after the eyes pass it) impairs comprehension ([Schotter, Tran and Rayner 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148), [UCSD release](https://today.ucsd.edu/story/dont_believe_what_you_read_only_once_speed_reading_apps_may_impair_reading)).
- Spritz-style RSVP impaired literal comprehension and raised visual fatigue in a lab study; a reply notes the loss grows once speed exceeds normal reading speed ([Benedetto et al. 2015, via Sapienza repository](https://iris.uniroma1.it/handle/11573/923334)).
- Shorter lines cut regressive saccades by more than half and raised reading speed 27 percent in readers who struggle, with no comprehension cost ([Schneps et al. 2013, PLOS ONE](https://pmc.ncbi.nlm.nih.gov/articles/PMC3776763), which is the companion e-reader paper; the line-length eye-tracking paper is cited in it).
  Unverified: the 27 percent and "factor of 2" figures come from a search summary of the companion paper "Shorter Lines Facilitate Reading in Those Who Struggle".
- What this means for Readr (opinion): Readr never hides passed text and never moves on its own, so it is regression-safe.
  A feature that helps going back would be a cheap "step back one chunk or line" key, and a faint trail that keeps the last chunk visible.
  There is no direct trial of either.

### 1.2 Line-return aids

- Already covered: BeeLine gradients and Line Focus ([2026-11-24 report](2026-11-24-visual-pacer-styles.md)).
- Readr already ships push-to-next-line and swing-back line return (README, Pacer section).
- One gap: a brief cue at the start of the next line (a flash of the mark, or a one-frame band pulse) is common sense but has no direct trial.
  Opinion only.

### 1.3 Adaptive pacing

- The perceptual span cannot be trained wider, so "teach the user to take more words per stop" is not supported ([Rayner et al. 2016](https://journals.sagepub.com/doi/full/10.1177/1529100615623267), cited in the chunk-jump report).
- Forced-rate presentation hurts above normal speed ([Benedetto et al. 2015](https://iris.uniroma1.it/handle/11573/923334); the reply paper is listed on the same page).
- Opinion: the only safe adaptive feature is a readout (words per minute, shown to the user) and an optional soft target, never a hand-pulling guide.
  Adaptive chunk size from the user's own swipe speed is plausible but untested.

### 1.4 Attention and mind-wandering detection

- Evidence: during mind-wandering, fixations are longer and respond less to word-level factors ([Reichle, Reineberg and Schooler 2010](https://labs.psych.ucsb.edu/schooler/jonathan/node/285)).
- Evidence: a gaze-based model detected mind-wandering during computerized reading with participant-level r = .400 against self-reports, and it predicted comprehension better than self-reports did ([Faber, Bixler and D'Mello 2018](https://link.springer.com/content/pdf/10.3758/s13428-017-0857-y.pdf)).
- Gap: both used an eye tracker.
  Readr has hand motion, not gaze.
  No source tested hand or cursor dwell as a mind-wandering signal.
- Opinion: a "you stopped for 20 seconds, jump back one sentence" nudge is cheap to try but is a guess.
  Treat it as an experiment, off by default.

### 1.5 Comprehension checks

- Retrieval practice beats restudy on delayed tests (1 week), though restudy wins at 5 minutes ([Roediger and Karpicke 2006](https://pubmed.ncbi.nlm.nih.gov/16507066/)).
- It was tested with free recall on prose passages, not with a menu-bar overlay.
- Opinion: Readr has no document model, so a quiz would need on-device summarization (see section 3.5).
  Apple's Accessibility Reader ships Summarize but not a quiz ([Apple](https://support.apple.com/guide/mac-help/mchl799f6fb9/mac)).

### 1.6 Dyslexia supports

- Extra-large letter spacing doubled reading accuracy in a sample of 74 Italian and French children, per the paper's authors ([Zorzi et al. 2012, PNAS](https://pubmed.ncbi.nlm.nih.gov/22665803/)).
- Replication is partial: spacing helped accuracy but not speed in later studies, and spacing, not letterform, appears to drive the effect.
  Speed fell when letter spacing grew without matching word spacing ([Galliussi et al. 2020, Annals of Dyslexia](https://pmc.ncbi.nlm.nih.gov/articles/PMC7188700/)).
  Unverified: I did not open the Hakvoort 2017 replication itself.
- Dyslexia-specific fonts (OpenDyslexic and similar) showed no gain over standard fonts in the studies Galliussi reviews (same paper).
- Colored overlays: a 2016 systematic review of 51 items found high or uncertain risk of bias and small effects similar to placebo ([Griffiths et al. 2016](https://www.pubmed.gov/27580753/)).
  This is a Systematic review, not Cochrane.
  The Band guide's tint should be sold as a "ruler", not as a dyslexia treatment.
- What this means for Readr (opinion): Readr cannot change spacing in other apps.
  It can in the Speak panel.

### 1.7 Eye strain and comfort

- Digital eye strain is common: about 65 percent self-reported prevalence in one large survey, and dry eye in about half of computer users in a meta-analysis, both as quoted in a later summary of the review ([Sheppard and Wolffsohn 2018, BMJ Open Ophthalmology](https://pubmed.ncbi.nlm.nih.gov/29963645/)).
  Unverified: I did not read the review's blink-rate section.
- RSVP lowered blink rate in one study and raised visual fatigue ([Benedetto et al. 2015](https://iris.uniroma1.it/handle/11573/923334)).
- Opinion: a break reminder has weak evidence of effect.
  Dark-theme and contrast options in the panel are standard comfort options but are not tied to a trial here.

### 1.8 Listening while reading

- A 91-person study compared reading, listening and dual-modality on comprehension and 2-week retention ([Rogowsky, Calhoun and Tallal 2016](https://journals.sagepub.com/doi/abs/10.1177/2158244016669550)).
  Unverified: my search returned the design but not the results, so I do not state a conclusion.
- Opinion: Speak's synced highlight is standard in the category (see section 2), so its value does not rest on this one trial.

## 2. Competitors and adjacent products

All rows are from the vendor's or Apple's own pages.

| Product | Shipped features that matter here | Source |
|---|---|---|
| Apple Accessibility Reader (macOS 26) | Opens in any app with Command-Escape; theme, color, font, high-legibility characters, line/word/character spacing (Default, Loose, Open), readable content width, link control, playback highlighting; play, skip, rate, seek, autoplay; Summarize, Translate, reformat (needs Apple Intelligence); also in Magnifier | [Apple](https://support.apple.com/guide/mac-help/mchl799f6fb9/mac) |
| Apple Speak Selection (Read & Speak) | Option-Esc speaks selection or the window's text; highlight words, sentences or both with chosen colors; sentence underline or background; on-screen controller with rate and sentence skip; speak items under the pointer | [Apple](https://support.apple.com/guide/mac-help/have-your-mac-speak-text-that-is-on-the-screen-mh27448/mac) |
| Microsoft Immersive Reader | Isolates content; picture dictionary; parts of speech; read aloud; live translation; syllables | [Microsoft Learn](https://learn.microsoft.com/en-us/azure/ai-services/immersive-reader/overview) |
| Microsoft Line Focus | 1, 3 or 5 highlighted lines; arrow keys move it in Edge | [Microsoft Support](https://support.microsoft.com/en-US/Education/onenote/use-line-focus-in-immersive-reader-for-office-for-the-web-and-onenote) |
| Speechify for Mac | Select text, press Option-A; synced highlight; 0.5x to 4.5x (about 100 to 900 WPM); Screenshot to Listen with OCR; 200+ voices; dictation with Fn; Grammar Polish | [Speechify guide](https://speechify.com/blog/ultimate-guide-to-the-speechify-mac-app-for-text-to-speech/) |
| Voice Dream (iOS) | Highlight the spoken word; skip by sentence or page; font, color, character and line spacing, margins; Finger reading mode; Pac-Man and RSVP speed-reading modes | [App Store](https://apps.apple.com/app/id496177674) |
| Readwise Reader | TTS with speed slider 0.5x to 3x and sleep timer; Ghostreader AI (ask, define, simplify); highlights that sync to Readwise | [Readwise changelog](https://docs.readwise.io/changelog) |
| BeeLine Reader | Color gradient across lines; independent evidence is limited; one 2022 study found it might help some beginning readers in some situations | [Behavioral Scientist](https://behavioralscientist.org/speed-reading-apps-open-research-questions/), [Leiden](https://www.universiteitleiden.nl/en/research/research-output/social-and-behavioural-sciences/digital-reading-applications-bring-color-to-reading) |
| Helperbird | Dyslexia ruler, line focus ruler, overlays and tints, dyslexia fonts, spacing and line height, TTS, Immersive Reader, OCR | [App Store](https://apps.apple.com/us/app/helperbird/id1589138053) |

What Readr lacks versus these (observation):

- Text appearance controls (spacing, width, theme) - Apple, Voice Dream, Helperbird.
- Speak speed above 2x: Readr tops out at 2x; Speechify goes to 4.5x, Readwise to 3x.
- Sleep timer - Readwise.
- Summarize, define, translate - Apple, Microsoft, Readwise.
- Line Focus with 3 or 5 lines - Microsoft.
- Pronunciation and syllable help - Microsoft.

What Readr has that none of these have: a guide that follows the hand on the real text in any app, with Smoothly, Word by word and Chunk jump, and hand-driven chunk stops.
Apple's Reader and Microsoft's tools work by re-rendering text in their own view.
Readr's strength is not leaving the page.

## 3. macOS platform capabilities

### 3.1 Real word geometry from Accessibility

- `kAXBoundsForRangeParameterizedAttribute` returns "the bounding rectangle of the text ... specified by the given range", "in pixels", on macOS 10.3 and later ([Apple](https://developer.apple.com/documentation/applicationservices/kaxboundsforrangeparameterizedattribute)).
- Readr uses it for selections (`SelectionCapture.swift`) but `TextLocator.swift` uses OCR only.
- Chrome's Mac build turns on its accessibility tree when a client "has set the AXEnhancedUserInterface attribute on the main application window" ([Chromium docs](https://www.chromium.org/developers/design-documents/accessibility/)).
  Unverified: the same page says nothing about `AXManualAccessibility`, so I do not claim it.
- Opinion: geometry from Accessibility is exact, cheap, works off the capture band, and needs no Screen Recording.
  It covers native apps well and Electron and web apps only with accessibility on, so OCR must stay as the fallback.
  Use it first for Speak read-along, where Readr already knows the text being spoken.

### 3.2 Vision OCR

- The Swift `RecognizeTextRequest` is available on macOS 15.0 and later with `recognitionLevel`, `customWords`, `minimumTextHeightFraction`, `automaticallyDetectsLanguage` and `usesLanguageCorrection` ([Apple](https://developer.apple.com/documentation/vision/recognizetextrequest)).
- `RecognizeDocumentsRequest` is macOS 26.0 and later and returns document structure grouped by words, lines or paragraphs, plus tables and lists ([Apple](https://developer.apple.com/documentation/vision/recognizedocumentsrequest)).
  The WWDC25 session says it recognizes text in 26 languages and detects data such as URLs and dates ([WWDC25 Vision session](https://developer.apple.com/videos/play/wwdc2025/272/)).
- Observation: Readr uses `VNRecognizeTextRequest` (the older API) and does not set `minimumTextHeight` or a region.
  Opinion: paragraph and column grouping would fix wrong reading order in multi-column pages for the ⌘⇧6 path, behind `#available(macOS 26, *)`.
  The README says macOS 15 or later, so the older path must stay.

### 3.3 Voices

- `requestPersonalVoiceAuthorization` exists on macOS 14.0 and later ([Apple](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/requestpersonalvoiceauthorization(completionhandler:))).
- The README says Personal Voices are listed but only used when picked by name.
  Opinion: a one-time "Use my Personal Voice" prompt is a small win for dyslexia and accessibility users, with no trial behind it.
- `AVSpeechSynthesizer.write(_:toBufferCallback:)` (macOS 10.15 and later) returns audio buffers for storage or processing ([Apple](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/write(_:tobuffercallback:))).
  Opinion: this enables "save to audio file", which Speechify and Voice Dream users expect.

### 3.4 Capture

- `SCScreenshotManager` exists from macOS 14.0 ([Apple](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)), and Readr's `ScreenGrab.swift` already uses `captureImage` with a cached `SCShareableContent` (5 seconds).
- The existing per-line capture is already one still per request.
  A continuous `SCStream` would only matter if OCR latency becomes the limit.
  Unverified: I have no measurement of the current OCR time per capture beyond the code comment ("roughly 400ms down to well under 100ms").

### 3.5 On-device language model

- The Foundation Models framework is macOS 26.0 and later and provides on-device models for "summarization, entity extraction, text and image understanding, refinement" and typed output via `@Generable` ([Apple](https://developer.apple.com/documentation/foundationmodels)).
- Opinion: this gives a private "Gist" (3 bullets) and optional questions after a Speak read, with no server, matching Readr's privacy promise.
  It needs Apple Intelligence hardware, so it is a gated extra.

### 3.6 VisionKit Live Text

- `ImageAnalysisOverlayView` (macOS 13.0) lets people interact with text in an image ([Apple](https://developer.apple.com/documentation/visionkit/imageanalysisoverlayview)).
- It is a view you attach to your own image view, so it does not draw on other apps' windows.
  It does not help the overlay.

## 4. Product polish and UX (from README and code)

Observations:

- **Discoverability.**
  First launch opens Settings only (`AppDelegate.swift`, `general.launchedBefore`).
  There is no practice text, no animation of "hold Option and swipe", and no hint in the menu.
- **Settings complexity.**
  The README lists the dials: hold key, Reach, Line lock, push, line return, flick, mark, guide, smooth, word by word or chunk jump, chunk size, size, color, weight.
  `PacerSettingsView.swift` splits them into Feel, Read aloud and Look sections.
  Opinion: a new user cannot judge Reach or Line lock without trying them.
  Presets would hide these.
- **Speak panel.**
  Speeds are 0.75x to 2x (`SpeakSettings.swift`); font is fixed to Inter or the system font (`ReaderPanel.swift`); no text spacing or width controls.
  Previous and next sentence, voice, restart, pause and stop are present.
- **Permissions.**
  Screen Recording needs a restart, and Readr has a Restart button (README).
  Good.
- **Strengths worth keeping:** on-device by default, no analytics, `readr://` URL scheme, honest fallback to the Apple voice on server failure.

Opinion on priorities: the same user who holds Option and swipes also needs to know that is the thing to do.
Evidence for that is indirect: Readwise's own changelog records that users "often couldn't find" text-to-speech because it sat behind an off-by-default setting ([Readwise changelog](https://docs.readwise.io/changelog)).

## Comparison of candidate improvements

| Idea | Evidence | Fits overlay? | Build cost | Verdict |
|---|---|---|---|---|
| Interactive first-run tutorial and presets | Indirect (Readwise discoverability note) | Yes, own window | 2-3 days | Do first |
| Speak panel comfort controls (spacing, width, theme) | Moderate (Zorzi, Galliussi, Schneps; Apple ships it) | Yes, Readr draws it | 1-2 days | Do |
| Line focus 3 and 5 lines | Moderate (see 2026-11-24 report) | Yes | 0.5-1 day | Do |
| Accessibility geometry for read-along | Platform doc, no user trial | Yes, partial coverage | 3-5 days | Do, OCR fallback |
| Speak faster speeds, sleep timer, save audio | Competitor parity | Yes | 1-2 days | Do |
| `RecognizeDocumentsRequest` for region reads | Platform doc | Yes, macOS 26 only | 2 days | Do, gated |
| On-device Gist via Foundation Models | Roediger (retrieval); Apple ships Summarize | Yes, Speak panel | 2-3 days | Try |
| Stall nudge (mind-wandering proxy) | Weak (eye tracker only) | Yes | 1-2 days | Experiment |
| Training the span or teaching speed | Contradicted (Rayner 2016) | - | - | Do not claim |
| Dyslexia fonts or colored overlays as treatment | Weak or null (Galliussi, Griffiths) | - | - | Do not claim |

## Ranked recommendations (top 8)

1. **Interactive first-run tutorial plus three presets** ("Ruler", "Focus", "Chunk").
   - Benefit: new users learn the hold-and-swipe gesture in seconds and skip 15 dials.
   - Evidence: weak and indirect (Readwise discoverability note); mostly Opinion.
   - Cost: 2-3 days.
   - Files: `Sources/Readr/AppDelegate.swift`, `Sources/Readr/SettingsWindow.swift`, `Sources/ReadrPacer/PacerSettingsView.swift`, `Sources/ReadrPacer/PacerSettings.swift`, new `Sources/Readr/Onboarding.swift`.
2. **Speak panel comfort controls**: line, word and letter spacing, readable width (short lines), theme, font choice, matched to Apple's Accessibility Reader.
   - Benefit: dyslexic and low-vision readers get better accuracy and fewer regressions; Readr stops lagging the system tool.
   - Evidence: moderate (Zorzi 2012 and Galliussi 2020 for accuracy, Schneps 2013 for short lines; speed gains are inconsistent).
   - Cost: 1-2 days.
   - Files: `Sources/ReadrSpeak/ReaderPanel.swift`, `Sources/ReadrSpeak/SpeakSettings.swift`, `Sources/ReadrSpeak/SpeakSettingsView.swift`.
3. **Line focus with 1, 3 or 5 lines** as a third option on the Spotlight guide.
   - Benefit: matches Microsoft's feature, lets users see context while keeping focus.
   - Evidence: moderate (prior report; no direct test of Microsoft's version).
   - Cost: 0.5-1 day.
   - Files: `Sources/ReadrPacer/UnderlineRenderer.swift`, `Sources/ReadrPacer/PacerSettings.swift`, `Sources/ReadrPacer/PacerSettingsView.swift`.
4. **Accessibility word geometry first, OCR fallback**, for Speak read-along and, later, for the pacer.
   - Benefit: exact boxes, lower latency, no band limit, works without Screen Recording in native apps.
   - Evidence: platform docs only; benefit is engineering, not a user trial.
   - Cost: 3-5 days (apps differ; test Chrome, Safari, Slack, Preview).
   - Files: `Sources/ReadrKit/AXText.swift`, `Sources/ReadrPacer/TextLocator.swift`, `Sources/ReadrPacer/ReadAlongAligner.swift`, `Sources/ReadrPacer/ReadAlongUnderline.swift`.
5. **Speak parity set**: speeds to 3x, sleep timer, save to audio via `AVSpeechSynthesizer.write`.
   - Benefit: removes reasons to open Speechify or Voice Dream.
   - Evidence: competitor features (Speechify, Readwise); no outcome trial.
   - Cost: 1-2 days.
   - Files: `Sources/ReadrSpeak/SpeakSettings.swift`, `Sources/ReadrSpeak/ReaderPanel.swift`, `Sources/ReadrSpeak/AppleSpeechEngine.swift`.
6. **Structured region reads with `RecognizeDocumentsRequest`** (macOS 26, with the old path as fallback).
   - Benefit: correct paragraph and column order for ⌘⇧6; fewer garbled reads.
   - Evidence: platform docs; no accuracy numbers found.
   - Cost: 2 days.
   - Files: `Sources/ReadrKit/OCR.swift`, `Sources/ReadrSpeak/ScreenRegion.swift`, `Sources/ReadrSpeak/SpeechText.swift`.
7. **On-device "Gist" after a read** using Foundation Models, with optional recall questions.
   - Benefit: Apple-style Summarize with Readr's privacy; retrieval practice for learners.
   - Evidence: moderate for retrieval practice (Roediger 2006), none for this UI.
   - Cost: 2-3 days; needs Apple Intelligence hardware.
   - Files: new `Sources/ReadrSpeak/Gist.swift`, `Sources/ReadrSpeak/ReaderPanel.swift`.
8. **Step-back key and optional stall nudge** in the pacer (jump back one chunk or line; after a long pause, gently rewind).
   - Benefit: makes rereading one key press; the nudge tests an attention idea.
   - Evidence: weak (regressions help comprehension per Schotter 2014 and Booth and Weger 2013; the stall idea has no hand-motion study, only eye-tracker studies).
   - Cost: 1-2 days.
   - Files: `Sources/ReadrPacer/PacerEngine.swift`, `Sources/ReadrPacer/PacerGesture.swift`, `Sources/ReadrPacer/PacerController.swift`.

## Not recommended

- Speed-training or "read faster" claims: the span cannot be widened ([Rayner et al. 2016](https://journals.sagepub.com/doi/full/10.1177/1529100615623267)).
- A dyslexia font or color overlay sold as a treatment: no gain over standard fonts in the studies reviewed by [Galliussi et al. 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC7188700/), and a 2016 review found small effects similar to placebo ([Griffiths et al.](https://www.pubmed.gov/27580753/)).
- Any auto-advancing guide: it removes regressions, which comprehension depends on.

## Gaps

- I could not open Apple's developer pages as rendered text, so version numbers come from Apple's documentation JSON for each page (same URLs, `developer.apple.com/tutorials/data/...`).
- Primary papers for Booth and Weger, Reichle, Faber, Zorzi, Schneps, Griffiths and Roediger were read as abstracts or search summaries, not full text.
- No Speechify or Readwise help-center page for ruler or highlight features was found; I used the vendor guide and changelog.
- No measured OCR latency, so no claim that Accessibility geometry is faster beyond "no capture and no recognition step".
