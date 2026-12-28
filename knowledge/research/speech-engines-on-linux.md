---
type: Analysis
title: Speech engines on Linux, timed
description: Five streaming models for English timed on 700 made-up requests, and Parakeet Ultra, which hears a phrase at a time and is what Otto uses since 3.1.0-alpha.11, against the best of them.
tags: [research, linux, voice, talk]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-28T02:30:00Z }
stale_after: 2027-06-27T00:00:00Z
sources:
  - id: runs
    resource: "60 requests in 4 synthetic voices each (piper's libritts_r, 904 speakers), clean, spoken 1.35 times as fast, with noise at a signal to noise ratio of 12 dB and a quarter of the volume, and with a second voice at half the volume, plus 8 requests with the names Kourosh and Shirin; fed in pieces of 40 ms as if live, on one desktop processor of 2024 with 8 cores, 27 December 2026"
    title: The runs
    author: claude-code/claude-opus-5-6
  - id: sherpa
    resource: https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4
    title: sherpa-onnx 2.0.4
  - id: nemotron
    resource: https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b
    title: NVIDIA's Nemotron speech model for English
  - id: starts
    resource: "“Scroll up”, “scroll down”, “go back” and “close the window” in 24 synthetic voices each (piper's libritts_r), and with what a headset does to them made by hand: only up to 3.4 kHz, a quarter of the volume and quiet noise; the first 0.15 or 0.3 s cut off; 2.5 s of silence before them. 27 December 2026. No real headset"
    title: Short commands as a headset gives them
    author: claude-code/claude-opus-5-6
  - id: commands
    resource: "31 commands in 6 voices, 54 other requests in 4 and 24 sentences made to sound like commands in 4, each as it is, as a headset gives it, with noise at a signal to noise ratio of 7 dB and with the first 0.15 s cut off, with 50 names of apps and labels and with 7 commands and 43 names, 27 December 2026"
    title: Commands among the names
    author: claude-code/claude-opus-5-6
  - id: ultra
    resource: "15 sentences in 12 synthetic voices each (piper's libritts_r), 31 commands in 6 voices, 54 other requests and 24 sentences made to sound like commands in 4, each as it is, as a headset gives it and with noise at a signal to noise ratio of 7 dB, 2,034 recordings in all, with 50 names of apps and labels; sherpa-onnx 2.0.4 on one desktop processor of 2024 with 8 cores, 28 December 2026"
    title: Parakeet Ultra against Nemotron
    author: claude-code/claude-opus-5-6
  - id: export
    resource: https://github.com/k2-fsa/sherpa-onnx/issues/4595
    title: The int8 files of Ultra made anew on 24 December 2026
  - id: repeats
    resource: https://github.com/k2-fsa/sherpa-onnx/pull/4278
    title: Names repeated many times in one frame
  - id: suffix
    resource: https://github.com/k2-fsa/sherpa-onnx/pull/4193
    title: Words lost after half a name
---

# Parakeet Ultra, a phrase at a time

Moondream's Parakeet Ultra took Nemotron's place in 3.1.0-alpha.11, on the Mac
and on Linux, so that both hear the same. It isn't a streaming model: it is run
over the whole phrase again and again while somebody speaks.[^ultra]

| Right word for word | Nemotron, names at 1.5 | Ultra, names at 2.2 |
|---|---|---|
| 15 sentences with names of apps and people, 540 recordings | 300 | 356 |
| Names in them, of 396 | 305 | 312 |
| 31 commands, 558 | 388 | 413 |
| 54 other requests, 648 | 453 | 459 |
| 24 that sound like commands, 288 | 186 | 201 |
| All 2,034 | 1,327 | 1,429 |

What it gains is mostly in noise and over a headset. On clean everyday requests
it is a little behind (172 against 177 of 216).

**How long one run takes**, with 50 names, in milliseconds:

| Threads | 1 s of sound | 2 s | 5 s | 10 s | 20 s |
|---|---|---|---|---|---|
| 1 | 81 | 138 | 289 | 559 | 1115 |
| 2 | 49 | 83 | 169 | 323 | 642 |
| 4 | 37 | 59 | 112 | 212 | 401 |
| 8 | 54 | 82 | 124 | 193 | 368 |

It loads in 0.7 s and takes 1.16 GB.

- **How much names weigh**: of the 2,034 recordings, 1,409 were right at 1.5,
  1,429 at 2.2, 1,441 at 3 and 1,425 at 4, and names nobody said came up 12, 19,
  43 and 121 times. So they weigh 2.2.
- **Silence around the phrase gains nothing**, unlike with Nemotron.
- **It makes up words for silence** (“Google.”, “Cool.”), so it may only be run
  once somebody speaks.
- **Its first words change** as more is said: “Talk that to” became “Type back
  to school”, and it puts stops in and takes them back.
- **The int8 files were made anew on 24 December 2026**: the first ones heard
  clearly worse.[^export] The project replaces such files under the same name, so
  a pinned size and checksum can stop matching one day.
- **Two faults with names in sherpa-onnx 2.0.4**: with a wider search than 4 a
  name can be repeated many times over, mended after 2.0.4,[^repeats] and heavy
  names can lose the words after half a name, still open.[^suffix]

Everything below is about the streaming models, and holds for Nemotron.

# Requests understood word for word

Capitals, punctuation and the way numbers are written don't count.[^runs]

| Model | To download | Clean | Fast | Noise | Second voice | Memory |
|---|---|---|---|---|---|---|
| **Nemotron 0.6B, 560 ms** | 442 MB | 86% | 82% | 75% | 52% | 0.9 GB |
| Nemotron 0.6B, 160 ms | 442 MB | 81% | 79% | 68% | 45% | 0.9 GB |
| FastConformer, 80 ms | 98 MB | 56% | 51% | 42% | 8% | 0.24 GB |
| Vosk, small model | 40 MB | 60% | 57% | 41% | 6% | 0.17 GB |
| Zipformer 2023-06-26 | 296 MB | 29% | 28% | 13% | 15% | 0.15 GB |

- **The published error rates don't tell these apart**: those are for long read
  sentences, and requests are two to eight words with names of apps.
- Several of Nemotron's misses are only spelling (“ctrl”, “summarise”). It
  writes capitals and commas; the small ones don't.
- Parakeet 0.6B with 240 ms steps understood the few requests it was tried on,
  but its last words came after 0.7 to 1.1 s.

# How fast the chosen one is

With 4 threads: loaded in 1.1 s, the first words after 0.7 s (0.5 to 1.3), the
last 80 ms after the sound ends, 15% of one second's time for a second of
sound. With one thread the last words take 180 ms, so it fits slower
processors too.

# What it needs

- **Silence around the speech**, or the first and the last word are lost: 0.6 s
  before and 1 s after, handed over at once, so nobody waits for it. With 0.6 s
  after, 77% of clean requests were right instead of 87%.
- **Names to listen for, weighted gently.** With 40 names of apps and labels at
  a weight of 1.5, 91% of the clean requests were right instead of 87%, and 12%
  of those with the two names instead of none. At 2.5 it was 25% of those, and
  one word came out twice. At 4 the names are heard everywhere and nothing
  works. It takes the decoding method `modified_beam_search`, as fast here.
- **A vocabulary file for the names**, which the model's archive doesn't have.
  It can be made from `tokens.txt`: each token, a tab, and minus its line
  number; 0 for the two in angle brackets.

- **One voice at a time.** With a second voice at half the volume, 58 of 120
  requests went wrong: in 41 words were lost or misheard, in 9 nothing was
  heard, and in 8 words of the other voice came in. So a request mostly gets
  lost and is seldom added to.

# Giving it names, tried with 2.0.4

- `SherpaOnnxCreateOnlineStreamWithHotwords` takes them for one request, with a
  slash or a new line between them, and spells them with the vocabulary file, so
  no file of names is needed when the recognizer is made. A name with a
  character the model has no token for, such as é or 日, makes it leave out all
  of them, and print them to its error output.
- They count as they are written: “kourosh” does nothing where “Kourosh” helps.
- They can't be added once a request has begun.

# What a headset does to short commands

The thin sound of a headset costs little, and silence before the words nothing.
**What ruins them is a lost beginning**: of 24 “scroll up”s, with no names
told, 5 were right with the first 0.15 s cut off and none with 0.3 s (“roll up”,
“pull up” or nothing).[^starts] So the bar says
[when a headset can hear](/design/talk-linux.md#a-bluetooth-headset).

# Otto's own commands among the names

Told beside the names, seven beginnings of commands are heard better: “Scroll
up”, “Scroll down”, “Next tab”, “New tab”, “Open”, “Press” and “Switch to”. They
take the place of the last names, so there are still 50.[^commands]
Telling 57 gained nothing.

| Right word for word | As it is | Headset | Noise | 0.15 s cut off |
|---|---|---|---|---|
| 31 commands, names alone | 150 of 186 | 115 | 113 | 28 |
| with the commands | 150 | 119 | 119 | 38 |
| 54 other requests, names alone | 176 of 216 | 142 | 134 | 23 |
| with the commands | 175 | 142 | 131 | 31 |
| “Scroll up” and “scroll down” in 24 voices, names alone | 46 of 48 | 36 | 37 | 19 |
| with the commands | 47 | 41 | 41 | 39 |
| 24 that sound like commands, names alone | 77 of 96 | 62 | 50 | 5 |
| with the commands | 76 | 61 | 50 | 5 |

- **They have to be written as the model writes them**: “scroll up” hardly helps
  where “Scroll up” does.
- **What it costs is what nearly is a command.** Of 48 sentences with
  “stroll” or “crawl” 18 began with “Scroll”, against 5 with names alone.
- **A few others got worse too**: “open Maps” came out once with four “Open”,
  “scroll to the top” 1 time in 24 as “Scroll down to the top”, and with a cut
  beginning “type open the door slowly” lost its “Type” twice, and “send this to…” and “type
  a new…” began with “Open” once each.
- **“Close the window” is left out.** In a list with it, “close the tab” came out
  as “Close the” in 12 of 24, against 1, and “close the winter report”, “close the
  wind chart” and “clothes the winter collection” began with “Close the window”
  in 25 of 48, against none. Otto does such a part while the user still speaks.
- **“Undo”, “Reload”, “Go back” and “Select all” are left out** for the same
  reason. With the first two “and do the dishes” became “Undo the dishes” in 4 of
  16, against none, and “we load the truck” “Reload the truck” in 5, against 1. The
  price is that “undo” alone is still lost in 13 of 24.
- **“Roll up” isn't taken for “scroll up”.** Of the scrolls 10 came out as “roll”,
  “brawl”, “crawl” or “pull” with names alone, and 1 with the commands. What else
  was wrong was “Scroll” without its direction, “Go up”, or nothing, which can't
  be guessed.

[^runs]: The runs
[^starts]: Short commands as a headset gives them
[^commands]: Commands among the names
[^ultra]: Parakeet Ultra against Nemotron
[^export]: The int8 files made anew
[^repeats]: Names repeated
[^suffix]: Words lost after half a name
