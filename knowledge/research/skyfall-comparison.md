---
type: Analysis
title: "Skyfall compared with Otto: what to take for speed"
description: Skyfall, a Mac agent with its own local model, waits on the app's accessibility notifications after acting and keeps its tree read fresh with an observer, where Otto waited on a clock and read the tree again; the comparison lists seven changes worth making, the platform APIs each tool uses and what to measure, and records the first change, a settle paced by the app's own events, which cut the time Linux actions take by almost a quarter.
tags: [performance, comparison, accessibility, settle, observer, at-spi, measurement]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-22T05:20:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-22T05:20:00Z }
stale_after: 2027-06-22T00:00:00Z
sources:
  - id: skyfall
    resource: https://github.com/PycKamil/skyfall/tree/417cd846a8880687a10ee5fada1620c9d1e5f7fe
    title: Skyfall's source at commit 417cd84 (21 December 2026), all of it read
    author: PycKamil
  - id: e2e
    resource: https://github.com/PycKamil/skyfall/blob/417cd846a8880687a10ee5fada1620c9d1e5f7fe/bench/voice/E2E.md
    title: Skyfall's latency log, round by round
    author: PycKamil
  - id: run
    resource: "`flows/fixture` under `HEADLESS_DESKTOP_COMPOSITOR=sway scripts/headless-desktop.sh`, before and after the change, on Ubuntu 26.04 with GTK 4.22 and Sway 1.11, 2026-12-22"
    title: Fixture flow timings on Linux
    author: claude-code/claude-fable-5-2
---

# What Skyfall is

A menu bar app for macOS 27, about 36,000 lines of Swift, that takes a typed
or spoken request, reads the front app's accessibility tree, and picks the
next action with fixed rules first and an on-device Gemma model second. In
live mode it performs the action, waits for the screen to settle, and plans
the next step.[^skyfall] It is one process with no agent outside it, so it
pays for no socket, no pairing and no model turn between steps. Most of its
speed comes from things Otto can't use: answering by rule without a model,
reusing the model's prefix, and acting on partial speech.

# What each has

| | Skyfall | Otto |
|---|---|---|
| Who decides | Itself: rules, then a local model | The calling agent |
| Reading | The front app's focused window, at most 400 labelled elements in 400 ms | Any window, 2,000 nodes and more in 3 s, the whole hierarchy |
| Reuse of a read | Kept per app; an AX observer marks it stale | Every call reads again; only refs last |
| Settling after an action | 80 ms without an AX notification | A fixed cadence of whole reads (see below) |
| Acting | AX press or text insert, else real `CGEvent` | AX, then background events, then real input, with turns and claims |
| Pictures | `screencapture` and `sips` as child processes | ScreenCaptureKit, Vision for text |
| Targets | The Mac's front app | Mac, Chromium and Electron, iOS Simulator, Android, Linux |
| Timing | Twelve stage timings in every decision, bench commands, a log per round | One total per request in the journal, a snapshot's time, a settle's time |

# Where Otto's time went

Read from the code as of 2.2.0, not measured on a Mac:

- **Mac**: `Settle.finish` slept 120 ms, listed the app's windows and read
  the window's tree again, until two reads matched and 250 ms had passed.
  With the read before the action that is at least three whole reads an
  action. When the tree showed no change it then pictured the window every
  150 ms for 0.5 s, so a key press that changed nothing cost about 0.75 s
  besides the reads.
- **Linux**: every action slept 300 ms, then read once. Measured, an action
  took 318 ms of which the reads were 10 to 18 ms.[^run]

Skyfall instead counts the app's AX notifications from an `AXObserver`,
looks at the count every 8 ms, and calls the screen settled after 80 ms
without one, or 600 ms after the first for apps that never go quiet, or
1.5 s when none arrive.[^skyfall]

# Changes worth making, in order

1. **Pace the settle by the app's own change events.** Keep the read and
   the diff, which make the list of changes, and let events say when to
   read. Done on Linux; see the last section. The Mac is next.
2. **Have `wait` sleep on the same events** instead of resolving the app
   and reading up to 8,000 nodes every 200 ms.
3. **Reuse a read while nothing changed.** `act` with a selector reads the
   window twice before acting. Skyfall's rules for a kept read are sound: one
   per app, stale on any notification, stale when one arrived during the
   read, two seconds at most when the app is idle. Its log has a 37 ms read
   answered from the kept one in 29 of 30 calls.[^e2e]
4. **Set the AX messaging timeout on the system-wide element.** Skyfall sets
   0.25 s there once. Otto sets one on the app or target element only, which
   by Apple's header doesn't cover the children a read reaches, so a hung
   app can hold one call for the system's default, past the reader's time
   limit. Not tested on a Mac.
5. **Don't fetch `SCShareableContent` for every picture**, as the pixel
   watch does every 150 ms; keep the window's filter for one settle. Keep
   recognized text by the picture's hash, as Skyfall keeps its vision
   answers, since `wait` with text recognition reads identical frames again.
6. **Time a CLI command from a fresh process**, as Skyfall times its first
   request, then trim it: each command opens a connection, says hello, and
   has the helper identify it by walking up to 32 parent processes with
   code-signing lookups.
7. **Find a stale ref's element again before failing**: the same element,
   else the same role and label within 20 points, else the only element
   with that role and label, and stop when several fit. A "take a new
   snapshot" error costs the agent a turn.

The read itself offers nothing: both read an element's attributes in one
call, and Otto's two calls per node match Skyfall's two or three.

# Platform APIs

| Purpose | Skyfall | Otto on the Mac |
|---|---|---|
| Attributes | `AXUIElementCopyMultipleAttributeValues` (10), the role first | The same call (15), then `AXUIElementCopyActionNames` |
| Timeout | `AXUIElementSetMessagingTimeout` on the system-wide element, 0.25 s | The same call on the app or target element, 0.5 to 2 s |
| Change signal | `AXObserverCreate`, 14 notifications, `AXLoaded` for pages | None before this change |
| Windows | `AXFocusedWindow`, `CGWindowListCopyWindowInfo` | Also `_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`, `SLSCopySpacesForWindows` |
| AX actions | `AXPress`, setting `AXSelectedText` or `AXValue`, `AXUIElementCopyElementAtPosition` | Every action; `AXManualAccessibility` and `AXEnhancedUserInterface` for Chromium |
| Real input | `CGEvent` at `.cghidEventTap` from a private source, marked in `eventSourceUserData` | `CGEvent` at `.cghidEventTap`, `postToPid`, `SLEventPostToPid`, `SLPSPostEventRecordTo` |
| The user's input | A listen-only `CGEvent.tapCreate` | `CGEventSource.secondsSinceLastEventType`, Carbon's `RegisterEventHotKey` |
| Keyboard layout | `TISCopyCurrentKeyboardLayoutInputSource`, `UCKeyTranslate` | The same |
| Pictures | `/usr/sbin/screencapture`, `/usr/bin/sips`, the first frame of an `SCStream` | `SCShareableContent`, `SCScreenshotManager`, `SLSHWCaptureWindowList`, `VNRecognizeTextRequest` |
| Clocks | `DispatchTime` uptime, `mach_absolute_time` | `Date()`, which can jump |
| Model and voice | LiteRT-LM and sherpa-onnx through `dlopen`, `SpeechAnalyzer`, `AVAudioEngine` | None |

On Linux Otto's change signal is the AT-SPI events an app sends on the
accessibility bus, which Skyfall has no counterpart for.

# What to measure

The journal holds one total per request, a snapshot says how long it took
and how many nodes it read, and an action says how long it settled.
Missing are the parts and the spread:

- **Stages of a request**: connect and identify, resolve the app and
  window, ready a hidden tree, read, shape, act, settle, picture, encode,
  recognize text, write the journal. Skyfall found a wait of two seconds
  only because its stages didn't add up to the total.[^e2e]
- **The read**: nodes, milliseconds per node by app, and how often the time
  limit cut it short.
- **The settle**: time to the first change, time from the last change to
  the reply, reads per action, whether pixels were watched.
- **Cold and warm**: a CLI command from a fresh process against a call on
  the MCP server's open connection.
- **Per method and app**: the median and the 95th percentile, from the
  journal.
- **Size**: characters in a snapshot, shown against read.
- **What costs an agent turns**: snapshots per action, stale-ref errors,
  background clicks that couldn't be confirmed, waits for a turn with the
  mouse.
- **The helper at rest**: CPU and memory, now that it listens for events.

Skyfall's habits around its numbers carry over: a bench command on fixture
trees with 30 warm runs and 5 from fresh processes, a check that each run
did the right thing, one result file per round stamped with the machine,
and the budget written down before the change.[^e2e] It runs no benchmark
in CI.

# What doesn't carry over

Its rules, model reuse and speech tricks need the model inside. Its limits
on a read (400 elements, 400 ms) would break Otto's promise of the whole
tree. Its pictures are slower than Otto's. Its own log calls the observer
cache untested on a busy screen, and an app that posts nothing costs it the
full 1.5 s a step.[^e2e]

# The first change: a settle paced by the app's events

`SettlePacer` in `HarnessCore` holds the rule for both platforms. From a
count of the app's changes taken just before the action, it waits until
they have paused for `quiet`, or have gone on for `busy` since the first
one, or none came within `silent`; then the caller reads the window once,
and once more if changes arrived during that read. Three choices differ
from Skyfall's:

- Quiet is never counted from before the action ended, because an earlier
  step of the same action (bringing the window forward) also causes
  changes, and reading 80 ms after those would miss the effect.
- The limit for an app that never goes quiet runs from its first change,
  not from the action, and is 300 ms, so an app that changes all the time
  (a progress bar, a clock) costs what it did before, not more.
- A read that shows no change isn't trusted before the old fixed wait is
  up; the window is read again then. An app can report events before its
  tree shows the effect: on the Mac a pop-up menu closed with Escape was
  still in the tree 120 ms after its notifications paused, and the first
  version reported no change where the old loop reported the menu gone. So
  the wait is only shorter when the read shows what changed.

On Linux the count comes from AT-SPI events (`ATSPIChanges`), with 50 ms of
quiet and 300 ms of silence, the old fixed wait. The fixture flows on Sway,
before and after:[^run]

| Step | Before | After |
|---|---:|---:|
| `set-value` on a field | 318 ms | 68 ms |
| `press` on a switch | 320 ms | 178 ms |
| `press` on a button | 318 ms | 321 ms |
| A context menu's item | 321 ms | 91 ms |
| A real click | 427 ms | 174 ms |
| A real click that changes no element | 426 ms | 426 ms |
| Real `scroll`, and `focus` by a click | 427 ms | 178 ms |
| Real `type` | 679 ms | 424 ms |
| A real `key` that changes no element | 679 ms | 677 ms |
| `paste` | 984 ms | 728 ms |
| `menu-select` two levels deep | 947 ms | 695 ms |
| All 30 action steps | 15.6 s | 12.1 s |

A button pressed through accessibility gains nothing because GTK itself
waits 250 ms before it clicks (see
[platform quirks](/research/implementation-notes.md)); the old wait covered
that by 50 ms, and the new one reads 50 ms after the click's own events,
whenever they come. Over 24 actions (a menu opened and closed with
Escape, a sheet, a switch, a key) the changes reported were the same as
the old code's. Real-input steps under KWin time out on the test machine
with and without the change, so KWin wasn't compared.

[^skyfall]: Skyfall's source, read in full
[^e2e]: Skyfall's latency log
[^run]: Fixture flow timings on Linux
