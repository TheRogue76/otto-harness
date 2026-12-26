---
type: Analysis
title: "Freefall and Opensky compared with Otto"
description: "Two open-source voice agents for the desktop, read at their source on 26 December 2026: what each has that Otto lacks and the other way round, what makes their loops fast (a published explainer's claims hold up in Freefall's code, with its 24 ms figure leaving speech to text out), and how each did its prompt and first-run setup."
tags: [comparison, voice, speed, safety, setup, freefall, opensky]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T21:30:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-26T21:30:00Z }
stale_after: 2027-03-26T00:00:00Z
sources:
  - id: freefall
    resource: https://github.com/walidboulanouar/freefall/tree/b7b32ae2b153562d1a07366544dff691b331c76f
    title: Freefall's source at commit b7b32ae (26 December 2026); the README, BENCHMARKS.md and the files named below were read
    author: walidboulanouar
  - id: opensky
    resource: https://github.com/saadkamal/opensky/tree/7df710bba57fc4438735b2bcc1fcffee519dad6b
    title: Opensky's source at commit 7df710b (26 December 2026); the README, DESIGN.md, design/FLOWS.md, the guides under docs/ and the design screens were read
    author: saadkamal
  - id: video
    resource: https://www.youtube.com/watch?v=y3iiko9AFZc
    title: "NEW: Skydive's $100 Price Just Got Awkward (26 December 2026), read from its transcript"
    author: Better Stack
---

# What they are

Both are assistants a person talks to, made in December 2026 as open
alternatives to a hosted product that streams the screen and the voice
to a model. Each has its own model loop and a choice of models. Otto,
at 3.0, has no model and is driven by an agent from outside.

- **Freefall**: a Python "brain" (planner, decision model, safety gate),
  a Swift app for the Mac and Rust clients for Windows and Linux, which
  are previews. The Mac app isn't signed.[^freefall]
- **Opensky**: one Electron app for the Mac, Windows and Linux, signed
  and notarized on the first two.[^opensky]

# What each has

| | Freefall | Opensky | Otto 3.0 |
|---|---|---|---|
| Voice, a model loop, a choice of models | yes | yes | no |
| For coding agents | nine MCP tools: the screen as a picture, lines with pixel points, and starting a task for its own model | none; a command line that needs a model of its own | three tools, made for it |
| Mac | yes | yes | yes |
| Windows | preview | yes | no |
| Linux | X11 and Wayland | X11, GNOME, Hyprland | Wayland |
| iOS Simulator, Android | no | no | yes |
| Asks before sending, deleting, paying, signing in | yes, on by default | yes, on by default | no; rules are per app |
| Refuses to answer the system's permission prompts | yes | not looked for | no; it says one is in front |
| Hides password fields and password managers in pictures | yes | its own browser window skips password fields | no; typed text stays out of the journal |
| Dry run | yes | no | no |
| Points or draws for the user without acting | yes | yes | no |
| Tasks saved and run again | routines | workflows, learned by doing | flows, exported from the journal |
| Updates itself | yes | yes | no |
| Several agents at once, menus, tabs, long lists read to their end | no | no | yes |

Freefall gives a model the app's elements as numbered lines only for the
one app it is working in; otherwise the model sees pictures and writes
points.[^freefall] Opensky looks controls up by name through
accessibility to point and to press, up to 64 on the Mac and X11 and 96
on Windows, and otherwise sends a screenshot.[^opensky]

# What makes the loops fast

The explainer lists Freefall's speed measures.[^video] Each is in the
code:[^freefall]

| Claim | In the code |
|---|---|
| Simple requests skip the model | `src/freefall/instant.py`: a fixed grammar (open, scroll, tabs, zoom, find, back, press a key, click at the pointer, type) matched in `server/session.py` before any planner call. "Again" and "a little more" repeat the last scroll within 15 s |
| About 24 ms from letting go of the talk key to the first action | The published tables say so, for a simulated app that answers in 20 ms and with speech to text counted as 0 ms |
| A model's lines run as they arrive | `brain/loop.py`: each complete line of the stream goes to a dispatcher at once; `brain/stream_guard.py` keeps a repeated chunk from running a line twice |
| Small questions go to a faster model | `decide/base.py`: typed questions (was that meant for me, is the step done, is it risky). Typing into a named field skips the risk question (`risk_fast_path`), and `brain/table_proof.py` skips the done question when the elements already show the result |
| The screen is sent as it changes | A ScreenCaptureKit stream and `FrameGate.swift`: a frame goes out only when a 256 by 160 grid of samples differs, at most four a second, with one a second regardless |
| Confirmations are on by default and Esc twice in a second stops it | `confirmations: bool = True` in `config.py`; `KillSwitch(window: 1.0)` |

Not in the explainer: both start speech to text in the pause before the
key is let go (`audio/early.py` in Freefall; Opensky says the same of its
Whisper), and Freefall waits for the screen to go still instead of a
fixed time (`brain/settle.py`), as Otto does.

Every speed table of Freefall but one is a simulator with a stand-in
model. The one with real models: ten tasks on its fixture, three runs
each, 87% passed for the two best planners at 3.4 and 3.8 s a
task.[^freefall] Opensky's measured figures: 266 ms from the end of
speech to a scroll with Whisper on the computer and no model, and 23 of
23 of its own tasks with a hosted model, in stand-in apps.[^opensky]

Freefall's fixed grammar can't press a control by its name; that needs
its model. Opensky's can, and so can an Otto line.

# The prompt and the setup

- **Opensky**: one floating bar, 240 by 42, opened by a shortcut. It
  shows what was heard, what is being done and a stop button that never
  moves, and grows into a card when it asks. The settings are in the
  same bar. The setup is a window of steps that can each be skipped: try
  the voice by saying "scroll down", choose the AI (one suggested choice
  large, three small), give access, choose the shortcut, practise three
  requests. Its design is written down as rules, flows, a picture of
  every screen and a prototype.[^opensky]
- **Freefall**: an ask field in the menu bar popover with the running
  task's steps under it, a cursor of its own that flies to where it
  acts, and a pill that counts down before a confirmed action. The setup
  is a window of steps: the model and its key, what is sent and to whom,
  permissions, voice, a practice dry run.[^freefall]

What Otto takes from this is in [Otto for people](/plan/otto-for-people.md).

[^freefall]: Freefall's source at commit b7b32ae
[^opensky]: Opensky's source at commit 7df710b
[^video]: The explainer
