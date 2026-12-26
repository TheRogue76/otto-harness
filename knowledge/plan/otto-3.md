---
type: Decision
title: "Otto 3.0: the decisions"
description: "What the owner decided for 3.0 on 25 and 26 December 2026: the three-tool line API replaces the 24-tool MCP API and otto live with nothing from 2.x carried along, the old name goes, an action answers as soon as its own result is known, the live approval goes, the agents' feedback is taken in scope, browser tabs get Apple Events, and it ships as one major release; with his words and the reasons."
tags: [3.0, decisions, api, mcp, slim, replies, apple-events, feedback, release]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T01:00:00Z }
sources:
  - id: interview
    resource: "The owner's answers to his Mac session's questions on 25 December 2026, given in the session's question dialog and in typed messages"
    title: The owner's answers, 25 December 2026
    author: human:parsa.nasirimehr
  - id: call
    resource: "The owner's messages passed on from a voice call with his Mac session on 25 and 26 December 2026, transcribed by speech recognition; each decision taken from them was read back to him and confirmed before it was written here"
    title: The owner on a voice call, 25 and 26 December 2026
    author: human:parsa.nasirimehr
---

# In one paragraph

Otto 3.0 has one small API. A model drives Otto through three tools,
`look`, `do` and `see`, where `do` takes text lines, one command a
line. That shape, the experimental slim profile of 2.4.0 extended to
cover everything, replaces the 24-tool MCP API and `otto live`. An
action answers as soon as its own result is known and anything that
reads waits for the window to settle, for every caller, so the modes
and the approval that came with live mode go. The agents' feedback of
December is fixed inside the same release, and a browser's tabs can be
opened and navigated through Apple Events.

# Decided

Each of these is the owner's.

## The shape of the API

- **3.0's MCP API is the slim shape**: `look`, `do`, `see`, with its
  three tools marked always loaded. **The old 24-tool API and `otto
  live` are removed.** "It does seem like Slim is the way to go. And we
  should get rid of the old API and [otto] live."[^call]
- His rule for choosing, before the test was run: "Whichever one is
  better is the one we should keep… We don't need to keep an experiment
  around for the rest of eternity, but we also don't need to have the
  old API be the default if the newer API is better."[^call]
- On what he doesn't want: "i don't want 10 mil commands and commands
  that have weird side effects, just genuine good APIs."[^interview]

## A clean break

- **Nothing from 2.x is carried along.** No aliases for old commands,
  tools, options or flow keys, and no layer that turns the old forms
  into the new ones. "We call it 3.0 for a reason. It's a breaking
  change. You don't carry dead stuff with you."[^call]
- **The command line has the same three verbs**, `otto look`, `otto
  do` and `otto see`, and a command such as `press` is a line given to
  `do`. Asked whether the command line and flows should take the new
  words with today's names kept as aliases: "Why would there be
  anything other than the three verbs that we have right now?"[^call]
  What stays beside them are the commands that set Otto up or control
  it and operate no app. Flows take lines as their steps.
- **The old name goes.** "Also get rid of the old macOS harness name.
  If it still exists, I know for 2.0 we did this thing where we kind of
  did an [interop] layer. I don't want any of that for 3."[^call] That
  is everything [2.0 kept working](/plan/otto.md): the `macos-harness`
  and `macos-harness-dev` command links, the `MACOS_HARNESS_*`
  variables, the old MCP server name, the moving of files from the old
  folders, the old skill name, the old names of the Linux units and
  extension, and the old cask's path to the new one.
- **The Mac app's bundle ID stays** `io.github.therogue76.macos-harness`,
  so nobody grants Accessibility and Screen Recording again or pairs
  their agents again: "No, keep it… the app bundle we don't need to
  change. It's just that existing clients, for some reason, we're still
  responding to macOS Harness. I kind of want to get rid of that.
  That's the only thing I want changed."[^call] So nothing else that
  carries the name is renamed either: the Swift targets, the test
  app's bundle ID and the names of the test areas stay as they are.

## Replies

- **An action answers as soon as its own result is known. Anything
  that reads, a look or a picture, waits for the window to settle.
  There are no modes and no flags**; a line stays for a caller that
  wants to wait on purpose.[^call]
- This is the reply for every caller, "everywhere by default".[^interview]
- A value that was set is read back before the reply says so, in this
  early reply as well.[^interview]
- Changes that land after a reply are given with the next reply over
  MCP. On the command line, where each command is its own process, they
  are dropped.[^interview]

## The live approval

- **The approval card and the live badge go**, since that timing
  becomes how Otto works for everyone.[^call] Pairing, the policy
  file, Stop, window claims, turns with the real mouse and keyboard,
  the pause on the user's own input and the journal stay as they are.

## The release

- **One 3.0, with no 2.5 in between.**[^call] "I don't fear a version
  bump if it is the right call."[^interview]
- **It is released as soon as the work is done**, with no further
  sign-off: "The release date is as soon as we're done… as soon as all
  of the work we're doing right now is done and merged, we can bump it
  to three. It doesn't need any sort of anything."[^call] On 25
  December he had left it for later.[^interview]
- **No 2.4.1.** The faults the head-to-head found in 2.4.0 are fixed
  in 3.0 and not released earlier: "So no 2.4.1. We're just gonna do
  three. Not that many users. It's fine. That's also why the 3.0 is
  not that big of an issue."[^call]

## The agents' feedback

Three agent sessions sent feedback after working with 2.3.0 and 2.4.0;
it came to 24 points. In scope, all of what his Mac session
recommended:[^interview]

- the seven places where Otto says something untrue (the "quit Chrome
  and relaunch" false alarm, `set-value` and `window activate`
  reporting success unchecked, a press on a stale ref, an address typed
  into a browser that never loads, and two that still need a repro);
- the four notices Otto could give and doesn't (a covered browser
  window whose page may be stale, a tab that changed under the caller,
  keys while the user works in another window of the same app, a set
  that would flatten a formatted editor);
- the eight completions of existing verbs (a picture at the end of a
  batch, closing a tab, `select` with the option to choose, one set of
  argument names, shorter output, `collect` saying which roles a list
  holds, `launch` with a file or address respecting window claims and
  not raising, `tabs` showing the window's browser profile);
- one new verb, **choosing a file in an open file dialog**;
- **going to an address in a tab, and opening one**, below.

Not taken: blurring numbers in screenshots (it protects nothing while
`read` returns the same number as text; if wanted it belongs in the
policy file), waiting until the user is idle, and opening a window in a
named browser profile.

## Browser tabs through Apple Events

- **Yes**, for going to an address and opening a tab at one, though
  Chrome brings itself to the front when it navigates: "isn't the
  alternative at the moment that we can't do this at all with existing
  stuff?"[^interview] They are verbs that take the front, and Otto
  gives it back.
- The system's permission prompt comes on first use, not at
  setup.[^interview]
- Chrome-family browsers and Safari, both in this release.[^interview]

## Launch

- Plain `otto launch` on a running app that has no window opens
  one.[^interview]

## Who does what

- An Opus agent writes the code on the owner's Mac; his Mac session
  tests and merges. A pull request that has passed the Mac's checks,
  the iOS flows included, and is green in CI merges without asking.
- The Linux session is told when a change affects it and checks it
  there, and writes the Linux helper's half of a change on the same
  pull request. It is left alone otherwise. It was given a heads-up on
  26 December and asked to start nothing.[^interview][^call]
- Safari on the owner's Mac may be used freely for testing: "i do not
  use it, so you can go ham".[^interview] Chrome stays a throwaway
  profile addressed by pid.

# Why

- [Three shapes of the API, head to head](/research/api-shapes-head-to-head.md):
  the old API, a 17-tool design and the three-tool design all pass the
  same tasks with Claude Sonnet and Haiku and none draws a malformed
  call; the three-tool one reads a fifth of the tokens the old one
  does, needs about a third fewer trips to the model as a real Claude
  Code session sees them, and is the only one small enough to keep
  always loaded.
- [A month of the journal](/research/real-sessions-in-the-journal.md):
  in real sessions the model's pauses are 85% of the time and Otto's
  own work 14%, so the trips to the model are what cost, and an
  earlier reply is worth about 3% for a remote model. It costs nothing
  to give, and matters for a fast local one.
- [Apple Events](/research/apple-events.md): what they add for a
  browser's tabs, what the entitlement and the consent take, and why
  they are not a faster path in general.
- The same head-to-head found that ending every acting reply with a
  listing gains nothing for a model that asks for the look itself and
  makes replies a third to a half longer, so the look stays something
  the caller asks for, in the same call.

# Still open

Nothing, as of 26 December 2026.

The design that follows from these decisions, with the lines, what
each old tool becomes and the order of the work, is in
[the 3.0 API](/design/api-3.md).

[^interview]: The owner's answers, 25 December 2026
[^call]: The owner on a voice call, 25 and 26 December 2026
