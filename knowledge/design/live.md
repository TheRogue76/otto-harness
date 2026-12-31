---
type: Design
title: "Otto live: one line per command, replies before the window settles"
description: "History: a second, leaner way for a model to drive Otto beside the MCP tools and the CLI, where a host keeps one connection open, writes one short command per line and gets a one-line reply at once and later changes as they land; the owner's decisions, the measurements behind it, the nine build steps, how steps 1 to 9 work (the early reply, the hidden `otto live` command and its lines, focus and honest results, the live notice, pointer actions, pictures, the slim MCP profile, the guide and example loop, App Nap off for launched apps), and what each measured."
tags: [design, live, protocol, settle, performance, local-models, experimental]
status: deprecated
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-22T18:30:00Z }
sources:
  - id: owner
    resource: "The owner's decisions, 22 December 2026"
    title: The owner's decisions on otto live
    author: human:parsa.nasirimehr
  - id: mac-runs
    resource: "The Mac session on the development Mac (M3 Pro), macOS 27.2, Otto 2.3.0 at 42f14c6, Qwen4-35B-A3B through oMLX, 22 December 2026: the five-action fixture task through `otto mcp` and through one-line commands, and Calculator, TextEdit and a Finder rename three times each in both"
    title: Model runs on the Mac
    author: claude-code (the Mac session)
  - id: pc-runs
    resource: "The same fixture task on a PC with a GPU (Ubuntu 26.04), Otto 2.3.0's debug build in a headless Sway desktop, Qwen4-35B-A3B from a local server, 22 December 2026, once per mode"
    title: Model runs on the PC
    author: claude-code/claude-fable-5-2
  - id: batch-runs
    resource: "The Mac session, 22 December 2026: the fixture task with Qwen4-35B-A3B through oMLX, thinking off, no stop sequence and up to 200 tokens a turn, App Nap off; 2 runs told to write one command a turn and 3 told it may write several, each line executed in order, stopping at the first error"
    title: Several commands in one turn, on the Mac
    author: claude-code (the Mac session)
  - id: step2-linux
    resource: "`live/command-lines` on the PC, 22 December 2026, the debug build in a headless Sway desktop on the GTK 4 fixture: scripted `otto live` sessions with each line's arrival timed, and the fixture task with Qwen4-35B-A3B through a local server (thinking off) driving `otto live` from a 140-line host whose prompt is `--describe` and one sentence on how to finish: 24 runs on the final build (8 with one command a turn, 8 with several sent one by one, 8 with several sent at once), after 52 runs on earlier wordings and on a press that replied before GTK clicked"
    title: Step 2 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step2-mac
    resource: "`live/command-lines` at 9d145e7 and then 934e2c2 on the development Mac (M3 Pro, macOS 27.2), 22 December 2026, the dev helper built from each, apps launched with App Nap off: scripted `otto live` sessions on the fixture with each line timed; the change lists of ten fixture actions and a menu choice against the released 2.3.0; the journal's times; the fixture, app, Mac, Catalyst and iOS flows; Qwen4-35B-A3B through oMLX (thinking off) driving `otto live` from a 110-line host with `--describe` as its prompt, on the fixture, Calculator and TextEdit, 3 runs each with one command a turn and with several; a Finder rename by hand in a test folder"
    title: Step 2 measured on the Mac
    author: claude-code (the Mac session)
  - id: finder-facts
    resource: "The Mac session on main at 6d46ad7, 23 December 2026 (macOS 27.2): a Finder window in list view, then icon view, on a test folder of three files it made and removed, read with `otto-dev`'s commands and the helper's `axtree` and `axattrs` spikes, with a row selected, the rename editor open, and after a rename"
    title: How Finder's list, selection and rename editor look to accessibility
    author: claude-code (the Mac session)
  - id: step3-linux
    resource: "`live/honest-replies` on the PC, 23 December 2026, the debug build in a headless Sway desktop on the GTK 4 fixture (and the sheet under KWin): scripted `otto live` sessions, and the fixture task 18 times with Qwen4-35B-A3B through a local server driving `otto live`"
    title: Step 3 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step3-mac
    resource: "`live/honest-replies` at 851b492, b35bdd9 and then 49e2a0f on the development Mac (M3 Pro, macOS 27.2), 23 December 2026, the dev helper built from each: the build and unit tests; ten fixture change lists against 2.3.0; `set-value` on the fixture's field, TextEdit's font-size combo box and fields on a web page in Chrome; Finder by hand in a test folder through `otto live` with and without `-w`, in list and icon view; the Finder rename 9 times and the fixture, Calculator and TextEdit tasks 3 times each with Qwen4-35B-A3B through oMLX driving `otto live`, one command a turn; the fixture, app, Mac, Catalyst and iOS flows"
    title: Step 3 measured on the Mac
    author: claude-code (the Mac session)
  - id: step4-mac
    resource: "`live/notice` at 9c70e20, 67daccd and then 40f456c on the development Mac (M3 Pro, macOS 27.2), 23 December 2026, the dev helper built from it: the build and unit tests; the panel captured with the helper's own `spike screen` at 2x, in light and dark, for `pairing-demo`, `live-demo` and `session-demo live`, with widths measured on the pictures; ten fixture change lists against 2.3.0; the fixture, app, Mac, Catalyst and iOS flows"
    title: Step 4 seen on the Mac
    author: claude-code (the Mac session)
  - id: pointer-use
    resource: "The Mac session, 23 December 2026: the pointer requests in the released helper's journal over about a hundred agent sessions, 27 November to 23 December 2026"
    title: What agents used the pointer for on the Mac
    author: claude-code (the Mac session)
  - id: step5-linux
    resource: "`live/pointer` on the PC, 23 December 2026, the debug build in a headless Sway desktop on the GTK 4 fixture: scripted `otto live` sessions with the pointer lines, each line timed; a click timed by default, with `quick` and with `--live`; the fixture task 12 times with Qwen4-35B-A3B through a local server driving `otto live` with the longer `--describe`"
    title: Step 5 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step5-mac
    resource: "`live/pointer` at c066fb6, 6b140b2, 6422ccf and then 594b13a on the development Mac (M3 Pro, macOS 27.2), 23 December 2026, the dev helper built from it, apps launched with App Nap off: the build and unit tests; pointer actions without `live` against 2.3.0; each pointer action 3 to 7 times by default and with `quick` through `otto mcp` and with `--live --json`, taken in turn; the lines by hand through `otto live` on the fixture; four `click real` lines in one live session with Chrome in front and the front app sampled every 20 ms, at three paces; the fixture, app, Mac, Catalyst and iOS flows with no model in memory"
    title: Step 5 measured on the Mac
    author: claude-code (the Mac session)
  - id: step9-mac-views
    resource: "The Mac session, 23 December 2026, before step 9's code: about 120 Mac apps sorted by what their main executable loads (`otool -L`); a reading of AppControl.launch, AppBuilder and SimulatorScreens for where apps are started; the Catalyst fixture started by hand with `-NSAppSleepDisabled YES`; `open -g -a TextEdit` on a TextEdit with no window"
    title: Where apps are started on the Mac and which take the argument
    author: claude-code (the Mac session)
  - id: step9-mac
    resource: "`live/app-nap` at 64cf61e, 68ae0c5 and then 22fc9bb on the development Mac, on mains, 23 December 2026: the dev helper built from each; the unit tests and the fixture, app, Mac, Catalyst and iOS flows; launches of Calculator, the fixtures, TextEdit, a throwaway Chrome and made-up bundles with the arguments read off each process with `ps -o args=`; `build --run` of the Mac and Catalyst fixtures; three apps left behind another window for 85 s with a usual and a live press every 4 s, with and without the argument, two runs each in turn; four test apps of the session's own for the net (one that exits on any argument, one that dies 0.3 s into every start, a launcher and the app it starts); the slim profile's `launch` on TextEdit with and without a window, hidden apps and menu bar apps"
    title: Step 9 measured on the Mac
    author: claude-code (the Mac session)
  - id: step9-mac-rule
    resource: "The Mac session, 23 December 2026, on battery and before building f545f18: the rule of `NapArgument` written out as a script and run over the same apps, each beside `otool -L` of its main executable"
    title: The App Nap rule against a sample of Mac apps
    author: claude-code (the Mac session)
  - id: step7-mac
    resource: "`live/slim-mcp` at aa79b62 and then fc97a9e on the development Mac, 23 December 2026: the dev helper built from it; the slim profile driven by hand through an MCP client on the fixture, Calculator and TextEdit; the fixture task three times each through `otto-dev mcp`, `otto-dev mcp --slim` and `otto-dev live` with Qwen 4 through oMLX, thinking off; the three picture tasks through `--slim`, three runs each"
    title: Step 7 measured on the Mac
    author: claude-code (the Mac session)
  - id: step7-linux
    resource: "`live/slim-mcp` on the PC, 23 December 2026, the debug build in a headless Sway desktop on the GTK 4 fixture: the fixture task three times through `otto mcp` and three through `otto mcp --slim` with Qwen4-35B-A3B through a local server, thinking off, the tools given to the model as an OpenAI-style tools list; and a scripted client calling the three tools"
    title: Step 7 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step6-linux
    resource: "`live/pictures` on the PC, 23 December 2026, the debug build in a headless Sway desktop on the GTK 4 fixture: a scripted `otto live` session taking pictures of the window and of the canvas and clicking points worked out from the canvas's known place; three runs of a task that needs a picture with Qwen4-35B-A3B through a local server, the pictures attached by the host as data URLs"
    title: Step 6 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step6-mac-sketch
    resource: "The Mac session on 594b13a, 23 December 2026, before step 6's code: pictures of a window taken through the socket at set times after one live press and compared with one taken 3 s later, on a web page that repaints late, the fixture's switch, a button and a sheet; a click at a point read off a picture of a Chrome window larger than 768 points; pictures of single elements cut by the window's edge, in a sheet, out of view and in a large window"
    title: What a picture shows and when, measured on the Mac
    author: claude-code (the Mac session)
  - id: step6-mac
    resource: "`live/pictures` at ddf52e8, ccbb40c and then a12736f on the development Mac, 23 December 2026: the dev helper built from each; scripted `otto-dev live` sessions clicking points named in pictures of the fixture and of a canvas on a web page in a throwaway Chrome that reports where each click landed; pictures of single elements through `screenshot --element`; a press and a `see` written together on the fixture and on a page that repaints 450 ms late; a test simulator and a test Android emulator; Qwen 4 through oMLX on three tasks, three runs each, its host attaching each picture to the next turn"
    title: Step 6 measured on the Mac
    author: claude-code (the Mac session)
  - id: step1-linux
    resource: "`live/reply-early` on the PC, 22 December 2026, the debug build in a headless Sway desktop: each action 7 times by default and with `quick` through `otto mcp`, and with `--live --json` through the CLI's own clock; a throwaway GTK 4 app whose buttons change one label at once and another after 0 to 300 ms, pressed 20 times at 0, 50 and 100 ms and 4 times at every delay, by default and with `--live`"
    title: Step 1 measured on Linux
    author: claude-code/claude-fable-5-2
  - id: step1-mac
    resource: "`live/reply-early` at 37744cf and then a7a844d on the development Mac (M3 Pro, macOS 27.2), 22 December 2026, the dev helper built from each, on the charger: each action 7 times by default and with `quick` through `otto mcp` and with `--live --json`, at a7a844d taken in turn on apps launched with `-NSAppSleepDisabled YES`; a native app and a Chrome page that change one thing at once and another after a delay, 3 to 10 presses per delay; a pop-up menu closed with Escape 6 times; a window that closes; a button that only changes colour; two requests on one connection through a small socket client (37744cf only); the change lists of ten fixture actions against the released 2.3.0; the fixture, app, Mac, Catalyst and iOS flows on both commits"
    title: Step 1 measured on the Mac
    author: claude-code (the Mac session)
---

> `otto live` and the slim MCP profile were removed in step 3 of 3.0:
> [three tools](/design/three-tools.md) are the MCP server now, and run the
> lines this note began. Since step 4 its timing is the only one, for every
> caller, and the approval, the badge and the options `live` and `quick` are
> gone. This note is the history of how that came about, with the
> measurements. What holds now is in: [when an action
> answers](/design/actions.md) (steps 1 and 5 here, reads and actions, the
> front with the real mouse), [the lines](/design/lines.md) (steps 2, 3, 5
> and 6), [three tools](/design/three-tools.md) (step 7), and step 9 below
> for App Nap, which is unchanged.

# What it is

Otto live is a second way for a model to drive Otto, beside today's MCP
tools and CLI. Otto stays tooling and never calls a model (a decision
replaced on 26 December 2026: see [Otto for people](/plan/otto-for-people.md)). A host (a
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
| PC, local server[^pc-runs] | MCP tool calls | 4.8 s | 0.2 to 0.9 s | 44% |
| PC, local server[^pc-runs] | one line per command | 2.9 s | 0.06 to 0.25 s | 73% |
| PC, local server[^pc-runs] | one line, `quick` | 2.5 s | 0.04 to 0.14 s | 71% |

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

The owner's, from 22 December 2026:[^owner]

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
- Otto turns App Nap off for the apps it launches, in this release,
  because of what App Nap was measured to cost (step 1, below). It is
  step 9.

# The lines, as a draft

What step 2 builds of this, and where it settled differently, is under
[step 2](#step-2-otto-live) below.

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
9. **App Nap off for the apps Otto launches**, on the Mac: `launch`,
   `build --run`, a flow's launch steps and Catalyst apps start native
   apps so that macOS doesn't slow them while they sit covered.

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
- On Linux a press through accessibility, and a menu choice, wait for
  the app's first change event for as long as the usual wait would
  before that early read, as `quick` does. GTK clicks a button 250 ms
  after it's asked to, so a press's reply at 70 ms was always empty and
  its change turned up in the next action's reply, as if that action
  had made it. Step 2's model runs showed what that costs (below). A
  GTK press now replies at about 320 ms with its change; an app that
  acts at once still replies at once.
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
  last read. A value set through accessibility is in the reply. This
  was changed in step 2: a press's reply now waits for its change, at
  about 320 ms, so the two press rows above no longer hold.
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

On the development Mac at a7a844d, the three ways taken in turn on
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

# Step 2: `otto live`

What follows is the 13 lines this step and the next ones built. The
lines added since, the other ways to name an element and today's
`--describe` are in [the lines cover what the tools
do](/design/lines.md).

A hidden subcommand, `otto live -a <app> [-w <window>]`, that keeps one
connection to the helper, reads commands from its input one per line
and writes its replies one per line, each flushed as it's written. It
stays hidden until the release, so nothing half-built shows in `--help`
or the generated reference. `otto live --describe` prints the command
list as text for a model's prompt and exits.

## What a host writes

One command per line. Empty lines are skipped and get no reply, so a
host must not wait for one.

| Line | What it does | Sent as |
|---|---|---|
| `look` | lists what is in the window | `snapshot` |
| `look <ref>` | lists only what is inside one element | `snapshot` with a root |
| `press <el>` | presses a control | `act` press, live |
| `select <el>` | selects a row or item | `act` select, live |
| `set <el> <text>` | replaces a field's text or a control's value | `act` set-value, live |
| `type <text>` | types at the keyboard focus | `act` type, live |
| `key <keys>` | a key or shortcut: `return`, `cmd+s` | `act` key, live |
| `menu <A > B>` | chooses from the menu bar | `menu-select`, live |
| `read <el>` | the whole text of one element | `read` |
| `wait <text>` | waits up to 10 s for text to show in the window | `wait` |
| `wait` | waits until the last action has finished changing the window | nothing; it reads what the helper sends |

- `<el>` is a label in double quotes (`"Save"`), found as `--text`
  finds it, or a ref from a listing or a change (`e12`). Two matches
  fail with both refs, as they do today.
- One pair of angle brackets around a menu path, a ref or a quoted
  label is taken off: `menu <Format > Make Plain Text>`, `press <e12>`.
- After `press`, `select` and `read` a label may go without quotes:
  what isn't a ref is taken whole as a label (`press Save As…`).
- `press tab` is refused at once with what to write instead, and so are
  `return`, `enter`, `escape`, `esc` and combinations that start with a
  modifier (`cmd+s`). The PC's model wrote `press tab` in 11 of 34
  runs; as a label it cost 3.1 s to fail.[^step2-linux] Words that could
  be a button (`delete`, `space`, `home`) stay labels, and a quoted word
  is always a label.
- `<text>` runs to the end of the line. It may sit in double quotes,
  which are taken off, for text with a space at either end. `\n`,
  `\t`, `\"` and `\\` stand for a newline, a tab, a quote and a
  backslash; any other backslash is kept as written.
- The app and window are fixed for the session by `-a` and `-w`. A
  line that switches app is left for a later step.

## What Otto writes

Every line starts with a mark and a space, and a newline inside text is
written `\n`, so a reply is always one line.

- `= …` the reply to a command. Each command read gets exactly one `=`
  or `!` line, in the order the commands were read.
- `~ …` what changed after an action's reply. These come after that
  action's `=` line and before the next command's reply.
- `! …` the command failed or was refused, and why, in the helper's own
  words, but for the advice at the end of its two commonest messages:
  "Try `find` or `snapshot`…" becomes `look lists what is there.` and
  "…or narrow it with --role or --id." becomes `Use one of these refs.`,
  since a model told to try `find` writes `find`.

What the lines hold:

- A listing is one line, elements separated by ` | `, each as
  `ref role "label" state`: `Render.node` without the click point, the
  actions, the URL, and without the `id=` unless the element has no
  label. An element with no label and no value that only holds other
  elements is left out; what it holds is listed. At most 200 elements,
  then `(+N more; look <ref> lists inside one element)`.
- An action's reply is its changes so far, separated by `; `, in the
  form `Render.change` gives without its leading `~`: `e7 text "0" →
  "1"`, `+ e45 sheet "Save"`, `- e12 button "OK"`. At most 12, then
  `(+N more; look)`. Notices follow as their messages. With nothing to
  say yet it is `= ok`. An action that answers once (a simulator, a menu
  bar extra) and shows nothing gives the helper's verdict in place of
  `ok`.
- A `~` line holds the same for what landed later. When the wait ends
  uncut and neither the reply nor a later line had a change or a notice,
  the last line is `~ no change seen in the window`, with `; it may
  still have worked` when the helper can't tell (a key). The CLI's
  longer sentences and its advice, which names options the lines don't
  have, stay out.
- `read` gives the text inside the element, else its table's rows
  separated by `; `, else its whole value, else its whole label, cut at
  2,000 characters with a count of the rest.
- `wait <text>` gives the element found, as a listing shows it, or a
  `!` line when the text didn't show in time. A bare `wait` gives
  `= settled` once the last action's wait has ended, at once when none
  is running.
- A line whose first word isn't a command gets `! "…" isn't a command`
  and the list of commands.

## Reads wait, actions cut

In step 1 every request on a connection cut the live wait still running
before it. That is right for an action, and wrong for a read: a `look`
sent 70 ms after a press would list the window as it was, GTK's press
landing 250 ms later, and nobody would be told. So:

- A request that acts (`act`, `menu-select`, the pointer ones) cuts the
  wait before it, as in step 1. Whatever lands late is reported by the
  action that follows, whose own wait runs to its end.
- A request that only reads (`snapshot`, `find`, `read`, `wait`) lets
  the wait before it finish reading the tree first, and is then
  handled. It doesn't wait for the Mac's pixel watch, which is skipped;
  the last line then comes without `cut`.

So a listing or a read after an action shows the window as the usual
wait would have left it, and a chain of actions goes as fast as the
replies come. The owner's decision stands: the reply to an action
comes before the app settles, and a host that wants quiet sends `wait`.
This is about what a read may show.

## When a line fails

Qwen 4 on the Mac, told it may write several commands in a turn, wrote
nine lines blind in one run: a `look`, then presses and sets on ids it
had guessed, and an answer it couldn't yet know. The first press failed
on its guessed id. In another turn it garbled a verb, and in earlier
Finder runs it opened a turn with a sentence. What followed was never
worth running, and stopping at the failure put the model right in the
next turn each time.[^batch-runs]

- When a command fails, the lines Otto had already read behind it
  aren't run. Each gets its own reply, `! not run: the line before it
  failed`, so a host counting replies stays in step.
- A line that isn't a command fails in the same way.
- Otto reads its input as it arrives, so "already read" means written
  by the host before the failure was reported. A host passing a model's
  lines on as they stream should stop passing that turn's lines once it
  reads a `!`; a line it writes in the moment between Otto's `!` and
  its own read of it will run.
- When the input ends, Otto finishes the commands it has, waits for the
  last action's wait to end, and exits: 1 when the last command it ran
  failed, 0 otherwise.

## `--describe`

The text below, as it stands after step 7, with `cmd+s` as the example
on the Mac and `ctrl+s` on Linux. The wording is Otto's own. The bare `wait` isn't in it: a model
doesn't need it once reads wait. Its phrases come from the runs:

- "and nothing else": in 2 of its first 8 runs the PC's model wrote
  sentences where commands go, six turns of them.[^step2-linux]
- "send a key": "press a key" invited `press tab`.[^step2-linux]
- "the lines before it ran": after a failed fourth line the model wrote
  its whole turn again and pressed a button twice more.[^step2-linux]
- "menu <path> … written like": the Mac's model read `menu <A > B>` as
  written and sent the brackets.[^step2-mac]
- "copied from a listing exactly as it is written there": the sentence
  used to end "its ref from a listing, like e12", and the model wrote
  refs with that e whatever letter the listing had, in 5 of 9 runs
  behind the slim MCP profile.[^step7-mac]
- The label before the ref: the Mac's model mistyped five-character
  refs when it wrote several presses at once.[^step2-mac]

```
You operate one app window by writing commands, one per line, and nothing else. Each line gets one line back.
look              list what is in the window, each element as: ref role "label" state
look <ref>        list only what is inside one element
press <el>        press a button, link, tab or other control
select <el>       select a row or item, such as a file in a list by its name
set <el> <text>   replace a field's text or a control's value
type <text>       type at the keyboard focus
key <keys>        send a key or shortcut: return, tab, escape, ctrl+s
click <el>        click it with the mouse when press can't reach it; click twice <el>; click right <el> opens a menu whose items come back to press
scroll <el> <dir> scroll over it: up, down, left or right
drag <el> to <el> drag one thing onto another
menu <path>       choose a menu bar command, written like: menu File > Save
read <el>         the whole text of one element
wait <text>       wait until that text shows in the window
<el> is the element's label in double quotes, like "Save", or its ref, copied from a listing exactly as it is written there; use the ref when a label is shared or missing.
A reply that starts with = says what changed, and where the keyboard focus went if it moved. One that starts with ! says why the line failed: the lines before it ran, and the lines after it were not run. A line that starts with ~ is a change that landed after the reply.
```

## In the helper

- `menu-select` takes `live` as `act` does, on both platforms; choosing
  from a menu bar extra still answers once.
- The socket server looks at the method before it ends the wait before
  it: cut for most, finish reading the tree for the four that read.
- The journal's `time` becomes the moment the helper took the request,
  written to the millisecond; until now it was when the entry was
  written, after the response, to the second. `milliseconds` stays the
  time to the response, which for a live action is its early reply. Old
  lines still read. A model's time between two commands is then the
  next entry's `time` less this one's `time` and `milliseconds`.
  `otto journal` prints as before; its JSON has the finer time.

## What step 2 is checked against

- Unit tests for the parsing and the lines, and for a session against a
  real socket server with stand-in methods: the order of lines, a read
  after an action, a failed line and the ones behind it, the end of
  input.
- The fixture flows, unchanged without `live`.
- A scripted session on the fixture in the private desktop: listing,
  each command, a failing line with others behind it.
- The fixture task with the PC's model through `otto live` against the
  earlier runs (2.9 s with one-line commands over `otto mcp`, 2.5 s
  with `quick`), and on the Mac against its own (6.3 to 6.5 s; Calculator
  7.6 to 8.5 s; TextEdit 5.0 to 5.7 s), with `--describe`'s text as the
  model's prompt.

## Step 2 measured on Linux

Scripted sessions on the fixture, each line timed from when the command
was written:[^step2-linux]

| Line | Reply after | Then |
|---|---:|---|
| `look` | 17 to 20 ms | |
| `press <el>` | about 320 ms, with the change | GTK's click comes 250 ms after the press |
| `press` of a switch | about 170 ms, with the change | |
| `set <el> <text>` | 70 to 85 ms, with the changes | |
| `key tab` | 430 to 590 ms | about 350 ms of it before the wait begins, as in step 1 |
| `menu More > Reset Count` | about 700 ms, with the changes | opening the menu is most of it |
| `read <el>` | 4 to 10 ms | 140 to 270 ms straight after an action, whose wait it lets finish |
| a line that isn't a command | 0 to 2 ms | |
| `press "No Such Button"` | 3.1 s | the Linux helper waits 3 s for an element to appear |

The fixture task with the PC's model through `otto live`, the prompt
`--describe` and one sentence on how to finish (about 380 tokens with
the task), 8 runs each way:[^step2-linux]

| How the model wrote | Whole task | Model | Otto | Right |
|---|---:|---:|---:|---:|
| one command a turn | 2.03 to 2.53 s | 0.64 to 1.03 s | 1.38 to 1.82 s | 8 of 8 |
| several a turn, each sent when the one before had answered | 1.85 to 2.36 s | 0.39 to 0.95 s | 1.41 to 1.54 s | 8 of 8 |
| several a turn, all sent at once | 1.75 to 2.25 s | 0.36 to 0.55 s | 1.39 to 1.78 s | 8 of 8 |

- Earlier on the same task: 4.8 s through MCP's tools, 2.9 s with
  one-line commands over `otto mcp`, 2.5 s with `quick`.[^pc-runs]
- A fast reply that says nothing misleads. While a press replied `= ok`
  at 70 ms, before GTK had clicked, the task ran in 1.4 to 2.0 s, and
  in 2 of the last 18 such runs the count ended one too high: the first
  press's change came in the second press's reply, the model read two
  presses as a count of one, and pressed a third time. With the press's
  reply waiting for its own change the task takes 0.3 s longer and 24 of
  24 runs were right.
- Reads wait: a `look` written straight after an action showed the
  window as the action left it every time.
- Two presses of one button 80 ms apart raised the count by one until
  the helper held the second (the
  [quirks](/research/implementation-notes.md)); five in a row all land.
- The model wrote `press tab` in about one run in three, refused at
  once; and in the last 24 runs ten lines that weren't commands, mostly
  an answer written without the host's finishing word.

Left for later steps, seen in these runs:

- An action on a label that isn't there takes 3 s to fail on Linux.
- On Linux a press that opens a dialog as its own window reports no
  change: only the acted-on window is compared. The next `look` lists
  the dialog, since the session follows the focused window. The Mac
  reports the window that opened.
- `read "Count"` answered `Reset Count`: a label finds an element that
  can be pressed before one whose text matches exactly, which suits
  `press` and not `read`.
- A listing's note still says "`find` still searches them".
- A tooltip that shows after `key tab` is reported as
  `+ e48 group id=GtkTooltipWindow`.
- GTK keeps a menu's items in the tree once it has been opened, so they
  stay in listings after it closes.

## Step 2 measured on the Mac

At 9d145e7, which built as written with no errors or warnings. Scripted
sessions on the fixture, each line timed from when it was
written:[^step2-mac]

| Line | Reply after | Then |
|---|---:|---|
| `look` | 113 to 168 ms | 255 to 307 ms straight after an action, showing the new count |
| `press <el>` | 178 to 259 ms, with the change | |
| `press` of the same button again | about 190 ms | AppKit keeps every press: five in a burst all landed |
| `set <el> <text>` | 253 ms, with the changes | and a 220-character notice that the field is still being edited |
| `key tab` | 184 to 227 ms, `= ok` | a 233-character "can't tell" line before the next reply |
| `menu File > New …` | 670 ms, with the changes | the next `look` lists the new window, which has the focus |
| `read <el>` | 40 to 60 ms | 270 ms straight after an action |
| a line that fails, with two behind it | 101 ms | one `!`, two `! not run`, exit 1 |

- `key tab` then `look`: the listing came 291 ms after it was written,
  about 520 ms after the key, where the pixel watch would have held it
  to about 1.1 s.
- A pop-up opened with `press` answers with the menu and its items
  added; `key escape` answers `ok` and the menu's removal follows as a
  `~` line.
- A menu bar extra chosen with `live` answers once, with nothing after.
- Without `live`: ten fixture actions and a menu choice report what
  2.3.0 reports, in the same time.
- The journal: with pauses of 0.7 and 0.3 s between three commands, the
  next entry's time less this one's time and duration gave 716 and
  306 ms. Older sessions still read.
- The fixture, app, Mac, Catalyst and iOS flows pass.

Qwen 4 on the Mac through `otto live`, with `--describe` as the prompt,
3 runs each:[^step2-mac]

| Task | How the model wrote | Whole task | Right | Before, over `otto mcp` |
|---|---|---:|---:|---:|
| Fixture | one command a turn | 6.0 to 7.6 s | 3 of 3 | 6.3 to 6.5 s |
| Fixture | several a turn | 4.2 to 4.7 s | 3 of 3 | |
| Calculator | one command a turn | 6.1 to 7.0 s | 3 of 3 | 7.6 to 8.5 s |
| Calculator | several a turn | 5.0 to 15.5 s, then 53 to 77 s | 3 of 3, then 1 of 3 | |
| TextEdit | one command a turn | 10.3 to 23.7 s | 3 of 3 | 5.0 to 5.7 s |
| TextEdit | several a turn | 6.8 to 22.5 s | 3 of 3 | |

- Otto's own time on the fixture task fell from about 2.4 s to 1.6 s;
  the Mac's model is the rest, 4.4 to 6.0 s a run one command a turn
  and 2.7 to 3.1 s with several.
- TextEdit was slower than before because of one line of `--describe`:
  `menu <A > B>` was read as written. The model wrote `menu <Format>`
  and `menu <Format > Make Plain Text>` over and over, each refused,
  then fell back on shortcuts. The line now gives the path by example
  and the parser takes one pair of brackets off.
- Calculator with several commands a turn: the model wrote six or seven
  `press` lines at once on five-character refs (`d2513`) and got digits
  wrong, saw the wrong result, and sent the same batch for twenty turns
  and more. One command a turn it was right every time. `--describe`
  now puts the quoted label first and the ref second.
- The lines after a key and after `set` carried the CLI's long advice,
  naming `window activate` and `real=true`. A live line's verdict is
  now a few words of its own; the notice after `set` is still the
  CLI's.

These three were changed after 9d145e7. The Mac's runs on 934e2c2, with
the new wording:[^step2-mac]

| Task | How the model wrote | Whole task | Right |
|---|---|---:|---:|
| TextEdit | one command a turn | 6.9 to 7.7 s | 3 of 3 |
| TextEdit | several a turn | 6.2 and 7.8 s; 40.1 s | 2 of 3 |
| Calculator | several a turn | 4.5 to 9.9 s when right | 4 of 6 |
| Fixture | one a turn; several | 6.1 s; 5.7 s | 2 of 2 |

- The menu line is fixed: the model wrote `menu Format > Make Plain
  Text` right the first time in every TextEdit run, in 4 to 6 commands
  where it had taken 10 to 25.
- The label-first line changed nothing: the model wrote refs every
  time, in all three apps, and still mixed them up in a batch. A
  listing puts the ref first on every element, which may be why.
- One command a turn was right 12 of 12 across the three apps over both
  rounds; several a turn 10 of 14, every failure a batch written blind.
  The last line of `--describe` invites the batches.
- `press "0"` in Calculator was refused: a checkbox whose value is 0
  matched as well as the button labelled 0.
- The iOS flow passed on a fresh simulator at 934e2c2 in 2 runs of 5.
  One failure was a setup step timing out while the model was still
  loaded and the Mac had 23% of its memory free; two were the
  long-press step stopped by the guard rail when Device Hub lost the
  front, the Mac being in use. Nothing the flow runs had changed
  since 9d145e7, where it passed first time.

For step 3, from the Mac's runs:

- The Finder rename, by hand: the listing has no rows, only the name
  text fields, because a row has no label and only holds other
  elements. `select` on a name field answers `= ok` and selects
  nothing; `key return` then does nothing. Typing the name's first
  letters selects the row, and the `key return` after it opens the
  editor, with a reply that only says the list lost focus. So rows
  belong in the listing (or `select` on what a row holds selects the
  row), `= ok` after a select that selected nothing misleads, and the
  focus line is what's missing when the editor opens.
- The model repeats a failing batch unchanged; the note after the same
  command has failed three times would end those loops.
- Refs grow to five characters in a long session; shorter ones would
  be mistyped less.
- An unknown ref's message, a listing's note and the notice after `set`
  still use the CLI's words (`snapshot`, `find`, `--role`).
- A listing says `switch` and `popup` where the "9 elements match"
  refusal says `checkbox` and `popupbutton`.

# Step 3: focus and honest results

Step 2's runs showed where a reply misleads: `= ok` after a `select`
that selected nothing, a press on Linux that opens a dialog and reports
no change, a file's name that can't be selected because its row isn't
in the listing, focus that moves into an editor nobody mentions, and
advice that names commands the lines don't have. This step is about
what a reply says, so that a model can do the Finder rename (select the
file, `key return`, type the name, `key return`) from the replies
alone.

## What Finder looks like

In a list view each file is a row with no label of its own, holding
cells; the name is a text field in the first cell.[^finder-facts]

- The row's `AXSelected` can be set, and `select` on the row's ref
  works. The name field's can't: `select` on it "confirmed" the field
  through `AXConfirm`, answered as if it had selected, and selected
  nothing. A live listing left the row out, having no label, so its ref
  was never shown.
- `key return` with a row selected takes the name field out of the row
  and puts a new text field at the top level of the app, beside its
  windows: the rename editor. `windows` shows it as an untitled window
  56 points wide; the list window stays main but is no longer the
  focused one. `find` doesn't see the editor. `type` with no element
  reaches it, since it is the app's focused element, and so does
  `set-value` on its ref.
- The editor holds the whole name with the part before the extension
  selected. Typing `ideas` makes it `ideas.txt`; typing `ideas.txt`
  would make `ideas.txt.txt`.
- `key return` again renames the file, removes the editor and puts the
  name field back in its row under its old ref, within about 650 ms.
- `set-value` on the name field in the row changes what the tree shows
  and nothing else: the file keeps its name and the tree keeps the new
  text for good.
- In icon view a file is an image with its name as label inside two
  groups; `select` on it fails with an accessibility error; `key
  return` on a selected file opens the same editor.
- Keys go to Finder's focused window, and the owner usually has another
  one open: anything that tests this checks before every key that the
  test window or its editor has the focus.

## `select` reaches what can be selected

- `select` on an element that can't itself be selected selects the
  nearest element around it that can: the row a file's name sits in.
  On the Mac that is the nearest row above it whose `AXSelected` can be
  set, or failing that the nearest container whose selected children
  can be set; on Linux the nearest ancestor whose parent has the
  `Selection` interface.
- It no longer falls back on `AXConfirm` or `AXOpen`, which is what
  "selected" Finder's name field and would open a file. The fallback is
  a press, for tabs and radio buttons, and otherwise the refusal that
  says it can't be selected.
- A listing leaves out an element with no label and no value that only
  holds other elements, as before, unless it is a selected row: that is
  listed, so a `look` shows which file is selected. Not every element
  with a state: Finder's cells all say they have the focus.

## Keys while an editor is open

- An action that names its window makes that window the app's focused
  one before it sends keys, so they don't land elsewhere. With Finder's
  editor open that closes the editor, and the name isn't changed. While
  the editor is open the app has no focused window at all: the list is
  main and not focused, and the editor, which `windows` lists as a
  small untitled window, is neither.[^step3-mac] So when the named
  window is the app's main window and no window of the app is focused,
  or the focused one is small and untitled, the keys are sent as they
  are.
- The notice that keys go to the app's focused window, "which isn't
  window …", is left out in the same case: they go to the editor of
  that very window.

## Where the focus went

- An action's result carries `focus`: the element that has the
  keyboard focus now, when the action moved it and the list of changes
  doesn't already say so, which is when it went outside the window's
  tree (Finder's rename editor) or to another window of the app. The
  later lines carry it too when it moves after the reply.
- It carries the text selected in that element when there is some,
  because typing replaces it: Finder's editor holds `notes.txt` with
  `notes` selected.
- In a live line it is one more item, `focus is now in e77 textfield
  "notes.txt", with "notes" selected`, with a ref that `set`, `read`
  and `press` take. It isn't a line of its own with a mark of its own,
  as the draft had it: a host that reads one reply line per command
  would miss a line written after the `=`.
- A focus that moved counts as the action having done something, so the
  reply doesn't also say that no change was seen.

## What a reply admits

- On Linux an action reports a window of the app that opened or closed
  after it, as the Mac does, so a press that opens a dialog no longer
  says nothing changed.
- A notice in a live line uses wording of its own for the kinds that
  come up most, a few words each and none naming a CLI command. `set`
  on a text field says `not kept until editing ends: key tab or key
  return` where the CLI's notice runs to 220 characters. Kinds without
  wording of their own keep the helper's message.
- On the Mac `set` is refused on a text field that no cursor can be
  put in: it doesn't have the focus and neither its `AXFocused` nor its
  `AXSelectedTextRange` can be set, as with a file's name in Finder's
  list. Finder would show the new name for good and never rename the
  file. The refusal says how such a name is edited: select it, `key
  return`, then type or set the field that takes the focus.
- It took three attempts.[^step3-mac] A warning after the set, on any
  field without the focus, marked TextEdit's font-size box and fields
  on a web page, which do keep the value. The same warning on the
  cursor test still marked the font-size box, a combo box that isn't
  first responder looking just like Finder's field; so the test is for
  text fields only. And a warning wasn't enough: in one run of nine the
  model set the name in the row, was warned, later saw the new name in
  a listing and reported the file renamed. So the set is refused, and
  nothing is left in the tree that isn't so.
- When the element acted on isn't in the window's tree, the result
  reports that element's own change. `type ideas.txt` into Finder's
  editor answered `= ok`, the tree of the list window not having
  changed, and the one failed rename in nine came of it: the model
  pressed return and got `ideas.txt.txt`.[^step3-mac] The reply now
  shows the field's text before and after.
- The messages for a ref that is unknown, stale or gone end with
  `look again` in place of "take a new snapshot", and a listing's note
  about elements out of view no longer names `find`.
- A line that fails for the third time running says so: `this line has
  failed 3 times; look, then try another way`. It informs; nothing is
  refused.

## Which element a label means

- Among the elements a label matches, one whose label is exactly the
  text now comes before one whose value or identifier is. `press "0"`
  in Calculator was refused as ambiguous because a checkbox's value was
  0.
- For an action, an element that can be acted on still comes first.
  `read` no longer prefers those: it takes the exact match, so `read
  "Count"` gives the text Count and not the menu item Reset Count.
- Step 5 took this further, after a row that had scrolled out of view
  lost to rows that contain its name ("Row 1" against "Row 14" to "Row
  17"). An element matches exactly when its label is the text, or when
  it has no label and its value is, which is how a Mac static text
  holds its words; a labelled element whose value happens to be the
  text doesn't count, or Calculator's checkbox with the value 0 would
  be back.
- For a read the order is: elements that match exactly, in view or
  not; of those, the ones in view; then those whose label is the text;
  then those whose label, value or identifier is. A step that would
  leave nothing is skipped.
- For an action it is the order 2.3.0 had: the ones in view; the ones
  that can be acted on; then label; then label, value or identifier.
  With one exception at the first step: when nothing in view matches
  exactly or can be acted on, and something out of view matches
  exactly, the exact ones are taken. That is the rows, and nothing
  else.
- Exact first for an action as well was tried for one commit and was
  wrong on the Mac. There a control often has no label, and the words
  sit in a static text beside it: `text "Name"` and then a text field
  known only by its identifier. Naming the control by those words
  worked because the control matched too, through its identifier, and
  could take the action, and the text lost. With exact first the text
  won: `set "Name" Ada` was refused and `press "Enabled"` clicked a
  label.[^step5-mac] On Linux the fixture's controls carry their
  labels, which is why it looked right there. So `press "Count"` still
  presses a menu item "Reset Count" when the text Count is all else
  that matches, as it did before.
- A fixture flow now names the field and the switch by the words beside
  them, so the macOS flows job holds this.

## `--describe`

- Its last line, "Write several lines at once only when…", goes. One
  command a turn was right 12 of 12 on the Mac's model and several a
  turn 10 of 14; the line invited the batches. A host that wants them
  can say so itself; the lines behind a failed line are still not run.
- The reply paragraph says that a reply also tells where the keyboard
  focus went.

## Step 3 measured on Linux

On the fixture, in scripted sessions:[^step3-linux]

| Line | Before | Now |
|---|---|---|
| `press "Show Sheet"` | `= ok`, then `~ nothing changed` | `= Opened window 96558447 “Sheet”.` |
| `press "Done"` in the sheet | `= ok` | `= The window closed.` |
| `read "Count"` | `= Reset Count` | `= Count` |
| `press e999` | "…take a new snapshot of harness-fixture." | `! e999 is from before the helper restarted: look again.` |
| the same failing line, third time | the same reply | the reply, then `This line has failed 3 times; look, then try another way.` |
| a listing's note | "…`find` still searches them." | `…; a label still finds them` |

- The focus is reported where the toolkit says where it is. Under KWin
  the press that opens the sheet answers with the focus in the sheet's
  field, and the press that closes it with the focus back on a button
  of the main window. Under Sway GTK marks nothing as focused or
  active, so nothing is said.
- `select` through a row has only its unit tests: the fixture's rows
  aren't a list that takes a selection, so `select "Row 2"` is refused
  there as before.
- The fixture task with the PC's model, 18 runs across the three ways
  of writing: 18 right, 1.25 to 2.40 s, and no line that wasn't a
  command.
- The fixture flows pass unchanged.

## Step 3 measured on the Mac

At 851b492, which built as written, with no errors or warnings, and
passed its 631 unit tests.[^step3-mac]

The Finder rename with Qwen 4 through `otto live`, `--describe` as the
prompt, one command a turn:

| | Right | Whole task | Commands |
|---|---:|---:|---:|
| Before otto live, MCP tools and one-line rig | 0 of 9 | | |
| Step 3 at 851b492 | 8 of 9 | 5.7 to 20.4 s | 4 to 21 |
| at b35bdd9, the window named | 8 of 9 | 5.8 to 15.1 s | 4 to 10 |
| at 49e2a0f, the window named | 9 of 9 | 5.9 to 12.8 s | 4 to 13 |

- When it is quick it is four commands: `select` the name field,
  `key return`, `set` on the ref the focus item gave with the whole new
  name, `key return`. The model reads the ref out of "focus is now in …".
- The one failure: it wrote `type ideas.txt` into the editor, which
  held `notes.txt` with `notes` selected, got `= ok`, pressed return,
  and the file became `ideas.txt.txt`. The focus item had said what was
  selected; the reply to `type` said nothing of what the field now
  held. That reply is what changed after 851b492.
- By hand through `otto live`: `select "notes.txt"` answers with the
  row, its cells and the name field now selected; `look` then lists the
  row as selected; `key return` answers `outline "list view" lost focus;
  - textfield "notes.txt" selected; focus is now in h1570 textfield
  "notes.txt" … focused, with "notes" selected`; after the name and
  another return the reply shows the name field with the new name and
  the file is renamed.
- With `-w` naming the window, `type` closed the editor: the rule for
  keys while an editor is open looked for a small focused window, and
  there is no focused window then. Fixed after 851b492.
- `set` on the name field in the row answers with the change and the
  note that the field isn't being edited; the file keeps its name.
- In icon view `select` on a file's image is refused and the file isn't
  opened, but the icon selected before lost its selection in the
  attempt. Fixed after 851b492.

Controls, one command a turn, three runs each: fixture 3 of 3 in 5.7 to
7.3 s; TextEdit 3 of 3 in 5.0 to 7.9 s; Calculator 2 of 3, the third
pressing wrong refs one at a time (refs had four digits by then).

- Ten fixture actions report what 2.3.0 reports. `press --text 0` in
  Calculator presses the button.
- Flows: Mac, Catalyst and iOS passed first time; of the fixture and
  app flows one, the pointer flow with real input, failed at its first
  real click while the mouse was in use and passed three times
  alone.
- A caution for any Finder test: the Mac session's host script quit the
  task's app as cleanup, which for this task was Finder itself. Never
  quit Finder as teardown.

At b35bdd9, with the fixes:[^step3-mac]

- It built first time again; 634 unit tests pass.
- The Finder session with `-w` naming the window: `type ideas` answers
  `= j122 textfield "notes.txt" → "ideas.txt"` with the editor still
  open, and `key return` renames the file, with no notice about focused
  windows. `set` on the editor's ref shows its change and the file is
  renamed on return.
- The rule's other side, TextEdit with two documents in the
  background: keys for the window that isn't main still make it the
  focused one first, and say so; keys for the main one go to it as it
  is, into the right document.
- Icon view: `select "notes.txt"` selects the image through the list
  and deselects the other; `key return` opens the editor, reported with
  the focus item. No file was opened.
- Ten fixture actions report what 2.3.0 reports, none with its target
  twice.
- The Finder rename with the window named: 8 of 9 again, in 5.8 to
  15.1 s and 4 to 10 commands. The failure this time never selected
  the row: it set the name in the row, was warned, and later took the
  listing's word for it. That is the set now refused.
- Controls, once each: fixture 6.2 s, Calculator 6.8 s, TextEdit 6.1 s,
  all right.
- Flows: fixture and apps 8 passed, 3 skipped; Mac, Catalyst and iOS
  passed first time, iOS on a fresh simulator.

At 49e2a0f, with the set refused:[^step3-mac]

- Built first time; 633 unit tests pass.
- `set "notes.txt" zzz.txt` on the row's field is refused in 126 ms
  with the advice, and nothing is left behind: the field still reads
  `notes.txt` and `read "zzz.txt"` finds nothing. `set` on the editor's
  ref works. TextEdit's font-size box, the fixture's field without the
  focus and Chrome's field and combo box are set as before.
- The Finder rename: 9 of 9. Twice the model went straight to `set` on
  the row's field, was refused, and got there by other keys in up to 13
  commands: typing the name's first letters selects the row in Finder,
  and return then opens the editor. It didn't follow the refusal's
  advice word for word, but it ended right and said so truthfully.
- Nothing in the nine runs ended with a wrong claim of success. Still
  worth watching: `press` on the row's name field and `key return` with
  no row selected both answer `= ok` and do nothing, and a model reads
  three of those in a row as progress.
- The other refused lines in the nine runs were sentences (7), one
  `find`, and one ref with the wrong letter.
- Flows: fixture and apps 8 passed, 3 skipped; Mac, Catalyst and iOS
  passed first time, iOS on a fresh simulator.


## Left out of this step

- The role words in the "N elements match" refusal (`checkbox`,
  `popupbutton`) against a listing's (`switch`, `popup`): the tables
  that name roles live in the client and the refusal is written in the
  helper.
- The 3 s the Linux helper waits for an element that isn't there.
- A model that repeats a batch that ran but did the wrong thing: only a
  line that fails is counted.
- A listing still puts the ref before the label.

# Step 4: the live notice and the badge

The owner's decision: the first live session from a host shows a prompt
that explains live mode and waits for approval, as pairing does; later
sessions show a live badge in the menu bar panel, and on Linux a desktop
notification.[^owner]

## Who is asked about, and when

- A host is what pairing calls an agent: the caller's key, made of its
  name, signing team and identifier. A model's loop run from Claude Code
  is Claude Code; one run from a terminal is that terminal, "typed by
  you". So the question is asked once for each agent that is paired,
  and is kept with its pairing: revoking the pairing forgets it.
- `otto live` announces itself with a new request, `live.start`, right
  after its hello. That is where the prompt appears, before the model
  has done anything, and not at the first action, minutes into a task.
- A request that asks for `live` without that announcement (the hidden
  `--live`, a client of its own on the socket) meets the same gate, so
  the prompt can't be gone around.
- The prompt offers what pairing offers: Deny, This session only,
  Allow. It waits two minutes, like pairing, and no answer is a no.
- Refused, the request fails with pairing's error and a message that
  names live mode and says that starting a live session again asks
  again; the agent can still work the usual way. This is the one new
  refusal in otto live, and it is the owner's decision.
- An agent that isn't paired yet and starts with a live session is
  asked about pairing first, and about live mode only once that is
  allowed.
- A helper started for tests, which pairs everyone, allows live too. On
  Linux without a notification server nobody can be asked, so it is
  refused at once, as an unpaired agent is.

## What the prompt says

The wording is Otto's own. On the Mac it is the card the menu bar panel
shows for pairing, in the same shape, the Mac session having read the
sketch against the panel: who is asking at the top, a short lead and
three rows, then what doesn't change. A paired agent's signature and
the chain it was started from are left off.

> AGENT WANTS LIVE MODE
> **Claude Code** in otto-harness
> In live mode it
> · sends one short command at a time
> · gets each answer before the app has finished changing
> · acts sooner and more often than through the usual tools
> Nothing extra is refused in live mode: it can still send any key and
> choose any menu item a paired agent may, including ones that delete.
> Pairing, your policy file, Stop and the journal apply as before.
> [Deny] [This session only] [Allow]
> Allow asks once for this agent; revoking its pairing takes it back.

The sentence about nothing extra being refused is there on purpose. The
owner chose to add no guard rails for live mode on the condition that
the notice says so plainly; "the limits are the same" alone would read
as reassurance.

On Linux it is a notification with the same three answers: "Let Claude
Code use live mode?", and a body that says the same in three sentences.

## What shows afterwards

- A connection that has started live is a live session until it closes.
  The helper counts them for each running agent.
- On the Mac the agent's row in the panel says "live mode" while it
  has one, as a muted caption under its Stop button. Not on the line
  under the name, where "now" and the orange dot already mean that the
  agent acted in the last ten seconds; and not beside the name, where a
  chip was tried first: the text column is about 174 points wide, the
  name "Claude Code" takes 82 and the chip 73, so the name wrapped onto
  two lines and the folder was cut to four letters.[^step4-mac] The
  list of paired agents in Settings says "live mode" before the signing
  team, which is then what gets cut when the line is too long.
- The helper's `live-demo` spike shows the card for a made-up agent, as
  `pairing-demo` does for pairing, and `session-demo live` shows a row
  with the chip, so both can be looked at without a real approval.
- On Linux a live session started by an agent already allowed sends a
  notification, "Claude Code started a live session"; the tower's panel
  shows the same label on the row. The session the prompt was just
  answered for sends none.
- `hello` and `doctor` say whether the caller is allowed live mode, so
  `otto live` can tell the user it is waiting for an answer, as the CLI
  does for pairing.

## Step 4 on Linux

In a private desktop, with a helper started for tests, which allows
everyone: an `otto live` session's journal begins with `live.start`
before its first command, `doctor` says "Caller: Claude Code · … (paired,
live mode allowed)", and the fixture flows pass as before. What a user
is asked and told there is covered by unit tests only, the private
desktop having no notification server: the wording of the notification
and its three answers, the order of pairing and then live for an agent
that has neither, the refusal and its message, one prompt and no more
for an agent allowed, and the count of live sessions going up at the
first live request on a connection and down when it closes.

## Step 4 seen on the Mac

At 9c70e20, which built as written with no errors or warnings and
passed its 661 unit tests.[^step4-mac]

- The live card, from `live-demo`, in light and dark: 400 by 424
  points, nothing clipped. The header in the accent colour; the
  monogram, the name and "in demo-project" on one line, which looks
  right without a signature under it; the three rows, two of them
  wrapping to a second line with their symbols on the first; the plain
  sentence in three lines; the muted line readable at 11 points. The
  pairing card is identical to 2.3.0's.
- The chip beside the name was wrong (above) and became the caption
  under the button.
- Ten fixture actions report what 2.3.0 reports, and a plain press
  raises no prompt.
- Flows: Mac, Catalyst and iOS passed first time; the pointer flow's
  hover step stopped once because the mouse was moved, and passed
  alone.

At 67daccd, with the label moved:[^step4-mac]

- The row is right: the name on one line, the folder whole, the row as
  tall and the button where they were. The caption wasn't: it was drawn
  across the button's own word, an alignment guide inside an overlay
  not having moved it. It is moved by an offset in the commit after.
- The real prompt, answered by hand: `otto live` wrote "Waiting for you
  to allow live mode for “Claude Code” in the Otto prompt (up to 2
  minutes)…" at once, and after Allow the session went on from there.
  `doctor` then says "(paired, live mode allowed)", Settings "Allowed 6
  Oct · live mode · team <ID>", the row carried the caption while the
  session was open and lost it when it ended, and the panel's recent
  list says "started a live session". A second session raised no prompt
  and wrote nothing to wait for.
- Not tried on the real card: Deny, "This session only", and an agent
  that isn't paired yet; the unit tests cover those.
- Flows: fixture and apps 8 passed, 3 skipped; Mac, Catalyst and iOS
  passed first time.
- The fixture task with the Mac's model through `otto live`, live
  allowed: right, Otto's part 1.6 s for 7 commands, as before.

At 40f456c, with the caption moved by an offset of 15 points:[^step4-mac]

- The caption sits under the button: its top about 4 points below the
  button's bottom, its bottom about 11 above the card's edge, centred
  and no wider than the button, readable in both looks. The rows are as
  tall as a row without it, and the button hasn't moved.
- `spike panel` brings the panel back from Settings to the dashboard.
- Flows: fixture and apps 8 passed, 3 skipped; Mac and Catalyst passed.
  The iOS flow failed twice at its long press, which ran and didn't
  register, while the local model was still loaded and 17% of the Mac's
  memory was free; with the model unloaded it passed first time on a
  fresh simulator. That is the third time it has failed only with the
  model in memory (the [release process](/plan/release-process.md) has
  the note).

## Left out of this step

- A way to take back live mode and keep the pairing.
- A line for live mode in the policy file.

# Step 5: pointer actions

## What the pointer is used for

A month of agent sessions made 215 pointer requests, a few per cent of
all requests:[^pointer-use]

| Action | Requests | Notes |
|---|---:|---|
| click | 198 | 121 by the real mouse, 71 in the background; median 1.3 s |
| scroll | 12 | 8 in the background; median 1.4 s |
| drag | 3 | one session; median 2.9 s |
| double-click, right-click | 1 each | |
| hover | 0 | |

About half named an element and half gave a point. So `click` gets the
care; `scroll` is second; right-click and double-click are rare and have
no substitute, so they are forms of `click`; `drag` is rare and stays;
hover is left to the CLI. A click costs about 1.3 s where a press costs
0.2 to 0.3, so an early reply is worth more here than it was for
presses.

## The lines

| Line | What it does |
|---|---|
| `click <el>` | clicks the element's click point |
| `click twice <el>`, `click right <el>` | a double-click; a right-click, whose menu items come back to press |
| `click real <el>` | with the real mouse, without trying the background first |
| `click <x>,<y>` | a point in the window, in its own points |
| `scroll <el> <direction> [amount]` | scrolls over it: `up`, `down`, `left`, `right`; 300 points unless an amount is given |
| `drag <el> to <el>` | drags one onto the other; either end may be a point |

- The words after `click` combine: `click real right <el>`.
- For these lines an element is a ref or a label in double quotes. A
  label without quotes isn't taken, as it is after `press`: `click Real
  time` would otherwise click something called "time" with the real
  mouse.
- A point is of use to a model that has seen the window, which comes
  with pictures in step 6; until then `--describe` shows the element
  forms only.
- A drag names its two ends and Otto moves through the points between,
  as `drag` does today (at least 12 moves, eased). Stops on the way
  aren't built: three drags in a month. The line leaves room for them,
  `drag <a> via <p> to <b>`.
- A drag into another window or app, hover, swipe and long-press are
  left to the CLI and the MCP tools.

## Answered live

- `pointer` takes `live`, as `act` and `menu-select` do, and a pointer
  request cuts the wait before it like any action.
- On the Mac a click or scroll that goes to the window in the
  background answers after its first read; whether it showed an effect,
  and the note when it didn't, come on the last line, since the route
  compares the window's pixels after its wait. A reply sent early there
  is never followed by a second try with the real mouse: the route
  gives up before its wait when the events can't be sent, and after it
  only for a right-click whose menu didn't show.[^pointer-use]
- One sent with the real mouse answers after its first read too, and
  the pixel watch for a click on a canvas, which is most of a real
  click's wait, no longer holds the reply.
- What the reply can't shorten is what comes before the wait: a
  background click focuses the window without raising it, pauses 150 ms
  and takes its pictures, about 0.8 s in all; a real click takes its
  turn, raises the app, clicks and puts the cursor back, about 0.6 s.
  So a click's reply should come at about 0.6 to 0.7 s where the whole
  click takes 1.2 to 1.8 s.[^pointer-use]
- A right-click answers once, when its menu has been read, so the items
  are in the reply. So does a drag that ends in another window.
- On Linux the pointer is always the real one, through the compositor,
  and acts at once, so its early read is the ordinary one, not the
  patient one a press through accessibility needs.

## The front, with the real mouse

A step with the real mouse brings the app forward and, when its wait
ends, gives the front back to the app the owner had there. That is per
action, and live makes the actions come faster: with four real clicks
in one live session, each sent as soon as the last had answered, the
owner's app came back in front for about a quarter of a second between
every two clicks.[^step5-mac]

The owner's decision: the target app stays in front during such a run.
What is built is the smaller of two versions considered:

- When a live wait is cut by a request that itself asks for real input,
  the front isn't given back: the app that had it is remembered for the
  agent, and the next real-input step takes that over as the app to
  give the front back to. The front goes back once, when a wait ends
  without being cut that way: uncut, cut by a command that doesn't use
  real input, or let finish by a read.
- The turn with the mouse and keyboard is released after every step, as
  before. Another session waits no longer than it did, and nothing new
  is refused.
- If the remembered app isn't taken over within a second and a half
  (the next request failed before it reached the mouse, or the
  connection dropped), the front is given back then.
- If the user brings another app forward during the run, the front is
  theirs: nothing is given back over them, and the remembered app
  is dropped.
- Without `live` every step gives the front back as it always did.

## What the replies say

- The notes about the background route get a few words each: a click
  that showed nothing says that nothing visible changed, that it may
  still have worked, and that `click real <el>` uses the real mouse;
  one that went by the real mouse says so.
- A line stopped because the user moved the mouse or typed ends with
  "Wait a moment before writing it again", so that a model doesn't
  fight the owner for the mouse; the note after three failures of the
  same line backs it.
- The refusals that say "`click` it instead" now name a line that
  exists. Two on Linux still said a click was something "Linux desktop
  apps can't do yet", which stopped being so when the pointer came;
  they say to click.

## Step 5 measured on Linux

On the fixture in Sway, where the pointer is a virtual one in the
private desktop:[^step5-linux]

| Line | Reply |
|---|---|
| `click "Click canvas"` | `= … "No clicks yet" → "Clicked at 39,35"` |
| `click right "Right-click me"` | the menu added, its two items in a `~` line; `press "Mark as done"` then gives "Chosen: done" |
| `drag "Drag me" to "Nothing dropped"` | `= … "Nothing dropped" → "Dropped: token"`, after 1.1 s, most of it the drag itself |
| `scroll "rows-scroll" down` | the rows that came into view added and those that left removed |
| `click Click canvas` | refused: a ref, a quoted label or a point |

- A click answers in 177 ms, its read 60 ms after the click, where the
  usual wait and `quick` both take about 310 ms.
- The fixture task with the PC's model and the three new lines in its
  prompt (1,524 characters): 12 of 12 right in 1.7 to 2.2 s, as before,
  and the model didn't reach for the pointer where a press would do.
- GTK makes an empty tooltip window as the pointer passes over things,
  and it shows in a reply as `+ e48 group id=GtkTooltipWindow`. Left as
  it is.

## Step 5 measured on the Mac

At c066fb6, which built as written with no errors or warnings and
passed its 682 unit tests. Usual and `quick` through `otto mcp`, live
through `--live --json`, the three taken in turn, medians in
milliseconds:[^step5-mac]

| Action | Usual | `quick` | Live: reply | Live: done |
|---|---:|---:|---:|---:|
| click on a button, background | 1148 | 1124 | 872 | 1114 |
| click on the canvas, same point, background | 1789 | 1760 | 914 | 1754 |
| double-click on the canvas | 1894 | 1832 | 1010 | 1841 |
| click on the canvas, real mouse | 1629 | 1627 | 774 | 1592 |
| scroll the rows, background | 729 | 709 | 428 | 668 |
| scroll the rows, real wheel | 1125 | 1113 | 836 | 1058 |
| the drag | 2813 | 2840 | 1966 | 2802 |

- The change is in the reply whenever there is one: the button's label,
  "Clicked at …" for a click at a new point, the ten rows that moved,
  "Dropped: token". The notes and the verdict are on the last line every
  time: `backgroundUnconfirmed` for a click that showed nothing, the
  front given back after a real one.
- A background click's reply comes at about 0.9 s, later than the
  0.6 to 0.7 guessed: the preparation before the event is sent is most
  of it, and live doesn't touch that. A real click's comes sooner, at
  about 0.8 s, and is half its whole time.
- `quick` makes no difference to a pointer action on the Mac, as before.
- A right-click with `--live` answers once, at about 1.6 s, with its
  menu's items among the changes.
- Without `live`, every pointer action reports what 2.3.0 reports, in
  the same time.
- The lines by hand through `otto live` all did what they say; a click
  on a text field answered "the real mouse was used, as text fields
  don't take background clicks; set <el> <text> puts text in one
  without a click".
- `scroll "Row 1" down` after the list had scrolled was refused as
  ambiguous: "Row 1" itself was out of view and "Row 14" to "Row 17",
  which contain it, were in view. A label that matches exactly now
  comes before ones that contain it, in view or not. On the Mac a
  static text has no label and holds its words as its value, so "a
  label that matches exactly" includes the value of an element that has
  no label; the first version, labels only, passed on Linux and changed
  nothing on the Mac.
- Flows, with no model in memory: fixture and apps 8 passed, 3 skipped;
  Mac, Catalyst and iOS passed first time.

The chain of four real clicks in one live session, Chrome in front,
the front app sampled every 20 ms:[^step5-mac]

| The next click sent | The fixture in front, per click | Chrome back between clicks |
|---|---:|---:|
| as soon as the reply arrives | about 0.5 to 0.6 s | 0.25 to 0.28 s |
| 0.5 s after the reply | about 1.0 to 1.1 s | 0.24 to 0.29 s |
| 1.5 s after the reply | about 1.3 to 1.4 s, the whole wait | 0.9 to 1.0 s |

So with a host that sends the next click at once, the owner's app comes
back for a quarter of a second between every two clicks: four flips in
3.2 s. The Mac session's smaller proposal, after measuring: keep the
front when a live wait is cut by another real-input command on the same
connection, and still release the turn after every click, so that no
other session waits longer than today. Following the decision above,
that version is what was built.

With it, at 6b140b2:[^step5-mac]

| The next click sent | The fixture in front | Chrome back |
|---|---|---|
| as soon as the reply arrives | one stretch of 3.7 s | once, 0.9 s after the last reply |
| 0.5 s after the reply | one stretch of 5.1 s | once, after the last |
| 1.5 s after the reply | four stretches of about 1.3 s | about 1 s between, as before |

- A `press` after two real clicks gave the front back about 70 ms after
  it was sent, a `look` about 190 ms after.
- The host killed after the second reply: the front back about 85 ms
  later. A third line naming a ref that doesn't exist: refused at once,
  and the front back 1.47 s later, the hand-off's patience.
- Another session's real click on another app between two of the run's
  clicks waited 0.4 s for its turn, clicked, and gave the front back to
  the owner's app as it would have without the run.
- Another app opened in the middle of the run kept the front; nothing
  was given back over it.
- Without `live`, four real clicks handed the front back four times, as
  in 2.3.0.

At 594b13a, the head that merged, with acting back on 2.3.0's
order:[^step5-mac]

- 696 unit tests pass. The five commands that had differed from 2.3.0
  at 6422ccf (`press --text Enabled`, `Name`, `Flavor`, `Volume`, and
  `set-value --text Name`) do what 2.3.0 does again; through `otto
  live`, `set "Name" Cy` sets the field and `press "Enabled"` turns the
  switch on in 189 ms.
- After the list has scrolled, `scroll "Row 1" down 100`, `read "Row
  1"` and the CLI's `read --text "Row 1"` all find Row 1.
- The flows pass, the new steps in `basics.yaml` on the Mac fixture
  among them, and iOS first time on a fresh simulator.


# Step 6: pictures

`see` gives a model that can take images a picture of the window, and
`see <el>` of one element. On the Mac's model a 440 by 648 picture
cost 1.1 s to read and a 1440 by 900 one 3.8 s, so a picture is small
unless the host asks otherwise.[^mac-runs]

## The line and its reply

- `see` is sent as `screenshot`, which already makes a picture of one
  window and never of another app's. `see <el>` crops to an element,
  named by its ref or by its label in double quotes as on the other
  lines; the session turns a label into a ref first with a `read`,
  since `screenshot` takes only a ref, having waited out a running
  action itself, as a `read` would only hurry it. So a label names for
  `see` what it names for `read`, which can be a caption and not the
  thing captioned: on the GTK fixture `see "Click canvas"` is the
  caption inside the canvas, 78 points wide, and the canvas is had by
  its ref.
- The reply is one line like any other: `= picture <file> 420x628`. The
  file is a PNG in the folder `screenshot` uses, where pictures are
  deleted after an hour since they can show personal data. A host
  attaches the file to what it gives its model. With `otto live
  --inline-pictures` the line carries the picture itself,
  `= picture data:image/png;base64,… 420x628`, for a host that would
  only read the file to encode it.
- The longest edge is at most 768 pixels, one pixel to a window point
  when the window fits: the Mac fixture's window comes whole at 440 by
  648, a 1440 by 900 window at 768 by 480. `otto live --picture-size
  <n>` changes the limit.
- A picture of one element comes at the element's own size. The limit
  used to shrink the window and the element was cut from that, so a
  button 47 points wide in a 1200-point window came 31 pixels wide. For
  an element the limit now applies to the element; this changes
  `screenshot --element` for the CLI and MCP too, on the Mac, on Linux
  and for Android devices from either. Nothing relied on the old size:
  no flow takes an element's picture, and OCR and the pixel watch take
  their images another way.[^step6-mac-sketch]
- `crop` in the result is the area the picture shows, which is the
  element's visible part rounded out to whole pixels, and no longer the
  element's frame: with a frame that has a fraction the two differ, and
  what a caller divides by has to be the picture's truth.
- An element the listing calls not visible (scrolled out of a scroll
  area, though still inside the window's frame) is refused, where it
  used to come back as a strip of whatever covered it.
- When an element is larger than the limit and its picture is shrunk,
  the `scaled` notice says so in words of its own, naming the crop's
  corner to add, since passing the scale to `pointer` isn't enough for
  a crop.
- A `screenshot` waits for the whole of a live wait before it, the
  pixel watch included (`waitsOutLiveWait` on the method, beside
  `letsLiveWaitFinish`: a request cuts a live wait, lets it finish its
  reads, or waits it out). A `look` lets the wait finish its reads and
  skips the rest, which is right for a listing and wrong for a picture:
  on the Mac a page that repainted 450 ms after a press, with no change
  in its tree, still showed its old self in pictures taken up to
  350 ms, while the press's own wait ran to 815 ms because the pixel
  watch saw the repaint.[^step6-mac-sketch] With a model between the
  lines the wait has ended by the time `see` comes, so it costs
  nothing; it costs when the two come together, which is when the
  picture would be stale.
- One limit stays: when the action also changed the tree, its wait ends
  without a pixel watch, and a repaint later than that isn't waited
  for.

## Clicking what was seen

A picture that had to be made smaller no longer has one pixel to a
point, and one of a single element starts at that element's corner. An
agent that had to divide every coordinate by 0.741 by hand once got it
wrong, which is why `screenshot` makes one pixel a point when it can.
`see` can't always, being small on purpose. So the session keeps the
arithmetic to itself:

- A point in a line, `click 120,45`, is a point as it is in the last
  picture the session gave: Otto turns it into the window's point from
  that picture's size against what it shows, and its corner. `scroll`
  and `drag` take points the same way.
- It measures the picture itself, its width over the width in points of
  what it shows, and not the `scale` the helper reports, which is
  rounded to three places and put the far edge of a 768-pixel picture a
  point out. And it aims at the middle of the pixel named, not its
  corner.[^step6-mac-sketch]
- Where the picture's own measure is more than a tenth from the
  helper's `scale`, the window's frame isn't what the picture shows (a
  device's screen in a host's window, say) and `scale` is used.
- Before any picture, a point is in the window's own points, as in
  step 5.
- The Mac's note that a picture was scaled is left out of the reply,
  the model having no use for it.

## `--describe`

Pictures are for a host that passes them on, so the lines about them
are added to the text only with `otto live --describe --pictures`:

```
see               a picture of the window
see <el>          a picture of one element
click <x>,<y>     click a point as it is in the last picture
```

A host whose model can't take pictures, or that doesn't attach them,
leaves the flag off and its model is never told of `see`.

## Step 6 measured on Linux

On the fixture in Sway, whose window is 1276 by 773 points
there:[^step6-linux]

| Line | Reply |
|---|---|
| `see` | `= picture /tmp/otto/harness-fixture-….png 768x465`, a 22 KB file, 0.60 pixels to a point, after about 0.5 s |
| `click 575,48`, the canvas's middle as the picture shows it | `"No clicks yet" → "Clicked at 306,36"`: the middle of the canvas, 305,35, to within the pixel's own size of 1.7 points |
| `see <the canvas's ref>` | a picture 610 by 70 of the canvas alone, at its own size (368 by 43 before the limit applied to the element) |
| `click 305,35`, the middle of that picture | `"Clicked at 305,35"` |
| `see zz1` | `! Unknown ref zz1: look again for the refs there are now.` |
| `see` with `--inline-pictures --picture-size 200` | the same line with a data URL of 3,800 characters, 200 by 121 |

- So a point taken off a picture lands where it was pointed, for a
  picture made smaller and for one of a single element.
- A picture takes 0.5 to 0.8 s in the debug build on Linux, most of it
  shrinking and encoding the image.
- With the PC's model the plumbing held and the model didn't: asked to
  take a picture and click in the canvas, it took the picture (its
  prompt grew by about 390 tokens) and clicked in three runs at points
  nowhere near the canvas, 130,100 and the like, then read "No clicks
  yet". It can't place things in a picture this size, or at all. What
  the Mac's model does with the same task is the test that counts; a
  grid drawn on the picture, which `screenshot` can do, is the thing to
  try if it does no better.

## Step 6 measured on the Mac

The Mac's two files, written on Linux, compiled as they were at
ccbb40c, and 718 unit tests pass.[^step6-mac]

Points read off a picture, as the error in window points between where
a click was aimed and where the page or the fixture says it landed:

| Picture | ddf52e8: helper's `scale`, the pixel's corner | ccbb40c: the picture's own measure, the pixel's middle |
|---|---|---|
| Fixture, whole window and the canvas alone, one pixel a point, six points | exact | exact |
| Web canvas in Chrome, 1200 by 946 as 768 by 605, twelve points | -2 to 0 across, -2 to -1 down | -1 to 0 both ways |
| The web area alone, 1200 by 859 shrunk to 768 by 550 with its corner at 0,87, seven points | | -1 to 0 both ways |

All three 24-point squares on the canvas were hit each time. `see`
takes 150 to 190 ms on the fixture and 80 ms through the socket for
Chrome's window.

Pictures of one element:

- Chrome's "Paint" button, 47 by 22 points in a 1200-point window,
  comes 47 by 22 at scale 1 with no notice (31 by 15 before), and 94 by
  44 at scale 2 without `points`.
- The fixture's canvas with a limit of 300 comes 300 by 55 at 0.789
  with the sentence for an element.
- An element cut by the window's edge comes as its visible part with a
  crop that says so; one in a sheet has its crop in the parent
  window's points, and a click at a point read off it closed the
  sheet.
- A text scrolled under the title bar is refused; the one just below
  the bar still comes whole.
- Labels and a grid drawn on an element's picture line up.
- On a simulator the window's frame in the result is Device Hub's
  window, 297 by 647, while the picture shows the device's 402 by 874
  points, so the session's guard is what makes a point right there: a
  click at the Safari icon as a 353 by 768 picture showed it opened
  Safari.

A press and a `see` written together:

| Case | When the picture was taken, after the press's reply | Fresh |
|---|---|---|
| The fixture's switch | 340 to 360 ms | yes, three of three |
| A click on the canvas that changed nothing | 900 ms, behind "nothing visible changed" | yes |
| The late page, a press that changes no tree | 770 to 780 ms, behind "only the window's pixels changed" | yes |
| The late page, the first press, which also moves focus | 288 ms | no: the old box |

The last row is the limit the design names: the tree changed, so the
wait had no pixel watch and ended before the repaint. Taking pictures
until two match wouldn't catch it either, the pixels being steady and
old at 288 ms; only a longer fixed wait would, and that taxes every
picture for an app late by an amount nobody knows. A model has
`wait <text>` and a second `see` for it.

Outside `otto live` nothing moved: `screenshot` of a whole window
prints 2.3.0's lines with identical pixels and is no slower, and the
ten fixture change lists are 2.3.0's.

One fault came with the change and one was there before it:

- `simulatorImage` read simctl's PNG lazily and removed the file as it
  returned, so the picture could be encoded only because the shrinking
  inside the function had redrawn it. An element's picture now asks
  for the full size, so `screenshot --element --no-points` on a
  simulator answered "can't encode PNG", as `--max-size 0` on a
  simulator already did in 2.3.0. The image is now read whole while
  the file exists.
- `see` took only a ref, and a model writes the label, as it does on
  every other line; it takes either now.

At a12736f, the head that merged: 721 unit tests pass and the flows
pass, iOS first time. On a simulator an element's picture without
`points` comes 205 by 274 at scale 3 and the whole screen at full size
1206 by 2622. On an Android emulator the Gmail icon comes 205 by 272 at
scale 1 where 2.3.0 gave 67 by 88 at 0.32, and a grid's lines sit where
they should.

The Android flow failed three times in the Mac's runs of this step and
each time the machine was overloaded, a load average of 100 and more
from a new emulator's first minutes and other checks beside it: typing
three characters took 31 s for 5, a press far down the list 39 s for
23. On one fresh emulator with nothing else running, 2.3.0, a12736f
and 2.3.0 again all passed in 177 to 182 s with the same step times. A
new emulator wants a few quiet minutes before a flow is trusted.

`see` by label on the Mac fixture gives the canvas for `see "Click
canvas"`, 380 by 70, and the word for `see "Enabled"`, 49 by 16, not
the switch beside it: read's rule, as designed. The rule an action
follows would give the switch there, and on the GTK fixture still the
caption, the canvas having no label of its own; neither a word nor a
switch is a picture a model needs, so the rule stays, and what is
worth changing is the read the session spends to learn the ref (see
what is left for later).

## The Mac's model with pictures

Qwen 4 with the prompt from `--describe --pictures`, no hint to take a
picture:[^step6-mac]

| Task | Passed | Time | What it did |
|---|---|---|---|
| Fixture: click near the right end of the canvas, then say what the text under it reads | 3 of 3 | 6.0 to 9.5 s | a picture each time unasked, twice of the canvas alone and once of the window, then a click at 350,35, 370,35 and 400,570, each landing where it pointed |
| Web canvas in Chrome, 1200 by 946: click the green square, in a new place each run, 90 points wide | 3 of 3 | 11.3 to 12.4 s | landed 3, 6 and 22 points from the middle |
| The same with squares 30 points wide | 2 of 3 | | the miss was its own aim, 20 to 30 pixels off on a target 19 pixels wide in the picture; 3 of 3 with `--picture-size 1200` |
| Preview: what word is written in the picture, which the tree doesn't hold | 3 of 3 | 3.1 to 3.8 s | `look <ref>` of the image, then `see <ref>` |

- It writes a point in the picture's own pixels, within 1 to 4 pixels
  of where it means, so the session's arithmetic is all the conversion
  there is, and no grid was needed. The PC's model, by contrast, can't
  place anything.
- `see` takes 90 to 130 ms; the turn that reads the picture costs 1.0
  to 2.2 s of the model's time.
- A small target wants a larger picture: a host with such a task
  should raise `--picture-size`.
- It never acted twice because a picture looked unchanged, so the
  limit of the first press on a late page has no case against it yet.
- In these tasks it often wrote a sentence before its command ("I need
  to see the page…", `<tool_call>`), each refused and costing a turn
  of about a second, up to five in a run. It didn't in step 2's runs.

## The model talking before its command

The Mac counted the lines refused as not a command over the three
picture tasks, three runs each, with the prompt and the host
varied:[^step6-mac]

| What was tried | Lines refused in nine runs | Tasks passed |
|---|---|---|
| The prompt as it is with `--pictures` | 20, and 17 the same morning | 6 of 9, and 9 of 9 that morning |
| Plus "Write only command lines until the task is done; then write your answer." | 14 | 8 of 9 |
| The first sentence ending "…and nothing else: no explanations, no tags." | 20 | 5 of 9 |
| The host not stopping at the first newline and taking the first line that is a command | 11, with 50 lines passed over | 7 of 9 |
| A worked example before the task | 4 | 6 of 9: twice it clicked without taking a picture |
| The model's thinking turned on | 5 | 9 of 9, the canvas task in 9 to 17 s for 6 to 9.5 |

- No wording cures it; nine runs can't tell the three prompts apart
  and none is near none. The lines are the model reasoning about what
  to look at ("Let me first get a picture of the window") and reaching
  for a tool call, with nowhere to put either. A place to think is what
  cures it, at the price of the thinking's time.
- So `--describe` keeps its words. A host that gives its model picture
  tasks turns its thinking on if it has any; that is for step 8's
  notes. Behind the slim MCP profile the sentence goes in the model's
  message and the lines in the tool's argument, so there it shouldn't
  arise.
- A plain task that asks for an answer at the end drew no sentences,
  so it's the pictures and not the asking. It drew something else,
  twice at the start of each run: `: press <ref>`, a good command
  behind a colon. A colon before a command is forgiven since step 7.
- In about three runs of sixty the model wrote a ref with the letter of
  the prompt's example, `press e1714` where the listing said x1714,
  was told the ref was from before the helper restarted, looked again,
  saw x refs and wrote e again, for two to four turns. Since step 7
  the session remembers the letter of the refs it last listed and says
  "e1714 isn't a ref here: refs start with x now." It doesn't put the
  letter right itself: the letter is what tells a ref of an earlier
  start of the helper from one of this start.

## Left for later from step 6

- `see "label"` spends a `read` of the element's text to learn its
  ref. A selector on `screenshot`, resolved in the helper, saves it,
  and could follow the rule an action follows; step 7's `see` tool
  wants an element by label too.
- Android gives no `scaled` notice for a picture that was shrunk, in
  2.3.0 or now.
- The narration above.


# Step 7: the slim MCP profile

`otto mcp --slim` is `otto live` for a host that speaks MCP and can't
be given a loop of its own: the same lines, the same replies, three
tools instead of twenty-four. What MCP costs a small model is the
reading, about 10,400 tokens of tool definitions, and the slim profile
is a few hundred.[^mac-runs][^pc-runs]

## The tools

| Tool | Arguments | Answers with |
|---|---|---|
| `look` | `app`, `window`, `element`, all optional | with no `app`, the running apps and how many windows each has; with one, what `look` answers in a live session, or `look <ref>` for an `element`, and the titles of the app's other windows when it has any |
| `do` | `app`, `window`, `lines` | each line's reply, one a line, as a live session gives them |
| `see` | `app`, `window`, `element` | the picture as an image, and its size |

- `do` takes the lines of `otto live`, any number, one a line. Its
  description carries the grammar, since a host may not show a model
  the server's instructions; it is built from the same pieces as
  `--describe`, so the two can't drift apart.
- A line that fails stops the rest, as in a live session, and the call
  is marked as an error; the lines that ran keep their replies in it.
- A reply comes before the app settles, as in a live session. What
  lands later is given first in the next call's answer, as `~ after
  your last call: …`, since the next call may be minutes later and
  about something else. An MCP server can't push text to a model
  between calls, and waiting out every action would give back the time
  the early reply saves.
- `do` has one line a live session doesn't: `launch` starts the call's
  app when it isn't running, by the method the other profile's
  `launch` tool uses, and answers `= already running` when it is
  (`…, with no window` when it has none; see the Mac's run below). A
  model behind MCP has no shell to start an app with, so without it
  "not running" is a dead end; and step 9 turns App Nap off only for
  apps Otto launches. `look` and `see` of an app that isn't running
  point to it.
- `see` gives the picture as MCP image content, not a file's path. A
  point in a later `do` line is taken as it is in that picture, by the
  same arithmetic. A `see` line inside `do` gives its picture the same
  way. `--no-pictures` leaves the tool out, for a model that can't take
  images, and the lines about pictures out of `do`'s description.
- `look` with no `app` is the one thing a live session has no line
  for: a session is started for one app, and a model behind MCP has to
  find it.

## How it runs

- The server keeps one live session, for the app and window of the
  last call; a call that names another ends it and starts one there. A
  session is a connection to the helper, so the Control Tower shows it
  as a live session, and the live notice is asked for as `otto live`
  asks, once for the host.
- Nothing in the helper changes: the profile is a second front for the
  session `otto live` runs.
- `--slim` is hidden for now, like `otto live`, until the release
  decides what to call experimental.

- When the connection to the helper is lost, a new session is started
  once. A line that only reads is run again on it; an action that was
  on its way is not, since it may have reached the app, and the model
  is told to look.

## Not in it

- `apps`, `windows`, `doctor`, the simulator and Android tools, flows
  and recording. A target written `sim:<device>` or `android:<device>`
  works as an `app`, as it does for `otto live`.

## Step 7 measured on Linux

The fixture task (press Increment twice, set the name, turn the switch
on, say the count and the greeting) with the PC's model, three runs
each way:[^step7-linux]

| | `otto mcp` | `otto mcp --slim` |
|---|---|---|
| Tools | 24 | 3 |
| Tool definitions and instructions | 39,154 characters | 2,925 |
| The model's first prompt | 10,224 tokens | 978 |
| Passed | 3 of 3 | 3 of 3 |
| Time | 2.9 to 3.7 s | 1.7 to 2.9 s |
| Tool calls | 3 or 4 | 2 or 3 |

- The model wrote five lines in one `do` each time, by ref after a
  `look` in two runs and by label with no `look` in one, and each line
  had its own reply in the answer.
- The task is as fast as through `otto live` itself (1.8 to 2.5 s in
  step 2), so on this model the profile costs nothing over the lines.
  The other profile has got faster since step 1 measured 4.8 s, the
  model now sending the task as one `steps` call.
- One run showed a late line unmarked: a click answered `= ok`, and
  its change came at the head of the next call's answer as a plain
  `~` line, because that call's `read` had hurried the click's wait
  and the change arrived while the read was on its way. Every `~` line
  before a call's first reply is from an earlier call, and is marked
  so.
- `look` with no app answers `harness-fixture: "Harness Fixture"`, and
  that name works as an `app`. After the fixture was quit, `look`
  answered that no such app is running and to start it with `do` and
  the line `launch`; `launch` then `look` in one `do` took 0.4 s.

## Step 7 measured on the Mac

At aa79b62 it built as it was, 759 unit tests pass and the flows pass,
iOS first time.[^step7-mac] The fixture task with the Mac's model,
three runs each way in the same hour:

| | `otto mcp` | `otto mcp --slim` | `otto live` |
|---|---|---|---|
| Tool definitions and instructions | 39,407 bytes | 3,096 | |
| The model's first prompt | 10,380 tokens | 985 | |
| Reading it cold, to the first output | 16.5 s | 2.3 s | |
| The task, once the prompt is cached | 11.4 and 11.9 s | 9.3 and 10.0 s | 6.2 to 7.8 s |
| Written per call | 36 to 129 tokens | 26 for a `look`, 46 to 87 for a `do` of two to seven lines | |
| Passed | 3 of 3 | 3 of 3 | 3 of 3 |

- A tenth of the tokens and a cold read of 2 s for 16. Warm, the slim
  profile is 2 s faster than the other, and would be 4 but for the
  letter, below.
- The picture tasks through `--slim`, the picture reaching the model
  as MCP image content: the green square 3 of 3 in 14 to 15 s, the
  word in Preview 3 of 3 in 3 to 6 s, the fixture's canvas 2 of 3 (the
  miss was the model clicking past the canvas's end and never
  recovering).
- No line was refused as not a command in nine runs, where plain lines
  drew 20 that day: behind `do` the model's sentences go beside the
  call and cost nothing.
- A `see` straight after a `do` came behind `~ after your last call:
  no change seen in the window…`, 916 ms after it, so a picture waits
  out the action before it through MCP as well.
- The Control Tower shows the slim session as a live one.

What the Mac's run changed:

- **The letter.** In every slim run the model's first `do` was written
  with the letter of the prompt's example, `press e1241` where the
  listing said y1241, refused whole with the new sentence and written
  again right: one call and about 2 s a run. Through plain lines it
  was three runs in sixty; writing several lines in one call the model
  takes the prompt's letter every time. On the PC the helper's letter
  hid it. The session won't take the other letter for the model, even
  for a number it has itself listed: a server restarted under a
  conversation that holds an old start's refs would then press a
  different element than the one named, which is what the letter is
  there to stop. The cure was the prompt: with "its ref from a
  listing, like e12" the first `do` had the wrong letter in 5 of 9
  runs; with "its ref, the first word of each element in a listing"
  in 0 of 12, though once a ref lost its letter altogether; with "its
  ref, copied from a listing exactly as it is written there" in 0 of
  12 with the task right 12 of 12. The last is the wording now, in
  `--describe` and in `do`, and no refusal shows a made-up ref any
  more.
- **Lines worth taking as they were meant**, from the 33 runs of that
  measurement: `press tab` for `key tab` five times, and `wait 1` for
  a pause twice, which waited for the text "1". A `press` with a bare
  key name now presses the element labelled exactly that when there is
  one, and sends the key when there isn't; `press "tab"` in quotes is
  always the element. A `wait` with a bare number is a plain `wait`.
  A line `do` inside `do`'s lines, twice, stays refused.
- **`look` with no app** listed each app's window titles, up to 85
  characters each and often personal, at the head of every session. It
  gives names and a count now, as the other profile's `apps` does, and
  `look` of an app with several windows names the others, cut short, so
  one can be asked for.
- **An app running with no window**, as TextEdit is with its window
  closed. `look` says it has no windows, and `launch` answered
  `= already running` and opened none, because the helper's launch
  returns as soon as the app runs. The line now answers `= already
  running, with no window; a menu command may open one, like menu File
  > New`, which the Mac confirmed opens TextEdit's window through the
  session. The cure is in the helper's launch and goes with step 9,
  which changes that code on the Mac: `open -g -a` does give such an
  app a window, and the care it needs is a menu bar app, running with
  no windows by design, which must not start costing a wait for a
  window that never comes. With it goes the reply of an action that
  opens an app's first window: the helper compares the window with
  itself, there was none, and it says "no change seen in the window".
- **"Run `otto apps` to see what's running"** in the failure for an
  app that isn't running names a command a model in a session doesn't
  have; live wording drops it.

At fc97a9e, the head that merged, with those changes in:[^step7-mac]

- 766 unit tests pass and the flows pass, iOS first time.
- The fixture task through `--slim` with the prompt as the server
  gives it, six runs: no `do` with a letter the listing doesn't have,
  6 of 6 right, in 6.0 to 7.6 s where it took 9.3 to 10.0 s with the
  example in the prompt. Five of the six runs were two calls: a
  `look`, and one `do` with the reads in it. That is as fast as
  `otto live` itself on this model (5.7 to 7.9 s the same hour).
- In one run `look` with no app is 9 lines and 180
  characters, where it was 554 with titles; `look` of an app with two
  windows names the other, cut to 30 characters, and that cut title
  given as `window` finds it.
- `press tab` sends the key: typing `a`, `press tab`, `b`, `press
  Tab`, `c` into a TextEdit document leaves "a⇥b⇥c". `wait 1`, `wait
  2s` and `wait 500ms` answer `= settled`.
- The picture tasks through `--slim`: the green square 3 of 3 in 12 to
  13 s, 4 to 6 points from its middle; the word in Preview 3 of 3.


# Step 8: the guide and the example loop

`docs/live.md` was the user's guide and
`docs/examples/live_host.py` the example it linked to, until 3.0 replaced both
([the guide now](../../docs/any-model.md)): one Python file
on the standard library, for any endpoint that speaks the OpenAI chat
API. The guide says what the measurements taught and no more:

- One `otto live` for the whole task; starting one per command gives
  the speed back.
- The model is stopped at the first newline, so it sees a reply before
  it writes the next line. A model allowed several lines wrote its
  answer beside commands whose replies it hadn't seen (step 2), and
  taking the first line that is a command still paid when it wrote
  only the sentence (the Mac's narration runs).
- `~` lines read before a reply belong to the command before and go to
  the model too.
- How to finish is the host's own sentence in the prompt, `done
  <answer>` in the example: Otto has no line for it.
- For picture tasks: the picture attached to the next turn, `--inline-
  pictures` for a host that would only read the file to encode it, a
  larger `--picture-size` for small targets, and the model's thinking
  turned on where it talks before its commands.
- `otto mcp --slim` for a host that can't be given a loop.
- What doesn't change: pairing, policy, stop, the journal; the live
  notice.

CI compiles the example so that it can't rot unseen. The guide calls
both commands experimental and says they don't show in `--help` yet;
what the release calls them is the owner's to decide.

# Step 9: App Nap off for the apps Otto launches

macOS slows an app whose windows are all covered, and an agent's app
usually is: the Mac measured a covered native app answering about half
as fast from some 35 s after its launch (step 1). The owner's decision
is that Otto turns that off for the apps it launches. Linux has nothing
like it and nothing changes there.

## What launch does now

- Every way Otto starts an app on the Mac goes through one function:
  `otto launch`, the MCP `launch` tool, the slim profile's `launch`
  line, a flow's `launch:` step and `build --run`, Catalyst builds
  among them.[^step9-mac-views]
- That function already gives Chromium, Electron and CEF apps
  `--disable-backgrounding-occluded-windows`, unless the caller passes
  `allow_idle_when_covered`. A native app now gets the same care in
  its own form: the launch argument `-NSAppSleepDisabled YES`, which an
  app built on Cocoa reads as a setting for this run only. Nothing is
  written to the app's saved preferences.
- The pair goes first on the command line, before the caller's own
  arguments: a Cocoa app gives an argument that starts with a dash the
  next one as its value, so after a caller's `--menu-extra` the pair
  was split, `YES` was left as a file to open, and the app showed no
  window. CI's macOS flows caught that on the first build, and the Mac
  showed the cause by hand. The appearance, language and locale
  presets had the same fault in every release so far and move in front
  of the caller's arguments with the pair: a fix to released
  behaviour, for the release notes.
- The same option leaves it off, and so does naming the argument
  oneself. The option's words widen from Chromium and Electron apps to
  every app, and say how long it lasts: an argument holds until the
  app quits, so an app Otto started keeps App Nap off for as long as
  it's left open, on battery too.

## Which apps get the argument

An app that doesn't read its arguments as settings may take the bare
word YES for a file or an address to open: Firefox and the JetBrains
IDEs do. Of about 120 Mac apps looked at, four in five load AppKit,
SwiftUI, UIKit or Cocoa directly from their main executable; the rest
are Chromium, Electron or CEF, or load none of those directly, the
chokers among them.[^step9-mac-views] So the argument goes to an app
when:

- its bundle ID starts with `com.apple.` (Safari loads AppKit through
  a framework of its own), or
- its main executable names one of those four frameworks among the
  libraries it loads. Otto reads the first 512 KB of the file and
  looks for the frameworks' paths; the list of libraries sits at the
  front of each slice of the file.

A launcher for another runtime can load Cocoa itself and hand its
arguments on to a program that doesn't expect them: a Java app's stub
is one. Nothing quits then, so the net below wouldn't catch it. So an
app gets no argument, whatever it loads, when its bundle holds
`Java`, `runtime`, `jre`, `jbr` or `jdk` directly in `Contents`, a
`.jre` or `.jdk` under `Contents/PlugIns`, or a `Qt*.framework`,
`Python.framework` or `MSWebView2.framework` under
`Contents/Frameworks`. This part is from knowing how such apps are
built more than from runs.[^step9-mac-views]

The rule was run as a script over the same apps, beside `otool -L`,
before any of it was built:[^step9-mac-rule]

- The byte search and `otool` agree on every app that has an
  executable: nothing matched that shouldn't, and nothing was missed.
- Apple's apps get the argument, a few of them by their bundle ID
  alone; most other native apps get it for naming Cocoa; apps with an
  engine keep their own switch; an app that names none of the four
  frameworks is started as before, as Chrome's app shims are.
- Two kinds of app were on the wrong side, and the list above grew by
  them: a Java app whose runtime is `Contents/jre` and whose small
  launcher names Cocoa, and a native shell around
  `MSWebView2.framework`, which is Edge's engine and one the engine test
  doesn't know.
- A third kind is worth knowing: a native launcher with flags of its
  own, which gets the argument. If it refuses it the net catches it.

Everything else is started as before: a script as the main executable
names no framework, and an iPhone or iPad app has no `Contents/MacOS`.

One kind of app hides what it loads: Xcode's Debug builds keep the
app's code in `<Name>.debug.dylib` beside a 40 KB main executable that
loads only that library and the system's. Read by its executable alone
such an app names none of the four frameworks, so every app that
`build --run` starts got no argument on the first build of this step.
Otto reads the start of that library too, when there is one, and the
app counts as naming Cocoa if either file does.[^step9-mac]

## The net under it

The test still lets through an app that loads AppKit and parses its
own arguments strictly, which may quit on an option it doesn't know.
So when an app that was given the argument is gone again before it has
shown a window, within about 2 s, Otto starts it once more without,
says so in a notice, and gives that app no argument again while the
helper runs.

- "Gone" is any of three things for the first start: the system
  reports that it couldn't be launched, its process is already over
  when the launch returns, or it quits within the watch. A parser that
  refuses an option does so in milliseconds, so the first two are the
  likely ones.
- The second start is watched the same way, and the argument is held
  to blame only if that one stays up. If it is gone too, the argument
  wasn't the cause: nothing is said of it, nothing is remembered, and
  the launch ends as it would have before this step, with no third
  start. The Mac session caught this by reading the code before it
  could build it: as first written, an app that crashes at start for
  its own reasons, the usual thing under `build --run`, was blamed on
  the argument and remembered.

- Not when a new copy was asked for: an app that allows one copy
  quits at once by design.
- If the second start is gone too, the failure is today's and says
  nothing of the argument, which wasn't the cause.
- Its known cost: an app under `build --run` that crashes as it starts
  is started twice, and its developer may see two crash reports.
- A launcher that starts the real app as another process and then
  quits looks the same as an app that refused the argument, and as
  first built it was started a second time: the Mac's test launcher
  brought its real app up twice on every launch, where 2.3.0 brings up
  one. What tells them apart is what they leave behind: a parser that
  refuses, or a crasher, leaves nothing, and a launcher leaves an app
  running that wasn't before. So the apps running are noted before the
  first start, and when that start is gone and a new app is there, it
  handed on: it isn't started again and the launch goes on as it did
  before this step. The check errs the safe way: an unrelated app that
  happens to start in those two seconds costs a refusing app its
  second start, never anyone a second copy.
- The watch that makes this possible costs a fresh launch nothing: it
  ends when the app shows its first window, which `launch` waits for
  anyway, and its time comes out of that wait.

## Step 9 measured on the Mac

On mains, three apps started by `otto launch` and put behind another
app's window, a usual press and a live press on each every 4 s for
85 s. The medians of the first 25 s after launch, then of everything
after 45 s, two runs each way in turn:[^step9-mac]

| App | | Without the argument | With it |
|---|---|---|---|
| Mac fixture | usual | 571 → 852 and 554 → 793 ms | 576 → 597 and 566 → 592 |
| | live reply | 201 → 414 and 203 → 360 | 202 → 202 and 203 → 204 |
| | live done | 419 → 822 and 420 → 755 | 429 → 429 and 418 → 429 |
| Calculator | usual | 527 → 711 and 543 → 677 | 532 → 548 and 549 → 549 |
| | live reply | 180 → 294 and 181 → 273 | 174 → 185 and 177 → 182 |
| | live done | 407 → 613 and 396 → 570 | 398 → 413 and 403 → 411 |
| Catalyst fixture | usual | 527 → 538 and 516 → 525 | the same |

- A covered native app's live reply doubles within 45 s of its launch
  without the argument and stays where it began with it. A Catalyst
  app doesn't nap.
- On battery at 10% the same morning the nap didn't show at all; on
  mains it showed every time. Timings taken on a low battery say
  nothing about it.
- The launches came out as designed, read off each process with `ps`:
  Apple's apps, a third-party AppKit one and apps `build --run` starts
  get the pair; a script, a bundle with `Contents/jre` and one with
  `MSWebView2.framework` get none and start as before; Chrome keeps
  its two switches; the option and a caller's own `-NSAppSleepDisabled
  NO` leave it off. A lone flag with `--appearance dark` gives a dark
  window where it used to give none.
- The net: an app that exits at once on any argument was started with
  the pair and again without, showed its window, carried the notice,
  in 1.0 s in all, and the next launch started it once, without. An
  app that dies 0.3 s into every start was started twice, with no
  notice and nothing remembered, in 5.4 s for a 4 s timeout where
  2.3.0 takes 4.3 s and starts it once. A freshly started menu bar
  app with a 3 s timeout took 3.2 s, as before: the watch costs it
  nothing.
- With the launcher check in, at 22fc9bb: the test launcher brought up
  one copy of its real app and the launch answered as 2.3.0's does;
  the refusing app and the crashing one behaved as before the check.
  In one launch of five the crashing app was started once only,
  something having counted as handed on that the Mac couldn't name:
  the safe side of the check, seen once.
- `openWindow` through the slim profile: TextEdit with no window
  answered `= already running; opened window "Untitled"` in 195 ms and
  the app in front stayed in front; hidden apps stayed hidden with
  nothing opened; a running menu bar app answered at once; and `otto
  launch TextEdit` on the windowless app opened nothing, as before. A
  window on another desktop wasn't tried: the Mac had one desktop.

## A running app with no window

`launch` returns as soon as it finds the app running, so TextEdit
with its last window closed stayed windowless and a model behind the
slim profile had nowhere to go (step 7). The cure is to ask the system
to open the app again, which is what makes such an app show a window.

- It is asked for, not the rule: `launch` takes `openWindow`, and only
  the slim profile's `launch` line sets it. `launch` of a running app
  has never changed anything on screen, models write it as a harmless
  first step (the Mac's did, unasked, in 3 of about 20 slim runs), and
  for Mail, Messages or Finder with every window closed the cure opens
  the user's main window behind what they're doing. Behind the slim
  profile that is what the model needs to do anything at all; for
  `otto launch` and the full MCP tool it would be a change to what
  they have always done, which is the owner's to decide with the
  release. Until then the parameter isn't offered on the CLI or the
  full tool.
- "No window" means none anywhere: none in accessibility's list, none
  on a desktop that isn't showing, and the app not hidden. A hidden
  app has its windows, and opening it again would unhide it; a window
  on another desktop would get a second beside it, or the desktop
  would switch. Minimized windows are in accessibility's list and
  count.[^step9-mac-views]
- Only an ordinary app is opened again. A menu bar app, whose kind the
  system knows, is returned at once as before, so it doesn't start
  costing a wait for a window that will never come.
- The window is waited for up to 2 s, and the app is opened in the
  background unless `activate` was asked for.
- The slim profile's `launch` line then answers `= already running;
  opened window "Untitled"`.

## Not in it

- Device Hub, which the helper starts itself for simulator screens:
  it's Apple's and could take the argument, but nothing has measured
  whether it naps.
- The reply of an action that opens an app's first window, which says
  "no change seen in the window" because there was no window to
  compare with. With `launch` opening one, the case is rarer still.

[^owner]: The owner's decisions on otto live
[^mac-runs]: Model runs on the Mac
[^pc-runs]: Model runs on the PC
[^batch-runs]: Several commands in one turn, on the Mac
[^step2-linux]: Step 2 measured on Linux
[^finder-facts]: How Finder's list, selection and rename editor look to accessibility
[^step2-mac]: Step 2 measured on the Mac
[^step3-linux]: Step 3 measured on Linux
[^step3-mac]: Step 3 measured on the Mac
[^step4-mac]: Step 4 seen on the Mac
[^pointer-use]: What agents used the pointer for on the Mac
[^step5-linux]: Step 5 measured on Linux
[^step5-mac]: Step 5 measured on the Mac
[^step9-mac]: Step 9 measured on the Mac
[^step9-mac-rule]: The App Nap rule against a sample of Mac apps
[^step9-mac-views]: Where apps are started on the Mac and which take the argument
[^step7-mac]: Step 7 measured on the Mac
[^step7-linux]: Step 7 measured on Linux
[^step6-linux]: Step 6 measured on Linux
[^step6-mac-sketch]: What a picture shows and when, measured on the Mac
[^step6-mac]: Step 6 measured on the Mac
[^step1-linux]: Step 1 measured on Linux
[^step1-mac]: Step 1 measured on the Mac
