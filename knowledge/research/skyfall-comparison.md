---
type: Analysis
title: "Skyfall compared with Otto: what to take for speed"
description: Skyfall, a Mac agent with its own local model, waits on the app's accessibility notifications after acting and keeps its tree read fresh with an observer, where Otto waited on a clock and read the tree again; the comparison lists seven changes worth making, the platform APIs each tool uses and what to measure, and records the first change, an opt-in `quick` wait paced by the app's own events, which takes a fifth off Linux actions and halves a Mac press but misses a change that lands late, which is why it isn't the default; the third, one read of the window for a Mac action given a selector where there were two, which saves a picture's read (13 to 220 ms by app) and reports the same changes; and the fifth, pictures of a Mac window that share one lookup of it and text read once per picture, which halve a look and cut a still window's `wait --ocr` CPU by more than half.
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
    resource: "`flows/fixture` under `HEADLESS_DESKTOP_COMPOSITOR=sway scripts/headless-desktop.sh`, on 2.2.0, by default and with `quick: true`, on Ubuntu 26.04 with GTK 4.22 and Sway 1.11, 2026-12-22"
    title: Fixture flow timings on Linux
    author: claude-code/claude-fable-5-2
  - id: late
    resource: "A throwaway GTK 4 app (Python) whose buttons change one label at once and another after 0 to 300 ms, pressed and clicked four times each by default and with `--quick`, in the same headless Sway desktop, 2026-12-22"
    title: Late second changes on Linux
    author: claude-code/claude-fable-5-2
  - id: mac
    resource: "The Mac session on the development Mac (M3 Pro), macOS 27.2, Swift 6.4.4, 2026-12-22: `flows/fixture` and `flows/apps` twice on each commit, change lists compared with 2.2.0's, a throwaway Chrome page and a throwaway SwiftUI app whose buttons change a text again after a set delay"
    title: Checks on the Mac
    author: claude-code (the Mac session)
  - id: read
    resource: "The Mac session on the development Mac (M3 Pro), macOS 27.2, Swift 6.4.4, 2026-12-22: `perf/shared-read` at 1512d92 and 61297c9 against `main` at 4cb560d, each installed as the dev helper; `spike sharedread` five or ten rounds per window on the fixture, Calculator, Finder (a sandbox folder of 70 files in list view, at the top and the middle of the list, with and without a pause between rounds) and a long local page in Chrome; five presses by selector and by ref, alternating, on the fixture and Calculator; `flows/fixture` and `flows/apps` twice on each; nine fixture actions' change lists and twelve Finder selections compared"
    title: One read for an action given a selector, on the Mac
    author: claude-code (the Mac session)
  - id: pictures
    resource: "The Mac session on the same Mac (M3 Pro, display scale 2), macOS 27.2, 2026-12-22: `otto-dev spike picture-timing` on the fixture and a TextEdit window, 10 to 25 timed runs a side of `key tab` and `wait --ocr` on the fixture, on 4cb560d and on perf/picture-reuse, JSON compared, and the Mac, Catalyst, fixture, app and iOS flows"
    title: Picture reuse measured on the Mac
    author: claude-code (the Mac session)
---

# What Skyfall is

A menu bar app for macOS 27, about 36,000 lines of Swift, that takes a typed
or spoken request, reads the front app's accessibility tree, and picks the
next action with fixed rules first and an on-device Gemma model second. In
live mode it performs the action, waits for the screen to settle, and plans
the next step.[^skyfall] It is one process with no agent outside it, so it
pays for no socket, no pairing and no model turn between steps. Most of its
speed comes from things Otto can't use: answering by rule without a model,
reusing the model's prefix, and acting on partial speech. (Since 26 December 2026 the plan takes two of these up: see
[Otto for people](/plan/otto-for-people.md).)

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
   read. Done as `quick`, an option the caller asks for; see the section
   on the first change for why it can't be the default.
2. **Have `wait` sleep on the same events** instead of resolving the app
   and reading up to 8,000 nodes every 200 ms.
3. **Reuse a read while nothing changed.** `act` with a selector read the
   window twice before acting. Sharing one read within a call is done; see
   the section on the third change. Keeping a read across calls, as
   Skyfall does (one per app, stale on any notification, stale when one
   arrived during the read, two seconds at most when the app is idle; its
   log has a 37 ms read answered from the kept one in 29 of 30
   calls[^e2e]), was dropped: the checks for `quick` showed that an app's
   change events don't say what its tree holds, so a kept read could be
   stale with no event to say so.
4. **Set the AX messaging timeout on the system-wide element.** Skyfall sets
   0.25 s there once. Otto sets one on the app or target element only, which
   by Apple's header doesn't cover the children a read reaches, so a hung
   app can hold one call for the system's default, past the reader's time
   limit. Not tested on a Mac.
5. **Don't fetch `SCShareableContent` for every picture**, as the pixel
   watch does every 150 ms; keep the window's filter for one settle. Keep
   recognized text by the picture's hash, as Skyfall keeps its vision
   answers, since `wait` with text recognition reads identical frames again.
   Done; see the last section.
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

# The first change: `quick`, a wait paced by the app's events

`--quick` (`quick` on the MCP tools and in flows) makes an action wait only
until the app's own change events pause. Without it nothing listens to the
app and the wait is 2.2.0's, to the millisecond: the first version made the
shorter wait the default, and the Mac checks below showed what that lost.

`SettlePacer` in `HarnessCore` holds the rule for both platforms. From a
count of the app's changes taken just before the action, it waits until
they have paused for `quiet`, or have gone on for `busy` since the first
one, or none came within `silent`; then the caller reads the window once,
and once more if changes arrived during that read. The count comes from an
`AXObserver` on a thread of its own on the Mac (`AXChanges`, 120 ms of
quiet) and from AT-SPI events on Linux (`ATSPIChanges`, 50 ms). Where it
differs from Skyfall's wait:

- Quiet is never counted from before the action ended, because an earlier
  step of the same action (bringing the window forward) also causes
  changes, and reading right after those would miss the effect.
- The limit for an app that never goes quiet runs from its first change,
  not from the action, and is 300 ms, so an app that changes all the time
  (a progress bar, a clock) costs what it did before, not more.
- The early read ends the wait only when it shows the action's effect:
  something other than focus moving, in a window with no web content, and
  not just a tooltip. Otherwise the usual wait runs from that read (the
  Mac's loop, or Linux's read at 300 ms). Each of those was a wrong report
  first:[^mac] a pop-up menu closed with Escape was still in the tree
  120 ms after its notifications paused, so the read showed nothing and
  the menu wasn't reported gone; and in Chrome a press moves focus to the
  button at once while the page's own change reaches the tree later, so
  the read showed the focus and missed the text 3 to 5 times in 5.

What `quick` still gives up is reach. In a SwiftUI app whose button
changes one label at once and another after a delay, the default wait
reported the second label 4 times in 4 up to 250 ms; `quick` did at
100 ms, about half the time at 150 ms (4 in 4 on one build, 2 in 4 on the
next), where the label's own notification has to come during the read, and
never from 200 ms.[^mac] A button that shows a spinner and then a
result, or a field checked a moment after typing, has that shape. No
signal says a change is still to come, so a caller that needs the whole
list keeps the default, and one that checks for itself (a flow's `expect`
waits for what it names) can ask for `quick`.

Linux has the same gap, and a wider one, since its quiet is 50 ms. In a
GTK app of the same shape a real click reported the second label 4 times
in 4 at every delay up to 300 ms by default, in about 302 ms; with `quick`
it did at 0 and 50 ms and never from 100 ms on, in about 62 ms.[^late] So
`quick` can't be the default there either. A press through accessibility
is another matter: GTK clicks 250 ms late, so the default's read at 300 ms
reaches only 50 ms past the first change (the second label 3 times in 4 at
50 ms, never from 100 ms), and `quick` did as well or better at the same
speed. That short reach is 2.2.0's, not this change's.

On the Mac only element actions use it so far; pointer actions and
`menu-select` take the option and wait as usual. A press on the fixture
settled in 179 to 198 ms with it and 375 to 404 ms without, and the action
steps of `flows/fixture` and `flows/apps` took 29.0 s with it against 32.7
and 33.0 s without. On 2.2.0's Mac code the same steps took 32.1 and
32.5 s, and the changes reported by default matched 2.2.0's in every
comparison, the late labels included, so the default costs nothing that
two runs a side can show.[^mac] The fixture flows on Linux, on Sway:[^run]

| Step | 2.2.0 | Default | `quick` |
|---|---:|---:|---:|
| `set-value` on a field | 318 ms | 319 ms | 68 ms |
| `press` on a switch | 320 ms | 319 ms | 180 ms |
| `press` on a button | 318 ms | 318 ms | 320 ms |
| A context menu's item | 321 ms | 322 ms | 86 ms |
| A real click | 427 ms | 428 ms | 176 ms |
| A real click that changes no element | 426 ms | 426 ms | 426 ms |
| Real `scroll` | 427 ms | 429 ms | 178 ms |
| `focus` by a click, which only moves focus | 426 ms | 428 ms | 428 ms |
| Real `type` | 679 ms | 679 ms | 430 ms |
| A real `key` that changes no element | 679 ms | 680 ms | 680 ms |
| `paste` | 984 ms | 979 ms | 731 ms |
| `menu-select` two levels deep | 947 ms | 949 ms | 697 ms |
| All 30 action steps | 15.6 s | 15.6 s | 12.4 s |

A button pressed through accessibility gains nothing because GTK itself
waits 250 ms before it clicks (see
[platform quirks](/research/implementation-notes.md)). Over 24 actions (a
menu opened and closed with Escape, a sheet, a switch, a key) the changes
`quick` reported on Linux were the same as 2.2.0's. Real-input steps under
KWin time out on the test machine with and without the change, so KWin
wasn't compared.

Two things would make this safer to use. Flows can't check an action's
list of changes, so no flow caught either wrong report; and the fixture
has no control whose effect comes late, so the Mac checks used a throwaway
app.

# The third change: one read for an action given a selector

On the Mac an action given a selector read the window twice before it
acted: once for the "before" picture it diffs against (`Settle.Capture`:
3,000 elements, 60 deep, 1.5 s, rows out of view left out) and once to
find the element (`ElementResolver.search`: 8,000, 80 deep, 5 s, rows out
of view read last), back to back, with nothing acting on the app between
them. A snapshot of a built-in app took 29 to 393 ms in the
[M1 run](/research/m1-acceptance.md). Now the window is read once, within
the search's limits, and `RawNode.narrowed(to:)` in `HarnessCore` cuts the
picture's tree from that read. For it `AXReader` marks the rows it put off
(`putOff`), how many each table put off (`rowsPutOff`), and the seconds
spent reading each element itself (`readSeconds`).

The cut has to hold what the picture's own read would have, element for
element, since later pictures, read the usual way, are diffed against it:
an element the cut kept and a later read didn't would be reported
removed. So it walks the elements in the order the narrower read takes
them (the wider read puts off rows out of view until the rest is read, so
that order is the same), and counts its limits over the elements it keeps:

- Rows put off are left out, and the table counts them out of view, as the
  narrower read does. Rows the wider read had no time for aren't unread for
  the picture, which never reads them; otherwise the "changed out of view"
  notice, which needs a picture read whole, would be lost.
- Elements at depth 60 keep no children and count them unread.
- The 3,000 elements and the 1.5 s are counted over the elements kept, the
  time from each element's own reading, so elements deeper than 60 don't
  use up the picture's budget. Where it runs out, the rest is unread,
  except a window's close, minimize, zoom and full screen buttons, which
  the reader always keeps; the cut knows them by subrole.
- Where the wider read stopped before the narrower one would have, the
  cut stops there too. That takes more than 5,000 elements, or 3.5 s,
  deeper than 60.

Whether the window holds a web page comes from the cut tree, and its
windows, tooltips among them, from the window list, as before. The picture
is still shaped before the search, so refs are handed out in the same
order. Where `act` retakes its picture after waiting its turn for the real
mouse and keyboard, it reads the window again, since it may have changed
meanwhile.

Of the other callers, only the pointer actions' target reads twice the same
way, and shares the read now. A drag's destination doesn't: placing the
target may scroll it into view through accessibility. `menu-select` reads
the window only for its picture, and finds the item through the menu bar.
`wait` reads once per pass and takes no picture. `read` with a selector
reads the element a second time with a longer value limit than a search
keeps. A simulator's search waits for its screen and pages through it,
after the picture. Linux always read once for both.

What it saves is one picture's read per action by selector, timed on the
development Mac by a hidden spike (`spike sharedread`) that reads a window
both ways and cuts one from the other:[^read] about 24 ms on the fixture, 13
ms in Calculator, 75 to 93 ms in a Finder list of 70 files and 220 ms on a
long page in Chrome (2,441 elements). Where no rows are put off the search's
read costs what the picture's did; in the Finder list it took 0.5 to 0.85 s,
since it reads the rows out of view, and the picture's own read was saved on
top. Cutting takes 0.1 to 3 ms. No action starts paying for that longer read:
one by ref, on the focused element or by text recognition still reads only
the picture's limits, and one by selector read with the search's limits
before too, for the search.

Over the action steps of `flows/fixture` and
`flows/apps` that came to 31.7 and 31.4 s against 32.8 and 32.7 s on
`main`; the 22 `press` and `set-value` steps among them took about 18 ms
less each, one fixture read. A single press timed from the command line
moved 16 to 23 ms, inside the noise: the same press by ref, which this
doesn't touch, moved as much. Nine actions on the fixture (a press, a
pop-up menu opened and closed with Escape, a sheet opened and closed,
`set-value`, a switch on and off, a click by selector) reported the same
changes, with refs on the same elements, as on `main`. Selecting and
clicking files by name in that Finder list, twelve actions on each build,
reported the same eleven times; the twelfth differed because a file was
still selected from the run before, and wasn't run again from a clean start.

The cut matched the picture's own read element for element in Chrome, and
on the fixture and in Calculator once their windows had settled after
launch (in their first seconds a group gained a child and focus moved
between the two reads). In the Finder list it didn't, but neither do two
of the picture's own reads in a row: a few file icons flip between two
frames, 21 by 17 and 18 by 11 points about the same center, from one read
to the next, in either direction, with or without a pause, at the top of
the list or in its middle. Over 40 rounds the cut never differed from the
picture read just before it by more than such frames, and differed about
as often as two picture reads in a row did. That flip predates this
change; where it moves an icon across the edge of the list's view it can
add or drop the icon between the before and after pictures, on `main` as
here.
# The fifth change: one lookup a watch, and text read once a picture

Every picture of a Mac window began by listing every window on the system
(`SCShareableContent`) and asked the window server twice whether the window
was drawn at its frame. On an M3 Pro the list takes 16 ms, as long as a
480-pixel capture itself, so a look took 33 ms where 16 would do. The
window server's answer takes 0.1 ms and building the capture's filter
nothing measurable.[^pictures] The pixel watch looks four times or more
after an action whose tree shows no change, and `wait --ocr` once a pass.

`ScreenshotService` now keeps a window's lookup for 2 s when the caller
asks for it (the pixel watch's `look` and text recognition do; `screenshot`
doesn't), and uses it while the window keeps the frame it was resolved
with and the window server draws it where it did. A capture with a kept
lookup that fails looks the window up again and tries once more, so a
window that closed fails as before. A look takes 16 ms.

Text recognition keeps what it read in the last 8 pictures, by the
picture's layout and a SHA-256 of its bytes (1.6 ms for an 880×1296
picture), and matches the query against that again, so a reused reading
gives what a new one would. Reading the fixture at full size took 61 ms,
a TextEdit window with 60 lines 390 ms (177 to 488), and a reused reading
1.6 ms. `wait --ocr` counts a reused reading's time in its pass, so its
rule of not starting a pass that would end past the timeout is unchanged.

| On the fixture | Before | After |
|---|---:|---:|
| `wait --ocr` on a still window for 10 s, the helper's CPU | 2.05 s | 0.88 s |
| `wait --ocr` for text that appears after 3 s (5 runs) | 3.29 to 3.61 s | 3.33 to 3.44 s |
| `key tab`, settled, first version (25 runs) | 1028 ms | 1215 ms |
| `key tab`, settled, with the watch's fix (25 runs) | 1028 ms | 1030 ms |

Text that appears gains little on the fixture, whose reading takes 61 ms;
a window full of text gains a reading per unchanged pass. The first
version made `key tab` slower. The watch ends at the first look that shows
no change 0.5 s or more after it began: three rounds of 150 ms and a 33 ms
look passed 0.5 s, three of 150 ms and 16 ms didn't, so most watches ran a
fourth round. 19 of 25 runs settled in 1167 to 1253 ms and 6 in 953 to
1016 ms, against 985 to 1068 ms before.[^pictures] The wait before a look
now ends at the watch's 0.5 s when that comes sooner, so a watch that sees
no change starts no look after it, however long a look takes; on the
fixture its last look starts at 0.5 s instead of 0.516 s. With that,
`key tab` settled in 963 to 1082 ms in one group, as before the change:
the watch is set by the clock, so faster looks leave it idle longer
rather than ending it sooner, and what the lookup saves there is work,
not time.[^pictures]

Results were the same: `find --ocr` and `key tab` gave the same JSON on
both commits but for the pid, window ID and refs, a unit test compares a
reused reading with a new one, and the fixture, app, Mac, Catalyst and iOS
flows passed.[^pictures] One `wait --ocr` on the old build ran 30.9 s
against a 20 s timeout and failed on a stale reading, and the first run of
the new recognition test took 31.4 s; the first accurate text recognition
after a long idle spell may load a model. That isn't from this change and
is unexplained.

[^skyfall]: Skyfall's source, read in full
[^e2e]: Skyfall's latency log
[^run]: Fixture flow timings on Linux
[^mac]: Checks on the Mac
[^late]: Late second changes on Linux
[^read]: One read for an action given a selector, on the Mac
[^pictures]: Picture reuse measured on the Mac
