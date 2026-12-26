---
type: Decision
title: "Otto 3.0: the decisions"
description: "What the owner decided for 3.0 on 25 and 26 December 2026: the three-tool line API replaces the 24-tool MCP API and otto live with nothing from 2.x carried along, the old name goes, an action answers as soon as its own result is known, the live approval goes, the agents' feedback is taken in scope, a browser's tabs can be sent to an address and opened at one, and it ships as one major release; with the reasons."
tags: [3.0, decisions, api, mcp, slim, replies, browsers, feedback, release]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T01:00:00Z }
sources:
  - id: owner
    resource: "The owner's decisions, 25 and 26 December 2026"
    title: The owner's decisions, 25 and 26 December 2026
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
opened and sent to an address.

# Decided

Each of these is the owner's.[^owner]

## The shape of the API

- **3.0's MCP API is the slim shape**: `look`, `do`, `see`, with its
  three tools marked always loaded. **The old 24-tool API and `otto
  live` are removed.**
- The rule for choosing, set before the comparison was run: the better
  API is the one that's kept. An experiment isn't kept beside it, and
  the old API doesn't stay the default for being the old one.
- The API stays small: few commands, and none with surprising side
  effects.

## A clean break

- **Nothing from 2.x is carried along.** No aliases for old commands,
  tools, options or flow keys, and no layer that turns the old forms
  into the new ones: a major version is where breaking changes belong.
- **The command line has the same three verbs**, `otto look`, `otto
  do` and `otto see`, and a command such as `press` is a line given to
  `do`. What stays beside them are the commands that set Otto up or
  control it and operate no app. Flows take lines as their steps.
- **The old name goes**, and with it everything [2.0 kept
  working](/plan/otto.md): the `macos-harness` and `macos-harness-dev`
  command links, the `MACOS_HARNESS_*` variables, the old MCP server name,
  the moving of files from the old folders, the old skill name, the old
  names of the Linux units and extension, and the old cask's path to the
  new one.
- **The Mac app's bundle ID stays** `io.github.therogue76.macos-harness`,
  so nobody grants Accessibility and Screen Recording again or pairs
  their agents again. Only answering to the old name goes, so nothing
  else that carries it is renamed either: the Swift targets, the test
  app's bundle ID and the names of the test areas stay as they are.

## Replies

- **An action answers as soon as its own result is known. Anything
  that reads, a look or a picture, waits for the window to settle.
  There are no modes and no flags**; a line stays for a caller that
  wants to wait on purpose.
- This is the reply for every caller, by default.
- A value that was set is read back before the reply says so, in this
  early reply as well.
- Changes that land after a reply are given with the next reply over
  MCP. On the command line, where each command is its own process, they
  are dropped.

## The live approval

- **The approval card and the live badge go**, since that timing
  becomes how Otto works for everyone. Pairing, the policy file, Stop,
  window claims, turns with the real mouse and keyboard, the pause on
  the user's own input and the journal stay as they are.

## The release

- **One 3.0, with no 2.5 in between**: a major version is right for a
  breaking change.
- **It is released as soon as the work is done and merged**, with no
  further sign-off.
- **No 2.4.1.** The faults the head-to-head found in 2.4.0 are fixed
  in 3.0 and not released earlier, since Otto has few users yet.

## The agents' feedback

Three agent sessions sent feedback after working with 2.3.0 and 2.4.0;
it came to 24 points. In scope:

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

## Browser tabs

- **Going to an address and opening a tab at one are taken**, for
  Chrome-family browsers and Safari, both in this release.
- **They go through the address bar, in the background, and not through
  Apple Events.** Apple Events were taken first, since there seemed to be
  no other way; then the address bar turned out to load what is set in it
  from the background. It needs no entitlement and no permission prompt
  for each browser, the browser stays behind the user's app, and it works
  in a Chromium browser without a scripting definition.
- **Otto doesn't send Apple Events**, and its helper keeps having no
  entitlement.

## Launch

- Plain `otto launch` on a running app that has no window opens one.

## Who does what

- An Opus agent writes the code on the development Mac; a second
  session there tests and merges, without asking once the Mac's checks,
  the iOS flows included, and CI are green.
- **The steps are a stack of pull requests, each on top of the one
  before, and the whole stack merges in one go** when every layer is
  ready, so CI isn't spent on a rebase after every merge. Each layer is
  still checked on the Mac as it is built.
- The Linux session is told when a change affects it and checks it
  there, and writes the Linux helper's half of a change on the same
  pull request. It is left alone otherwise.
- Safari may be used freely for tests. Chrome stays a throwaway profile
  addressed by pid.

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
- [Apple Events](/research/apple-events.md) and
  [address bars in the background](/research/address-bars-in-the-background.md):
  both ways of sending a tab to an address were built and measured. Each
  loaded every page. By Apple Event Chrome comes to the front for 9 ms each
  time and takes a key typed just then; through the address bar it never
  came forward, no key was lost, and it is about twice as fast.
- The same head-to-head found that ending every acting reply with a
  listing gains nothing for a model that asks for the look itself and
  makes replies a third to a half longer, so the look stays something
  the caller asks for, in the same call.

# Still open

Nothing, as of 26 December 2026.

The design that follows from these decisions, with the lines, what
each old tool becomes and the order of the work, is in
[the 3.0 API](/design/api-3.md).

[^owner]: The owner's decisions, 25 and 26 December 2026
