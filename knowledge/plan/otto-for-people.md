---
type: Decision
title: "Otto for people: the decisions"
description: "What the owner decided on 26 December 2026: Otto also serves a person directly, by voice or typing, with a model loop of its own powered by whatever the user picks (their coding agent, an API key, a local model, or nothing), all of it optional beside what Otto does today, in a real app window; which ideas of Freefall and Opensky are taken and which are not, and the order of the work."
tags: [decisions, voice, talk, model-loop, app, policy, privacy, x11, windows]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T21:30:00Z }
sources:
  - id: owner
    resource: "The owner's decisions, 26 December 2026"
    title: The owner's decisions, 26 December 2026
    author: human:parsa.nasirimehr
  - id: canvas
    resource: a private design canvas, December 2026
    title: "Otto for people: app window, setup and talk bar (design canvas, private)"
    author: claude-code/claude-fable-5-2
---

# In one paragraph

Until 3.0 Otto was tooling for coding agents and nothing else. It now
also serves the person at the computer: they hold a key and say, or
type, what they want. A request Otto knows runs at once with no model;
anything else goes to a model loop inside Otto, powered by what the user
picked. None of it is on until the user sets it up, and what Otto does
today is unchanged for those who don't. Nothing here is built yet.

# Decided

Each of these is the owner's.[^owner]

## Who Otto serves

- **Otto also works for a person directly**, with fast loops between
  the user and the machine, and not only for AI agents. The reason: a
  tool that can already see and operate every app should be useful to
  its owner without an agent in between.
- **Out of the box Otto keeps exactly the functionality it has now.**
  The new parts are offered in the app, and declining them loses
  nothing.

## The model loop

- **Otto gets a model loop of its own.** This replaces the decision of
  [Otto live](/design/live.md) that Otto is tooling and never calls a
  model.
- **The user chooses what powers it**: their coding agent (so someone
  with a plan needs no API billing), a model through an API with their
  own key, a model on their own computer or server, or nothing, in
  which case only the requests Otto knows run.

- **The coding agent is the user's own program**, which Otto starts as the
  user would. That is how Claude Code is used.

- **What a person asks for is done in front of them**, unless they say “in
  the background”; then it stays behind where it can, and comes forward for
  what has no other way, since finishing the request matters more.

- **An app is found by its closest match, and when several match the bar asks
  which one**, itself and not through the model.

- **Otto acts while the user speaks**, as the only way it works. Every part goes
  the same way, to Otto first and otherwise to the model, which is told all
  that was said and done and works out changes of mind itself.
- **Only the user's rules hold a step back**, and never that it was said
  early.

## The app

- **Otto gets a real app window**, beyond the menu bar item, with the
  setup of the new parts in it. The screens drawn for it are accepted
  as the direction: the window's home, a setup that starts by trying the
  voice, the choice of what does the thinking, a small floating bar for
  talking, and a page of options.[^canvas]

## Taken from Freefall and Opensky

The comparison is in [voice agents compared](/research/voice-agents-compared.md).

- **Password fields and password managers are hidden in pictures.**
- **A dry run**: each line says what it would do and where, and nothing
  is touched.
- **A line that points**: it shows the user where something is, with a
  label, and presses nothing.
- **The app says when an update is ready.**
- **Rules by kind of action are an option, never a default.** Someone
  who wants Otto to ask before it sends, deletes or pays can turn that
  on; with nothing turned on Otto asks nothing, as now.

## Not taken

- **Otto doesn't refuse to answer permission prompts or to lock, log
  out or restart.** It is the user's computer, and Otto shouldn't block
  people or be in their way.
- **No Windows.** There is no machine to test it on.

# Order of the work

1. Measure the loop before building it: one request on the fixture
   through a line Otto knows, through a model by API and through a coding
   agent that is kept running, timed to the first action and to the end.
   Done for the line and the coding agent: [the loop, timed](/research/talk-loop-timings.md).
   A kept agent does a simple request in under 2 s, and so does a local
   model behind an API; a hosted model is still to be measured.
2. The part with no model: the talk key, speech to text on the Mac, the
   matcher from spoken phrases to lines, and the bar. In three pieces: the
   matcher as a command, `otto ask`, which needs no microphone (done); the
   bar and its shortcut, for typing (done); the speech (done, on macOS 26
   and later).
3. The model loop and its kinds of thinking (done for Claude Code and for
   a model at an address).
4. The app window and the setup (done on the Mac).
5. The options: hidden passwords in pictures, dry run, the pointing
   line, the update notice, rules by kind of action (done on the Mac).
6. An alpha of 3.1, as a pre-release, with all of the above on the Mac.
7. Linux, straight after: the bar, speaking, the thinking, the rules and the
   window. X11 comes after: it is one more backend of about a thousand
   lines beside 14,000 shared ones, and a virtual X screen makes it easy
   to test, but GNOME and KDE have left it.

The design as it stands is in [talking to Otto](/design/talk.md).

# Open

- What goes into 3.1 after its alpha.

[^owner]: The owner's decisions, 26 December 2026
[^canvas]: The design canvas
