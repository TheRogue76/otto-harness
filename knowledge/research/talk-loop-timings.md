---
type: Analysis
title: "The talking loop, timed before it is built"
description: "A request on the fixture through a coding agent that is kept running and writes lines which run as they arrive: 16 of 16 passed, the first action done 1.4 s after the request and a simple task finished in 1.6 to 1.9 s, against 7 to 36 s for an agent started for the task with Otto's tools, and 0.2 s for a line with no model; a second look at the window costs a turn of about 2 s; low effort was no faster and failed once; a local model behind an API is as fast once loaded and passed 20 of 24, failing where it said done too soon; a hosted model by API, speech to text and pictures weren't measured."
tags: [measurement, voice, talk, model-loop, speed, coding-agent]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T22:10:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-26T22:10:00Z }
stale_after: 2027-03-26T00:00:00Z
sources:
  - id: run
    resource: "A rig that keeps one Claude Code process up (`--print` with `stream-json` in and out, partial messages, none of its own tools, no MCP servers, Otto's `help` in the system prompt), gives it a request and the window's listing, and runs each line of the reply through `otto-dev do` as it is completed; on the fixture, on the development Mac (M3 Pro), macOS 27.2, the dev helper of 3.0.0, Claude Code 2.1.354 with its Haiku model, 26 December 2026"
    title: The loop on the fixture
    author: claude-code/claude-fable-5-2
  - id: local
    resource: "The same rig with a streamed request to a local server in place of the kept agent, `/v1/chat/completions` and `/v1/messages`, temperature 0, 26 December 2026"
    title: The loop with a model on the computer
    author: claude-code/claude-opus-5-6
---

Step 1 of [Otto for people](/plan/otto-for-people.md): whether a model
loop made of what Otto has is fast enough to be worth building, and
whether a coding agent can power it. It is, and it can.

# What was run

Four requests on the fixture, four times each, typed (no speech):[^run]
press a button twice, fill a field, change two controls, and open a
sheet and close it again. The last needs a second look at the window,
because the sheet's button isn't in the first listing. Each was checked
in the app afterwards, not by the model's word. (The check of the two
controls proves the slider only on its first run; after that it already
had the value.)

The model got the request, the window's listing (one line of about 700
characters for this window) and, as its system prompt, Otto's `help`
(3.7 KB). It answered in lines. About 5,000 tokens went in per request,
nearly all read from the cache, and about 20 came out.

# What it took

| | Result |
|---|---|
| A line with no model, through the command line | 0.20 s (median of 20) |
| Kept agent: first words of the reply | 0.99 s after the request (0.71 to 1.92) |
| Kept agent: first action done | 1.41 s (0.98 to 2.30) |
| Kept agent: a request that needs one reply | 1.63, 1.88 and 1.87 s (medians of the three) |
| Kept agent: the request that needs a second look | 4.06 s (3.73 to 7.02), in two or three turns |
| Kept agent: passed | 16 of 16 |
| The first request after the process starts | 4.0 and 4.6 s |
| An agent started for the task, with Otto's three tools | 6.6, 9.9 and 35.5 s, in 2 to 6 turns; all three passed |

Inside the loop a line took 0.30 s and a listing 0.14 s, each a new
`otto-dev` process; a loop inside one process would save the starts.

# What it says

- **A coding agent can power the loop.** Kept running with its own
  tools off, it starts writing in about a second, and no API key is
  involved.
- **Running lines as they arrive is where the time goes away.** The
  same model with tools needs a turn to look, a turn to act and a turn
  to say so. Given the listing with the request and asked for lines, it
  needs one.
- **Each further look costs a turn of about 2 s.** A reply's changes
  can't reach a model in the middle of its answer. Requests that fit in
  one listing are the fast ones.
- **The first request pays for the start**, about 4 s, so the process
  should be up before the user speaks.
- **Low effort didn't help.** With `--effort low` the first words came
  no sooner (0.94 s) and one of eight requests was left half done.

# The API route, with a model on the computer

The same requests, three times each, to a mixture-of-experts model of 35
billion parameters served on the same Mac by a local server, streamed in
OpenAI's form and in Anthropic's, thinking off.[^local] This measures a
local model, and that the API route works in both forms. It says nothing of
how fast a hosted model answers: there was no key to measure one with.

| | OpenAI's form | Anthropic's form |
|---|---|---|
| First words | 0.83 s | 0.78 s |
| First action done | 1.34 s | 1.32 s |
| A request that needs one reply | 1.64 s | 1.63 s |
| Passed | 10 of 12 | 10 of 12 |

- **A local model is as fast as the kept agent** once it is loaded.
  Loading took 20 s, so it has to be loaded before the user speaks, and it
  holds most of the memory it needs while it waits.
- **All four failures were the same**: it opened the sheet, said it was
  done and never looked again. So `done` can't be taken at its word when
  something new has just appeared in the window: the loop should show the
  model the window once more.
- **What the prompt shows is what a small model writes.** With the help and
  the listing given as `do` answers them, starting with `=`, it began its
  own lines with `=`, and they failed. Without the mark, and with one
  worked example, it wrote clean lines.

# Not measured

A hosted model by API, the time speech to text adds, a picture against a
listing, and anything harder than the fixture.

[^run]: The loop on the fixture
[^local]: The loop with a model on the computer
