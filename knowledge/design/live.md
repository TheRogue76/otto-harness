---
type: Design
title: "Otto live: one line per command, replies before the window settles"
description: A second, leaner way for a model to drive Otto beside the MCP tools and the CLI, where a host keeps one connection open, writes one short command per line and gets a one-line reply at once and later changes as they land; the owner's decisions, the measurements behind it, the eight build steps, and how step 1 (the reply before the wait ends) works.
tags: [design, live, protocol, settle, performance, local-models, experimental]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-22T18:30:00Z }
sources:
  - id: interview
    resource: "The owner's decisions in an interview with his Mac session on 22 December 2026, sent on by that session; he started step 1 from the Linux session the same day"
    title: The owner's decisions on otto live
    author: human:parsa.nasirimehr (relayed by claude-code, the owner's Mac session)
  - id: mac-runs
    resource: "The owner's Mac session on a MacBook Pro (M3 Pro), macOS 27.2, Otto 2.3.0 at 42f14c6, Qwen4-35B-A3B through oMLX, 22 December 2026: the five-action fixture task through `otto mcp` and through one-line commands, and Calculator, TextEdit and a Finder rename three times each in both"
    title: Model runs on the Mac
    author: claude-code (the owner's Mac session)
  - id: pc-runs
    resource: "The same fixture task on the owner's PC (Ryzen 7 9800X3D, RTX 5080, Ubuntu 26.04), Otto 2.3.0's debug build in a headless Sway desktop, Qwen4-35B-A3B served by basalt 0.7.3, 22 December 2026, once per mode"
    title: Model runs on the PC
    author: claude-code/claude-fable-5-2
  - id: step1-linux
    resource: "`live/reply-early` on the PC, 22 December 2026, the debug build in a headless Sway desktop: each action 7 times by default and with `quick` through `otto mcp`, and with `--live --json` through the CLI's own clock; a throwaway GTK 4 app whose buttons change one label at once and another after 0 to 300 ms, pressed 20 times at 0, 50 and 100 ms and 4 times at every delay, by default and with `--live`"
    title: Step 1 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step1-mac
    resource: "`live/reply-early` at 37744cf and then a7a844d on the owner's MacBook Pro (M3 Pro, macOS 27.2), 22 December 2026, the dev helper built from each, on the charger: each action 7 times by default and with `quick` through `otto mcp` and with `--live --json`, at a7a844d taken in turn on apps launched with `-NSAppSleepDisabled YES`; a native app and a Chrome page that change one thing at once and another after a delay, 3 to 10 presses per delay; a pop-up menu closed with Escape 6 times; a window that closes; a button that only changes colour; two requests on one connection through a small socket client (37744cf only); the change lists of ten fixture actions against the released 2.3.0; the fixture, app, Mac, Catalyst and iOS flows on both commits"
    title: Step 1 measured on the Mac
    author: claude-code (the owner's Mac session)
---

# What it is

Otto live is a second way for a model to drive Otto, beside today's MCP
tools and CLI. Otto stays tooling and never calls a model. A host (a
small loop around any model) keeps one connection open, writes one short
command per line, and Otto answers in one line, then sends later changes
as they happen. It is for models that are fast and near, where Otto's
own waits and the size of its tool definitions are most of each step.

# Why

One task on the fixture app (press Increment twice, set a field, press
tab, turn a switch on, report two values), every run correct:

| Where | How the model spoke | Whole task | Model per step | Otto's share |
|---|---|---:|---:|---:|
| Mac, oMLX[^mac-runs] | MCP tool calls | 21.9 s | 1.2 to 3.0 s | about 20% |
| Mac, oMLX[^mac-runs] | one line per command | 6.3 to 6.5 s | 0.3 to 0.8 s | 36 to 39% |
| PC, basalt[^pc-runs] | MCP tool calls | 4.8 s | 0.2 to 0.9 s | 44% |
| PC, basalt[^pc-runs] | one line per command | 2.9 s | 0.06 to 0.25 s | 73% |
| PC, basalt[^pc-runs] | one line, `quick` | 2.5 s | 0.04 to 0.14 s | 71% |

- MCP's transport is not the cost: a call takes 18 ms on the Mac and 2
  to 13 ms on the PC. Its cost is tokens: about 10,400 for the 24 tool
  definitions (17 to 47 s for the Mac's model to read cold, 0.9 s on the
  PC) and about 55 written per call, against 3 or 4 for a line.[^mac-runs][^pc-runs]
- With lines, Otto's wait after each action is what's left. On the PC a
  press took 322 ms and `key tab` 830 ms while the model took 60 to
  250 ms.[^pc-runs]
- Real apps on the Mac: Calculator and TextEdit passed 3 of 3 both ways,
  two to six times faster with lines. A Finder rename failed 9 of 9 both
  ways, because Otto's replies misled the model: `set-value` on the name
  field reported the new name though the file wasn't renamed, and after
  `key return` nothing said focus had moved into the rename editor,
  which sits outside the window's tree.[^mac-runs] Step 3 is about that.

# Decisions

The owner's, from 22 December 2026:[^interview]

- The name is otto live.
- Guard rails are today's and no more: pairing, the policy file, stop,
  claims, turns, the pause on user input and the journal apply as to any
  agent. Nothing new is refused: no session scope, no blocked commands.
- A notice once per host: the first live session from a host shows a
  prompt that explains live mode and waits for approval, as pairing
  does; later sessions show a live badge in the menu bar panel (a
  desktop notification on Linux).
- In live mode the reply comes before the app settles; a host that wants
  quiet sends a wait command.
- Each step lands on the Mac and on Linux before the next begins. The
  Linux session writes the code; the Mac session builds, tests and times
  it.
- One release with everything, marked experimental. The grammar joins
  the [interface contract](/design/interface-contract.md) later.
- The first version covers elements, keys, menus, pointer actions and
  pictures.
- A slim MCP profile is opt-in: `otto mcp --slim`.
- The example host loop lives in `docs/`.
- Notes for particular apps: clearer replies first; decide after the
  Finder rename is run again.
- The journal records each live command's start to the millisecond and
  its duration; today's entries carry a start to the second, too coarse
  to read the model's time from.

# The lines, as a draft

Host to Otto, one per line: `look`, `press <ref>`, `select <ref>`,
`set <ref> <text>`, `type <text>`, `key <combo>`, `menu <A > B>`,
`drag <ref> to <ref>`, `scroll <ref> <direction>`, `wait <text>`,
`read <ref>`, `see <ref>`.

Otto to host, one per line: `= …` the reply (what changed so far, or the
listing), `~ …` a change that landed after the reply, `> …` where
keyboard focus is now when it moved, `! …` a refusal or error with its
reason.

- `look` prints one element per line (ref, role, label, state) and
  leaves out containers with no label.
- A host may pass on each line as its model finishes it. When one fails,
  the lines queued behind it are dropped and Otto says so.
- `otto live --describe` prints the command list for the host's prompt;
  the test's whole first prompt was 162 tokens.[^mac-runs]
- Replies say what happened: the focus line, an "unconfirmed" mark when
  a value was set but the app may not have kept it, and a note when the
  same command failed three times running. These inform; they don't
  refuse.

The wording is Otto's own and stays so.

# Build plan

Eight steps, one release, one branch and PR per step:

1. **Reply before the wait ends.** The helper answers when the action is
   sent and the first changes show, then sends the rest. Below.
2. **`otto live`.** A CLI subcommand that keeps one connection to the
   helper and speaks the lines for elements, keys and menus, with the
   journal timing.
3. **Focus and honest results in replies.** Run the Finder rename nine
   times again (0 of 9 today).
4. **The live notice**, once per host, and the live badge.
5. **Pointer actions**: click at a point, scroll, drags with waypoints
   that Otto fills in.
6. **Pictures**: `see` returns a small picture of a window or element.
   On the Mac's model a 440×648 picture cost 1.1 s and 1440×900 3.8 s,
   so small by default.[^mac-runs]
7. **The slim MCP profile**: three tools (look, do, see), where do takes
   command lines.
8. **The example loop** in `docs/`, for an OpenAI-style endpoint.

# Step 1: the reply before the wait ends

An action today answers once, after the window has settled: the wait in
[actions](/design/actions.md). `quick` shortens that wait and gives up
the changes that land late. Live mode gives up nothing: it answers early
with what shows so far and sends the rest when it lands, so the reply
and what follows it add up to what the usual wait reports.

## On the wire

- `act` takes `live: true`. Without it nothing changes.
- The response is the usual action result, read early, with
  `following: true` when more may come. `changes` holds what the first
  read after the action showed; `effect` isn't judged yet.
- What comes later arrives on the same connection as JSON-RPC
  notifications, lines with a `method` and no `id`. The method is
  `changes` and its params name the request they belong to (`request`,
  its id), the changes since the last line sent (`changes`,
  `moreChanges`), notices that are new, the milliseconds since the
  helper took the request, and on the last one `done: true` with `effect` and
  `suggestion`, and `cut: true` when the next request ended the wait
  before the window settled.
- Every request on a connection ends the wait still running for the
  request before it: the helper reads the window once more, sends what
  that shows with `done` and `cut`, and only then handles the new
  request. So lines never interleave: everything about request N
  arrives before the reply to request N+1, and a change is reported
  once, by whichever of them saw it.
- A client that doesn't ask for `live` never gets a notification. One
  that asks must read them; `HarnessConnection` queues those that
  arrive while it waits for a response.

## In the helper

- The early read comes 50 ms after the app's change events pause (the
  watch `quick` uses). With no event at all, or with no watch (an app
  that can't be listened to), it comes after 50 ms on Linux and after
  120 ms on the Mac, which is when the Mac's usual wait reads first
  anyway.
- After the reply the action carries on as it always did: on Linux one
  more read 300 ms after the action (and 10 ms, so it never sees less
  than the usual wait), on the Mac the loop that reads until two reads
  match, then the pixel watch. Each read that differs from what was
  last sent goes out as a `changes` line. A cut ends the Linux wait, the
  Mac's loop and its pixel watch at once, with one more read.
- On the Mac the early read is an extra one when it comes before the
  usual wait's first read, 120 ms after the action: the loop then reads
  at the usual times, as if the early read hadn't happened. Counted as
  the loop's first read it would end the loop sooner than the usual
  wait and lose what lands in between; the
  [quirks](/research/implementation-notes.md) have the arithmetic.
- The rest of the action (the typed-text checks, the effect) runs when
  the wait ends, and its new notices and verdict ride on the `done`
  line.
- Actions that don't reach that wait (`--no-diff`, simulators, Android)
  answer once, as always, with no `following`.
- Step 1 covers `act`: element actions, keys, typing and pasting.
  `menu_select` and `pointer` follow in steps 2 and 5.

## What it's checked against

- The fixture flows by default: unchanged, to the change.
- The late-change checks from the [quick work](/research/skyfall-comparison.md):
  a second label that changes 0 to 300 ms after the first must be
  reported, in the reply or after it, every time the usual wait reports
  it.
- Time to the reply and to `done` per action, on the fixture and a
  calculator, on both platforms, against the usual wait and `quick`.

## Measured on Linux

In a headless Sway desktop on the PC, GTK 4 apps, request to response on
an open connection, medians of 7 in milliseconds:[^step1-linux]

| App | Action | Usual wait | `quick` | Live: reply | Live: done |
|---|---|---:|---:|---:|---:|
| Fixture | press a button | 321 | 321 | 69 | 328 |
| Fixture | set a field's value | 321 | 71 | 69 | 329 |
| Fixture | press a switch | 320 | 180 | 68 | 328 |
| Fixture | `key tab` | 677 | 677 | 425 | 685 |
| GNOME Calculator | press a digit | 322 | 323 | 69 | 330 |
| GNOME Calculator | press + | 322 | 323 | 70 | 329 |
| GNOME Calculator | `key 5` | 679 | 430 | 429 | 686 |

- The reply comes after about 69 ms where the usual wait takes 321, and
  `done` about 8 ms after the usual wait would have answered: the margin
  on the last read, in the [quirks](/research/implementation-notes.md).
- GTK presses a button 250 ms after it's asked to through accessibility,
  so a press's reply says no change yet and its change follows at the
  last read. A value set through accessibility is in the reply.
- A real key spends about 350 ms before the wait begins (its turn with
  the keyboard, bringing the window forward, opening the input session),
  which live doesn't touch; that is the next thing to look at for keys.
- The late-change app from the quick work (one label changes at once,
  another 0 to 300 ms later), pressed through accessibility 20 times at
  each delay: with the late label landing with the first, the usual wait
  reported it 20 times and live 20; landing 50 ms later, right at the
  usual wait's limit, 14 and 20; from 100 ms, neither. Through the
  keyboard, 4 of 4 at every delay for both. Live reported the late label
  every time the usual wait did.
- Without `live`: the fixture flows pass as before and the usual wait's
  times are 2.3.0's.

## Measured on the Mac

On the owner's MacBook Pro at a7a844d, the three ways taken in turn on
an app launched with App Nap off (see the last point). Usual and `quick`
are whole `otto mcp` calls, live is `--live --json` on an open
connection, medians of 7 in milliseconds:[^step1-mac]

| App | Action | Usual wait | `quick` | Live: reply | Live: done |
|---|---|---:|---:|---:|---:|
| Fixture | press a button | 513 | 309 | 205 | 423 |
| Fixture | set a field's value | 518 | 311 | 212 | 421 |
| Fixture | press a switch | 513 | 313 | 204 | 426 |
| Fixture | `key tab` | 1144 | 1174 | 209 | 1091 |
| Calculator | press a digit | 495 | 302 | 200 | 416 |
| Calculator | press + | 499 | 305 | 195 | 416 |
| Calculator | `key 5` | 483 | 321 | 226 | 431 |

- The Mac half was written on Linux without a Mac to compile it, and
  built as written both times, with no errors or warnings.
- The changes were in the reply in all 21 fixture runs that have a
  change and in 18 of 21 in Calculator; the other three were one round
  in which Calculator changed nothing for the usual wait and `quick`
  either. `done` confirmed the effect.
- By the helper's own clock a usual press settled 401 to 408 ms after
  the action and a `quick` one after 205; live's early read ended after
  101 to 140 ms, the reply reached the client about 90 ms later (finding
  the element, the picture taken before the action, the socket), and
  `done` came 409 to 439 ms after the request. So `done` lands where the
  usual wait answers.
- Why 50 ms of quiet: at 37744cf the early read waited for 120 ms of
  quiet, as `quick` does. It ended 184 to 222 ms after the action and
  the reply came at 255 to 305 ms, only 10 to 90 ms ahead of `quick`.
  With 50 ms the reply is about 50 ms sooner (205 from 255) and the read
  about 75 ms sooner (112 from 189), no change moved out of the reply,
  and `done` is where it was (423 against 435).
- A native app whose second label changes 0 to 300 ms after the first,
  the usual wait and live taken in turn, 4 to 10 presses per delay: live
  reported the late label wherever the usual wait did, 36 of 36. At 0 ms
  it was in the reply; at 100 ms in a later line at 177 ms; at 150, 200
  and 250 ms in a later line at 325 to 333 ms. At 300 ms neither reports
  it, 0 of 6. The first label was in the reply 42 of 42, at 133 to
  140 ms, and `done` came 12 to 25 ms after the usual wait's own settle
  time at each delay: the loop's reads stayed where the usual wait's
  are.
- Chrome, a page whose text changes after a delay, 3 presses each: the
  reply came at 106 to 207 ms with the focus change or nothing, and the
  page's text in a later line at 318 to 362 ms for 100, 200 and 250 ms,
  9 of 9. At 400 ms neither reports it.
- A pop-up menu closed with Escape, the menu confirmed in the tree
  first, 6 of 6: an empty reply at 186 to 216 ms, the menu's removal in
  a later line at 407 to 443 ms, `done` at 592 to 631 ms.
- A window that closes on the action: `windowClosed` in the reply at
  162 ms, and `done` a millisecond later.
- The pixel watch: a Chrome button whose only effect is a colour change
  450 ms later gave an empty reply at 179 to 188 ms and `pixelsOnly` on
  the `done` line at 876 to 930 ms, 3 of 3; the usual wait says the same
  at about 920 ms.
- A cut, measured at 37744cf: a live press and at once a `windows`
  request on one connection gave the press's response at 278 to 293 ms,
  its `done` line with `cut` at 319 to 336 ms and then the `windows`
  response at 346 to 354 ms. With the second request a second later,
  `done` came without `cut`.
- Without `live`: ten fixture actions report what the released 2.3.0
  reports; a `quick` press reports the same and settles in 201 ms
  against 205; the delay app, the Chrome page and the pop-up menu
  matched 2.3.0 at 37744cf; the fixture, app, Mac, Catalyst and iOS
  flows pass on both commits.
- App Nap skews Mac timings. About 35 s after a native app is launched,
  macOS slows it while it sits covered in the background, and every
  action on it takes about half again as long, whichever way it is
  sent. A first table taken at 37744cf, one way after another, had the
  usual wait at 573 to 578 ms and `quick` at 346 to 362 on the fixture,
  probably napped, and a first run at a7a844d read as a regression for
  the same reason. The
  [quirks](/research/implementation-notes.md) have the numbers and how
  to time around it.

[^interview]: The owner's decisions on otto live
[^mac-runs]: Model runs on the Mac
[^pc-runs]: Model runs on the PC
[^step1-linux]: Step 1 measured on Linux
[^step1-mac]: Step 1 measured on the Mac
