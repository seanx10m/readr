# Chunk-jump pacer - fixations, chunk size, and line length

Date: 2026-11-28.
Scope: a third pacer movement, `PacerStyle.chunk`, where the guide jumps between a few fixed stops per line instead of sweeping or snapping to every word.
Question: how many characters can a reader take in per stop, how long is a typical book line, and how many stops per line should the default be?

## TL;DR

- A typical printed book line is about 60 characters, which is about 10 words, so Sean's guess is right ([Bringhurst via webtypography.net](https://webtypography.net/2.1.2), [Norvig word lengths](https://norvig.com/mayzner.html)).
- Three stops on such a line is about 20 characters per stop.
- The eye-tracking evidence says a reader identifies words only about 7-8 letters right of where the eye rests, and makes 7-9 fixations per line in normal reading ([Rayner 1998](http://wexler.free.fr/library/files/rayner%20(1998)%20eye%20movements%20in%20reading%20and%20information%20processing.%2020%20years%20of%20research.pdf), [Rayner 2009](https://pages.ucsd.edu/~bkbergen/cogs200/Rayner-Bartlett.pdf)).
- So 3 stops per line is a skimming pace, not a full-reading pace; 5-6 stops matches what the eyes really do.
- Readr's default chunk is 3.5 Readr words (about 3 stops on a typical line, Sean's design), on a 2-6 word dial, so a wide web line gets more stops and a short line fewer.
- Kwik and other teachers claim readers can learn to take in groups of words per glance; the evidence says the span cannot be trained wider ([Rayner et al. 2016](https://journals.sagepub.com/doi/full/10.1177/1529100615623267)).
  A chunk pacer earns its keep through place-keeping and rhythm, the same case as the other guides ([2026-11-24 report](2026-11-24-visual-pacer-styles.md)).

## A. What Jim Kwik claims

- *Limitless* has a section "Visual pacer: give your reading the finger" and says studies show the finger raises reading rate, without naming the studies ([Goodreads highlights](https://www.goodreads.com/notes/49994260-limitless/74163445-ferdynando?page=9)).
- It has an "Expand your peripheral vision" section: "skilled readers see groups of words (or ideas) and not the individual words" (same source).
- It calls subvocalization "your inner voice" and says it caps speed at a couple hundred WPM, and that above 300-350 WPM subvocalizing becomes impossible (same source).
- On podcasts he puts the pacer's gain at 25-50% ([Success podcast notes](https://www.successpodcast.com/show-notes/2017/11/15/how-to-learn-more-in-record-time-speed-reading-concentration-memory-with-jim-kwik)); his course claims "300% faster in 21 days" ([Kwik Brain](https://kwikbrain.com/products/reading)).
- Not found: a words-per-fixation number from Kwik, or a "3 stops per line" drill in his own words.
  Do not credit "3 stops per line" to Kwik without a page citation.

## B. Other speed-reading teachers (claims only)

- Tim Ferriss: start one word in from the first word of each line and end one word in from the last, at one line per second, then move to three words in ([tim.blog 2009](https://tim.blog/2009/07/30/speed-reading-and-accelerated-learning/)).
- Tony Buzan: fixations of a quarter second taking in groups of three to five words; 1,000 WPM as six words per fixation at four fixations per second ([The National](https://www.thenationalnews.com/business/speed-reading-guru-reveals-how-to-read-1-000-words-per-minute-1.163602)).
- Abby Marks-Beale (secondhand, unverified): only about five words per line carry the meaning ([summary](https://mindup-frontend-public.pages.dev/blog/10-days-to-faster-reading-20260227)).
- Evelyn Wood: no primary source found for her fixation numbers ([APS](https://www.psychologicalscience.org/publications/speed_reading.html)).

## C. What the eye-tracking evidence supports

Sources: Rayner 1998 and 2009 reviews, linked above.

| Measure | Value |
|---|---|
| Fixation duration | 225-250 ms on average (50 to 600 ms range) |
| Forward saccade | 7-9 letter spaces on average (1 to 20 range) |
| Regressions | 10-15% of saccades |
| Perceptual span | 3-4 characters left of fixation, 14-15 right |
| Word identification span | no more than 7-8 letters right of fixation |
| Skipping | 2-3 letter words fixated about 25% of the time; 8+ letter words almost always |
| Landing spot | between the start and middle of a word |
| Line ends | first and last fixations sit 5-7 letters in from the line ends |

- Masking everything past the next word slows reading only about 10%; two words of preview gives almost no slowdown (Rayner 2009).
- A manipulation meant to enlarge the perceptual span did not enlarge it, and there is no evidence training lets people dramatically raise speed while keeping comprehension; eye movements are at most about 10% of reading time ([Rayner et al. 2016](https://journals.sagepub.com/doi/full/10.1177/1529100615623267)).
- Speed readers at 600-700 WPM move their eyes like skimmers, with fewer fixations, and comprehension drops substantially ([Just et al. 1982 via Perfetti](https://sites.pitt.edu/~perfetti/Eye%20Movements%20During%20Reading.htm)).
- Eye-movement training was no better than ordinary reading practice in Tinker's reviews ([summary](https://publishup.uni-potsdam.de/files/3926/Dyslexics_1983.pdf)), and there is no peer-reviewed trial of Taylor's Controlled Reader or tachistoscope drills.

## D. Typical line length

- Print: Bringhurst's range is 45-75 characters, with 66 as the ideal, letters and spaces counted ([webtypography.net](https://webtypography.net/2.1.2)).
- An English word averages 4.79 letters, so about 5.8 characters with its space ([Norvig](https://norvig.com/mayzner.html)).
- A 55-60 character trade paperback line holds about 10 words; a 66-character line about 11.
- Screens run wider: one study found 100 characters per line read fastest on screen, while readers preferred 45-72 ([O'Reilly summary of Dyson](https://oreilly.com/library/view/100-things-every/9780132658638/ch18.html)).

## Design: the smart character-limit floor

Implemented in `Sources/ReadrPacer/ChunkPlanner.swift`.

1. Measure each word in characters: the OCR word text when Readr has it, else the word box width at about half an em per character.
2. Characters per stop = chunk size in Readr words (setting, default 3.5) x 6.
   A Readr word is 6 characters, the average English word (4.8 letters) plus its space, the way typing's words-per-minute counts a 5-character "standard word".
   At 3.5 words a stop is 21 characters, so a typical 60-character book line gets 3 stops.
3. Stops on this line = line characters / characters per stop, rounded, at least 1.
   A 60-character line gets 3, a 100-character web line 5, a 15-character paragraph end 1.
4. Break after the word whose end is nearest each even split point, so stops are balanced and never split a word.
5. Floor: no stop may be smaller than 45% of a stop (never below 6 characters).
   A stop under the floor folds into its smaller neighbor, so a lone "a", "of" or "the" never gets its own stop.
6. The hand still drives: the stop nearest the hand is shown, as in word-by-word mode, so nothing moves on its own.

Two looks for the jump, under Settings -> Pacer -> Jump:

- **Slide**: the mark glides to the next stop in 120 ms, well inside one fixation.
- **Hop**: the mark jumps to the next stop along a small arc over the line in 160 ms.
  Real saccades run roughly straight along the line, so the arc is a visual cue for "jump", not a model of the eye.
- **Appear**: the mark is simply there at the next stop and fades in over 70 ms, with no motion.

Small faint grey dots sit above every stop on every line the guide has read, and they never move or change while the hand moves.
With a hand-driven finger the reader always knows where the guide goes next; a jumping mark takes that away, and the dots give it back.
They sit above the line, away from the underline the eye follows, and are grey, not the mark's color, so they read as a map of the page rather than a second mark.
Sean found anything that pops up or changes as you read distracting, which is why they are static.
They can be turned off (Show the stops).

All three work with every mark (Underline, Pointer, Dot, Highlight, Box, Driver) and every guide (Underline, Band, Spotlight); the band and spotlight still cover the whole line.

Open choices for Sean:

- Default chunk size: 3.5 Readr words (his design, a brisk skimming pace) or about 2 (closer to natural fixations).
- Whether the first and last stops should sit a little in from the line ends, as real fixations do (5-7 letters in); today they cover the line edge to edge.

![Chunk jump in TextEdit: Slide on top, Appear below](media/chunk-jump-demo.gif)

Recorded from the real app with `readr://pacer/demo?pace=4&record=<folder>`: Slide on top, Appear below, Box mark.
