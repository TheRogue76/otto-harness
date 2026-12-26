---
type: Design
title: "Talking to Otto"
description: "The design, before any of it is built, of the parts that serve a person directly: a request Otto knows runs as lines with no model, anything else goes to a model loop that reads the window as text and writes lines that run as they arrive, powered by a coding agent, an API key or a local model; the app window, the setup and the bar; and what the Mac's speech framework and a coding agent's command line offer for it."
tags: [design, voice, talk, model-loop, app, speech, draft]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T21:30:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: canvas
    resource: a private design canvas, December 2026
    title: "Otto for people: app window, setup and talk bar (design canvas, private)"
    author: claude-code/claude-fable-5-2
  - id: speech
    resource: "The Speech framework's Swift interface in the macOS 27.2 SDK, read on 26 December 2026"
    title: Speech.framework, arm64e-apple-macos.swiftinterface
    author: Apple
  - id: cli
    resource: "`claude --help`, Claude Code 2.1.354, read on 26 December 2026"
    title: Claude Code's command line options
    author: Anthropic
---

The decisions behind this are in [Otto for people](/plan/otto-for-people.md).
Nothing here is built, and what is marked as to be measured may change it.

# The loop

```mermaid
flowchart TD
    you["You: hold a key and speak, or type"] --> stt["Speech to text, on the computer"]
    stt --> known{"A request Otto knows?"}
    known -- yes --> lines["Lines of do"]
    known -- no --> brain["The thinking you chose"]
    brain -- "lines, as a stream" --> lines
    lines --> apps["Apps: Mac, Linux, simulators, Android"]
    lines -- "what changed" --> brain
```

- **A request Otto knows** is matched to [lines](/design/lines.md) and
  run. The lines already cover what the other tools' fixed commands do
  (`scroll`, `key`, `launch`, `menu`) and more, since `press "Save"`
  finds a control by its name with no model.
- **Anything else** goes to the thinking the user chose, with the
  request and the window's listing as text. It answers in lines, and
  each line runs when it is complete, while the next is still being
  written. A line's reply says what changed, which goes back, so a
  second question about whether the step worked is often not needed.
- **A picture is sent only when it is asked for**, as an agent does
  with `see` today. To be measured: how much sooner a model starts on a
  listing than on a picture.
- While the user speaks, the window can be read, so the listing is
  ready when the speech ends. To be measured.

# What does the thinking

One shape for all of them: the request and a listing go in, lines come
out as a stream.

| Kind | How | Who pays |
|---|---|---|
| A coding agent | Its command line, kept running, with its own tools off | The user's plan |
| An API key | A streamed request to the model's API | The user, to that company |
| A model on the computer or a server of the user's | An OpenAI-compatible address | Nobody |
| Nothing | Only the requests Otto knows | Nobody |

# What the user sees

Drawn on the design canvas and accepted as the direction.[^canvas]

- **The app window.** Its home shows what the menu bar panel shows
  (agents at work, Stop, permissions) and offers talking as a card. The
  [Control Tower](/design/ui-control-tower.md) stays.
- **The setup.** First the voice: say "scroll down" and a practice page
  moves, with no model and no account. Then the choice of what does the
  thinking, the shortcut, and a few requests to try. Every step can be
  left.
- **The bar.** A small floating pill: waiting, listening with the words
  as they are heard, a known request done, the thinking at work with its
  steps and a stop button, pointing something out, and asking. It asks
  only when the user has turned a rule on.
- **The colours keep the Control Tower's rule**: orange means an agent
  is in control. Listening is white, because it is the user.
- **The options.** "Ask me before": nothing by default. Hiding
  passwords in pictures, dry run, and the update notice.

# What the platform offers

- **Speech to text on the Mac.** The Speech framework has
  `SpeechAnalyzer` with `SpeechTranscriber`, which reports results while
  the user is still speaking (`volatileResults`, `fastResults`) and
  keeps its models through `AssetInventory`. They need macOS 26; Otto's
  minimum is macOS 15, where only the older `SFSpeechRecognizer`
  exists.[^speech] Talking needs the Microphone permission, which Otto
  doesn't ask for today.
- **A coding agent kept running.** Claude Code's `--print` takes
  `--input-format stream-json` and `--output-format stream-json`, with
  `--include-partial-messages` for the text as it is written,
  `--tools ""` for none of its own tools, `--strict-mcp-config` and
  `--mcp-config` for which servers it sees, `--system-prompt`,
  `--model` and `--no-session-persistence`.[^cli] So one process can
  stay up and take request after request. Measured: its first words
  come about a second after the request and a simple request is done in
  under 2 s ([the loop, timed](/research/talk-loop-timings.md)); an API
  is still to be measured beside it.
- **Where the lines are read.** The parser of lines is in
  `HarnessClient`, which the command line, the MCP server and the Linux
  Control Tower link and the Mac helper doesn't. A loop that runs as a
  client of the helper, as an agent does, gets pairing, the journal, the
  policy, the claims and Stop as they are.

# Not settled

- The names of the command and the lines.
- Speech to text on Linux, where the system has none.
- Whether the bar and the loop live in the helper app or beside it.

[^canvas]: The design canvas
[^speech]: The Speech framework's Swift interface
[^cli]: Claude Code's command line options
