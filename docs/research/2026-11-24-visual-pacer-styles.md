# Visual pacer styles for Readr - what exists, what works, what to add

Date: 2026-11-24.
Scope: visual reading guides that could join `finger` and `word` as `PacerStyle` cases in `Sources/ReadrPacer/PacerEngine.swift`.
Constraint that shapes every call below: Readr draws on a click-through overlay over arbitrary screen text, and it knows OCR line boxes (and approximate word boxes) only for a band around the pointer.
It cannot re-render or recolor the glyphs themselves.

## TL;DR

- The best-supported visual guide is a **reading ruler / line focus** - a bar, shade, or lightbox around the current line.
  A CHI 2023 study of 177 adults found Grey Bar, Shade, and Underline rulers raised speed by 10-20 WPM on average over no ruler, with the biggest gains for readers with dyslexia ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs), [paper](https://dl.acm.org/doi/abs/10.1145/3544548.3581367)).
- Most "read faster" typography tricks fail when tested independently: Bionic Reading shows no speed benefit ([Snell 2024](https://pubmed.ncbi.nlm.nih.gov/38723450/), [Readwise n=1,916](https://blog.readwise.io/bionic-reading-results/)), and RSVP costs comprehension ([Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148), [Le Fevre et al. 2015](https://katalog.lib.cas.cz/KNAV/EdsRecord/edsair,edsair.doi...........0dee98713c759468bd3c4fe482847393)).
- Anything that hides text the eye has already passed is actively harmful, because comprehension depends on regressions ([Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148)).
- The one "pushes you faster" method with real evidence is the Reading Acceleration Program, which improved fluency and comprehension in dyslexic and typical adults ([Breznitz et al. 2013, Nature Communications](https://www.nature.com/articles/ncomms2488)).
- Recommendation: add **Lightbox (line focus, 1/3/5 lines)**, **Band (tinted bar)**, **Pace (opt-in auto-advance with the hand as throttle)**, and an experimental **Phrase** snap.

## The big picture: what speed reading research says

The definitive review is Rayner, Schotter, Masson, Potter and Treiman, "So much to read, so little time," Psychological Science in the Public Interest 17(1), 2016 ([SAGE](https://journals.sagepub.com/doi/10.1177/1529100615625998), [APS summary](https://www.psychologicalscience.org/publications/speed_reading.html)).
It concludes readers are unlikely to double or triple speed (about 250 to 500-750 WPM) while understanding text as well as at normal speed ([APS summary](https://www.psychologicalscience.org/publications/speed_reading.html)).
It reports that eye movements take no more than about 10% of reading time, so techniques that "fix the eyes" have little to save ([APS Observer](https://www.psychologicalscience.org/observer/speed-reading-promises-are-too-good-to-be-true-scientists-find-2)).
It finds that modest gains come from ordinary practice, and that spending less time on text means understanding it less ([EurekAlert](https://www.eurekalert.org/news-releases/726232)).
Implication for Readr: a pacer earns its keep through **attention, place-keeping and comfort**, not raw speed, so styles should be judged on those terms.

## Style by style

### 1. Reading ruler / line focus / masking

**What it looks like.**
Microsoft Immersive Reader's Line Focus shows a strip of 1, 3, or 5 lines and dims the rest of the page ([Microsoft Support](https://support.microsoft.com/en-US/education/use-line-focus-in-immersive-reader-for-office-for-the-web-and-onenote)).
In Edge, the arrow keys move the focus strip up and down ([Microsoft Support](https://support.microsoft.com/en-us/education/use-immersive-reader-in-microsoft-edge-1)).
Niklaus, Cai, Bylinskii and Wallace (CHI 2023) tested four digital rulers: Grey Bar, Lightbox, Shade, and Underline ([Adobe Research](https://research.adobe.com/publication/digital-reading-rulers-evaluating-inclusively-designed-rulers-for-readers-with-dyslexia-and-without)).
Physical rulers they modeled are transparent colored plastic strips ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).

**Evidence.**
With 91 readers with dyslexia and 86 without, many readers benefited on speed, comprehension, or preference, with the largest gains among readers with dyslexia ([Adobe Research](https://research.adobe.com/publication/digital-reading-rulers-evaluating-inclusively-designed-rulers-for-readers-with-dyslexia-and-without)).
Grey Bar, Shade and Underline gave about 10-20 WPM over no ruler; readers with dyslexia gained most with Grey Bar but tended to prefer Lightbox; readers without dyslexia did not read faster but many preferred having a ruler ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).
No single ruler style was best for everyone, which argues for offering several as selectable styles ([readabilitymatters.org](https://readabilitymatters.org/?p=8430)).
Note that Readr's current `finger` style is effectively the Underline ruler, so it already sits on the best evidence in this report.
A related "reading window" effect: high schoolers with dyslexia read faster and understood more on a small e-reader showing few words per line, especially the weakest decoders ([Schneps et al. 2013, PLoS ONE](https://pmc.ncbi.nlm.nih.gov/articles/PMC3734020)).
A 2023 paper notes there are no published efficacy studies of Immersive Reader's line focus itself ([Reading and Writing, 2023](https://link.springer.com/10.1007/s11145-023-10423-5)).
An independent RCT of Immersive Reader overall in 20 English primary schools found no significant difference versus control, with low implementation fidelity ([RAND Europe](https://www.rand.org/pubs/research_reports/RR4208.html)).
A 2026 study of hover-driven line, sentence and paragraph highlighting (n=80) found no significant difference in comprehension or speed, but sentence-level highlighting raised perceived attention ([Vatány et al. 2026, Visible Language](https://journals.uc.edu/index.php/vl/article/view/8818)).
That study is the closest analog to Readr's pointer-driven model, and its result fits the theme: comfort and focus, not speed.

**Who it helps.** Readers with dyslexia most; others mostly on preference and focus ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).

**Feasibility.** Excellent.
A Shade/Lightbox needs only the current line's top and bottom plus the screen bounds: draw dim rectangles above and below.
A 3- or 5-line window needs neighbor line boxes, which the OCR band already returns (`PacerEngine.neighbor(of:below:)`).
Risk: the OCR band may not reach 2 lines away on large text, so fall back to line-height multiples.

**Build cost.** Low (about a day): two or four filled rects with an alpha dial, line-count setting 1/3/5.

### 2. Colored highlight band / tint ("Grey Bar", Helperbird ruler)

**What it looks like.** A translucent colored bar sitting on the current line.
Helperbird's ruler is a colored bar over the line being read, any color, adjustable height, movable anywhere ([Helperbird](https://www.helperbird.com/features/ruler/)).

**Evidence.** Grey Bar gave the largest speed gains for readers with dyslexia in the CHI 2023 study ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).
The **color** itself should be treated as preference only (see colored overlays below).

**Feasibility.** Trivial - fill the line rect that the underline already uses, with blend and alpha.

**Build cost.** Very low (hours).

### 3. Colored overlays / Irlen lenses (page-wide tint)

**What it looks like.** A tinted sheet over the whole page or screen.

**Evidence.** Negative.
Griffiths, Taylor, Henderson and Barrett's systematic review (51 items, Cochrane risk-of-bias) found most studies at high or uncertain bias, lower-bias studies supporting benefits less, and concluded colored lenses or overlays "cannot be endorsed," with clinical benefits likely placebo, practice, or Hawthorne effects ([Ophthalmic Physiol Opt 2016](https://eprints.whiterose.ac.uk/id/eprint/104441/)).
A 2019 systematic review of Irlen syndrome reported no evidence of treatment effectiveness ([Arq Neuro-Psiquiatr](https://www.scielo.br/j/anp/a/hBbLhfnC9tvVypQzknnS7hg/?lang=en)).

**Who it helps.** Comfort preference only; do not market as a dyslexia treatment.

**Feasibility.** Trivial (full-screen tint window), and macOS Display color filters already exist.

**Build cost.** Very low, but low value; at most expose band color, not a "therapy" mode.

### 4. BeeLine Reader color gradients

**What it looks like.** Each line's text runs through a color gradient, and the end of one line matches the start of the next to aid the line return ([BeeLine via CreativePro](https://creativepro.com/beeline-reader-makes-text-more-readable-with-gradients)).

**Evidence.** Mixed to weak.
An independent study found speed gains only for second graders reading long, tightly spaced lines, slower reading on well-formatted text, and possible comprehension costs for third graders ([Koornneef and Kraal 2022, Computers in Human Behavior Reports](https://doaj.org/article/b48617b6416f4030ae9bf57ab79d1318), [Leiden summary](https://www.universiteitleiden.nl/en/research/research-output/social-and-behavioural-sciences/digital-reading-applications-bring-color-to-reading)).
The authors conclude it "might be useful, but only for some beginning readers in some situations" ([Leiden](https://www.universiteitleiden.nl/en/research/research-output/social-and-behavioural-sciences/digital-reading-applications-bring-color-to-reading)).
A WestEd evaluation exists but was commissioned by the developers ([WestEd/RIF PDF](https://www.rif.org/sites/default/files/documents/2019/10/24/Support_Materials/BeeLineWestEdStudyFinal.pdf)).

**Feasibility.** Poor.
The effect depends on recoloring the glyphs, which an overlay cannot do on arbitrary text.
An approximation is a gradient-tinted band behind the line, whose color at the right edge matches the next line's left edge, keeping the line-return cue without glyph recoloring.

**Build cost.** Low for the band approximation; high (OCR plus re-render of text into the overlay) for true glyph color.

### 5. Bionic Reading

**What it looks like.** The first part of each word is bolded.

**Evidence.** Negative.
Snell found no difference in reading times across 100 paragraphs in Bionic versus normal font ([Acta Psychologica 2024](https://pubmed.ncbi.nlm.nih.gov/38723450/)).
Readwise's paired test of 1,916 readers found 325.3 vs 327.9 WPM and 88% comprehension in both ([Readwise](https://blog.readwise.io/bionic-reading-results/)).
A 2025 eye-tracking study found Bionic font did not significantly change eye movements ([PMC](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12565662/)).
These tests used skilled adults, so readers with dyslexia remain untested ([ScienceBlog summary](https://scienceblog.com/?p=600457)).

**Feasibility.** Poor - needs text re-rendering.

**Build cost.** High, for a style with no benefit. Do not build.

### 6. RSVP (Spritz, Kindle Word Runner)

**What it looks like.** One word at a time flashed in a fixed spot; Kindle Word Runner offered 100-900 WPM and slowed for long words ([Liliputing](https://liliputing.com/amazons-word-runner-might-help-you-read-faster/)).

**Evidence.** Negative for comprehension at speed.
Blocking regressions with a trailing mask hurt comprehension in both easy and ambiguous sentences ([Schotter, Tran and Rayner 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148), [UCSD](https://today.ucsd.edu/story/dont_believe_what_you_read_only_once_speed_reading_apps_may_impair_reading)).
Spritz impaired literal comprehension and increased visual fatigue, linked to suppressed parafoveal processing, regressions and blinks ([Le Fevre et al. 2015, Computers in Human Behavior](https://katalog.lib.cas.cz/KNAV/EdsRecord/edsair,edsair.doi...........0dee98713c759468bd3c4fe482847393)).
At 250-450 WPM, one study found no comprehension difference at the lower rates ([Di Nocera et al. 2018](https://iris.uniroma1.it/retrieve/e3835320-f382-15e8-e053-a505fe0a3de9/Di-Nocera_Rapid_2018.pdf)).
Rayner et al. 2016 conclude that eliminating eye movements generally impairs recall at faster speeds ([Language Log summary](https://languagelog.ldc.upenn.edu/nll/?p=12234)).

**Feasibility.** Moderate: it would be a floating word panel fed by OCR text, not an overlay on the real line, so it leaves the "finger on paper" metaphor.

**Build cost.** Medium. Low value; skip as a pacer style.

### 7. Moving dot / caret

**What it looks like.** A small dot or caret under or above the current word instead of an underline.

**Evidence.** No controlled study found; it is a visual variant of the Underline ruler.

**Feasibility.** Trivial - reuse `word` snapping, draw a circle.

**Build cost.** Hours. Cosmetic option at most.

### 8. Meta-guiding (finger or pen pacing; Evelyn Wood, Tim Ferriss)

**What it looks like.** Running a finger or pen cap under each line; Ferriss prescribes tracking at about one line per second and practicing at three times the target speed ([tim.blog 2009](https://tim.blog/2009/07/30/speed-reading-and-accelerated-learning/)).

**Evidence.** Speed claims come from practitioners, not controlled trials; Ferriss's own figure is his estimate ([tim.blog 2009](https://tim.blog/2009/07/30/speed-reading-and-accelerated-learning/)).
Rayner et al. caution against any method promising to double or triple speed without losing comprehension ([APS](https://www.psychologicalscience.org/publications/speed_reading.html)).
The place-keeping part of the technique is what the Underline ruler data support ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).

**Feasibility.** This is Readr's existing model.

**Build cost.** None; it is the `finger` style.

### 9. Auto-pace / teleprompter / accelerated reading

**What it looks like.** The guide advances on its own at a set rate.
Breznitz's Reading Acceleration Program erased text letter by letter at an adaptively rising rate ([Haifa](https://cris.haifa.ac.il/en/publications/reading-training-by-means-of-disappearing-text-effects-on-reading/)).
Voice Dream's Focused Reading Mode auto-scrolls so the spoken word and line stay centered ([Voice Dream support](https://supportapp.freshdesk.com/support/solutions/articles/154000153109-getting-started)).

**Evidence.** The strongest positive evidence for any "faster" intervention.
A time-constrained acceleration protocol improved comprehension and fluency for adult dyslexic and typical readers, with gains retained at 6 months ([Breznitz et al. 2013, Nature Communications](https://www.nature.com/articles/ncomms2488)).
A 2024 study found accelerated reading produced larger offline speed gains than non-accelerated reading ([Frontiers in Psychology 2024](https://frontiersin.org/journals/psychology/articles/10.3389/fpsyg.2024.1394579/pdf)).
Fixed-rate erasure worked as well as adaptive erasure in young typical adults ([Bar-Kochva 2015](https://www.pedocs.de/volltexte/2019/17875/pdf/Bar-Kochva_2015_enhancing_fluency_in_reading_A.pdf)).
Caveat: RAP's benefit is a **training** effect, and its erasure of passed text conflicts with Schotter's finding that regressions support comprehension ([Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148)).
So Readr should borrow the time pressure, not the erasure.

**Feasibility.** Good: advance the underline at a set WPM along word boxes, with line returns via the existing next-line logic.
It breaks the README's "Nothing moves on its own" promise, so it must be an explicit opt-in style where the hand nudges speed up or down and holding still pauses.
OCR only covers a band, so the engine must re-OCR as the guide drops lines, which `replaceLines` already supports.

**Build cost.** Medium (about 2-4 days): timer-driven advance, WPM dial, hand-as-throttle mapping, re-OCR prefetch.

### 10. Phrase / chunk highlighting

**What it looks like.** The guide snaps to a phrase (a few words) rather than a single word.

**Evidence.** Mixed.
Studies of chunked text report conflicting results for skilled adults ([Keenan, Visible Language](https://journals.uc.edu/index.php/vl/article/download/5377/4241/7054)).
For EFL learners, the positive effect of chunking assistance was not clearly detected ([Yamashita and Ichikawa](https://scholarspace.manoa.hawaii.edu/items/6b1318cf-c5ae-477f-970e-d80631b6a993)).
Sentence-level hover highlighting improved perceived attention but not measured performance ([Vatány et al. 2026](https://journals.uc.edu/index.php/vl/article/view/8818)).

**Feasibility.** Moderate: OCR gives the line's string, Apple's NaturalLanguage tagger can mark phrase boundaries, and word boxes map them back to x-ranges.
Phrases that wrap across lines need two rects.

**Build cost.** Medium (about 2-3 days), mostly the text-to-box mapping.

### 11. Speech-synced highlighting (Speechify, Voice Dream, Immersive Reader read-aloud)

**What it looks like.** The spoken word or sentence is highlighted; Speechify's web app highlights the sentence being read ([Speechify](https://speechify.com/blog/how-do-i-enable-text-highlighting-on-the-computer/)), and Voice Dream highlights words and lines in sync ([Disabled World](https://www.disabled-world.com/assistivedevices/apps/voice-dream.php)).

**Evidence.** TTS improved comprehension for 8-12-year-olds with reading and language difficulties, with and without highlighting, and highlighting's own added value was unclear ([Ann Dyslexia 2023](https://pubmed.ncbi.nlm.nih.gov/37119436/)).

**Feasibility.** Readr already ships this as Speak read-along (README "Speak").
The new pacer styles should be reusable as the read-along's look, so Lightbox and Band follow speech too.

**Build cost.** Low once styles are shared between pacer and read-along.

## Ranked recommendation

1. **Lightbox (line focus)** - dim everything except the current line, with a 1/3/5-line window and a dim-strength dial.
   Best evidence for the people who need it most, a familiar Immersive Reader precedent, and cheap to draw ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs), [Microsoft](https://support.microsoft.com/en-US/education/use-line-focus-in-immersive-reader-for-office-for-the-web-and-onenote)).
2. **Band (Grey Bar)** - translucent tinted bar on the current line, color selectable.
   Largest dyslexia speed gains in CHI 2023, and nearly free to build ([Adobe blog](https://blog.adobe.com/en/publish/2023/04/25/new-adobe-research-examines-user-centric-designs-diverse-digital-reading-needs)).
3. **Pace (opt-in)** - underline advances at a set WPM, the hand speeds it up, slows it, or pauses it, and passed text is never hidden.
   Borrows the one accelerated-reading method with real evidence while respecting regressions ([Breznitz et al. 2013](https://www.nature.com/articles/ncomms2488), [Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148)).
4. **Phrase (experimental)** - snap to phrase chunks instead of words; ship labeled experimental because evidence is mixed ([Vatány et al. 2026](https://journals.uc.edu/index.php/vl/article/view/8818)).
5. Optional cosmetic: **Dot** caret variant of `word`, no evidence either way.

Do not build: Bionic Reading, true BeeLine glyph gradients, RSVP, Irlen-style "therapy" tints, or any trailing mask that hides read text.

Design notes that fall out of the evidence:
- No single style wins for everyone, so styles should be cheap to switch, ideally from the hold gesture itself ([readabilitymatters.org](https://readabilitymatters.org/?p=8430)).
- Never hide or erase already-read text; only dim it lightly ([Schotter et al. 2014](https://journals.sagepub.com/doi/abs/10.1177/0956797614531148)).
- Frame the feature as focus and place-keeping, not "read 3x faster" ([Rayner et al. 2016](https://www.psychologicalscience.org/publications/speed_reading.html)).

## Comparison

| Style | Evidence | Who it helps | Overlay feasibility | Build cost | Verdict |
|---|---|---|---|---|---|
| Underline ruler (current `finger`) | Positive, CHI 2023 | Dyslexia most | Done | - | Keep |
| Lightbox / line focus 1/3/5 | Positive, CHI 2023; no direct test of MS Line Focus | Dyslexia, focus | Excellent | Low | **Add #1** |
| Band (Grey Bar) | Positive, largest dyslexia gain | Dyslexia | Excellent | Very low | **Add #2** |
| Pace (auto-advance) | Positive as training (RAP) | Dyslexic and typical adults | Good | Medium | **Add #3, opt-in** |
| Phrase chunk | Mixed | L2, some readers | Moderate | Medium | **Add #4, experimental** |
| Dot caret | None | Preference | Excellent | Very low | Optional |
| BeeLine gradient | Mixed, weak | Some beginning readers | Poor (band approx only) | Low/High | Skip |
| Bionic Reading | Negative | None shown | Poor | High | Skip |
| RSVP | Negative on comprehension | Short skims | Leaves the page | Medium | Skip |
| Colored overlays / Irlen | Negative (placebo-level) | Comfort only | Trivial | Very low | Skip as therapy |
| Speech-synced highlight | TTS positive, highlight unclear | Struggling readers | Already shipped | Low | Reuse new styles |
