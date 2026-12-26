---
type: Design
title: iOS Simulator targets
description: How `sim:<device>` targets work (Device Hub's window, the bridged iOS tree, device points), the input ladder on a simulator, booting so Device Hub sees the screen, the lines `device` and `build`, pictures and recording through simctl, flows, policy and the journal.
tags: [design, m8, ios, simulator, device-hub, flows]
status: stable
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-07T18:20:00Z }
sources:
  - id: roadmap
    resource: /plan/roadmap.md
    title: Roadmap, M8 decisions
  - id: s7
    resource: /research/s7-simulator-window.md
    title: "S7: reaching the iOS Simulator through its window"
  - id: acceptance
    resource: /research/m8-acceptance.md
    title: M8 acceptance run
---

# Targets

Wherever an app goes, `sim:<device>` goes: a UDID, a name, or `sim:booted`
for the only booted simulator. The lines that look, wait, act and point work
on it, and so do `windows`, `menus`, `menu`, `window` and `record`. `launch`
and `quit` don't; `device launch <app id>` and `device quit <app id>` do
that.[^roadmap]

The helper reaches the simulator through its Device Hub window with public
macOS APIs only: Device Hub bridges the iOS accessibility tree into its own
AX tree.[^s7] Resolving a `sim:` target:

1. `simctl` finds the device and its screen size (from the device type's
   `capabilities.plist`). It must be booted.
2. Device Hub is launched in the background if it isn't running.
3. Of the windows showing the device (one remembered, a device window
   titled `<name> – <runtime>`, or a main window with the device selected
   in its sidebar), the one with the most of its elements on its screen is
   used. Elements scrolled out of view count against none; a window whose
   elements sit at the display's origin is stale (Xcode 27.1). If none
   holds them, or the window that last held them has closed and left the
   others empty (Xcode 27.2), the helper opens its own main window (File ›
   New Window, without bringing Device Hub forward), selects the device,
   and moves it into a window of its own with "Open in New Window" where
   Device Hub has that (27.1, not 27.2). It opens one window at a time per
   simulator and uses a window it opened in the last minute again rather
   than opening another. The user's own windows are left alone. The iOS
   fixture flow visits a page whose elements run past the screen and fails
   if Device Hub gained windows there
   ([S7](/research/s7-simulator-window.md), items 16–18).
4. The content is the `iOSContentGroup` element; everything outside it
   (Device Hub's sidebar and buttons) is ignored.

# Coordinates

Trees, click points and crops are in the
device's own points, top-left at 0,0 (402 × 874 on an iPhone 18 Pro),
whatever Device Hub's zoom. Each target carries a coordinate space (the
global frame of the screen group, and device points per screen point),
which Mac windows have too, with a scale of 1. A point an agent gives is a
pixel of the last picture, which is turned into these; in a flow it is one of
these itself.

# Acting

AX first, real input second, as on the Mac:

| Agent asks for | On a simulator |
|---|---|
| `press`, `select`, `set` | AX, in the background |
| `type` | Appends to the field's value through AX (a value equal to the placeholder counts as empty). `type real` taps the field and sends key codes |
| `key` | The on-screen keyboard's key through AX when it shows one (Return also matches Search, Go, Done, Send…); otherwise a real tap on the field, then the key |
| `scroll` | `AXScroll…ByPage` on the element or the screen's main list, about one page per 80% of the screen asked for; a swipe when nothing can scroll |
| `scroll-to` | Pages until the element's center is clear of the bars at the top and bottom |
| `click`, `long-press`, `swipe`, `drag` | Real input in the window: a tap, a long press, a swipe |
| `device button home`, `device rotate left` | Device Hub's own buttons through AX. Home waits 8 s for the screen to change (its elements through Device Hub, or its pixels through simctl), then presses Controls › Home once and waits 20 s more, then fails saying so ([#35](https://github.com/TheRogue76/macos-harness/issues/35)) |
| `device button lock`, `siri`, `app-switcher`, `action` | Device Hub's Controls menu, which brings it forward |

iOS only lists what's on screen, so an action whose element isn't
there pages through the screen's main list looking for it: down first,
or up when the list can't scroll down, then the other way. After each page
it reads the screen until two reads 0.6 s apart agree, searching every
read. A direction ends when the list loses that action or a page changes
nothing for 3 s (the up action stays at the top, and on GitHub's runner the
down action stayed at the bottom).[^s7] The search, and the paging that
brings the element clear of the bars, give up 35 s after the action
started with an error saying how far they scrolled, so the reply comes well
inside the client's 60 s wait. Pointer actions on an element first scroll
it clear of the bars.

Key events only reach the simulator when its view is Device Hub's first
responder, which takes a real click; AX can't move that focus.[^s7] Key
codes come from a US keyboard map (the simulator ignores the text attached
to a key event); `type real` refuses characters outside it and suggests
`set`. `key` on a simulator keeps US positions too, while Mac apps now
follow the Mac's keyboard layout
([#15](https://github.com/TheRogue76/macos-harness/issues/15)). Whether
Device Hub reads key codes through the Mac's layout (Simulator.app had "Use
the Same Keyboard Language as macOS") hasn't been tested on a non-US
layout; if it does, both should move to the Mac's layout table.

The bridged tree lags the screen by 1–4 s, so an action waits up to 5 s for its
element, reads wait for an empty screen to fill, and the settle after an
action waits up to 2 s for a change before calling it unchanged. Elements
whose text changes come back as new elements; the change list pairs them by
identifier and shows `~ old → new`.

# Lifecycle and apps

The line `device` takes `list`, `boot`, `shutdown`, `install`, `uninstall`,
`launch`, `quit`, `open`, `button`, `permission`, `push`, `location`,
`appearance`, `rotate`, `status-bar` and `pasteboard`, which become the
helper's `simulator` request. Creating, erasing and deleting simulators stays
with the user.[^roadmap]

Device Hub only sees the screens of simulators that were already running
when it started, and quitting it shuts down every simulator it shows.[^s7]
So `device boot` boots with `simctl` while Device Hub is closed, then opens it
and waits for the home screen's elements (about 50 s from cold). If Device
Hub is open and no simulator is running, it's quit first, which loses
nothing, and reopened; if other simulators are running, it's left alone
and the boot reports when Device Hub can't see the new one. The harness
never quits Device Hub while a simulator runs.

`build` runs `xcodebuild` for the simulator in the client, not the
helper: it finds the project or workspace and the only scheme, writes the
full log to `~/Library/Logs/otto/builds`, reports errors, and
finds the `.app` and its bundle ID from the build settings. `build run`
installs and launches it. Over MCP the line answers at once with an ID, and
`build status <id>` reports progress and the result, since builds outlast a
tool's time limit; on the command line and in a flow it waits for the end. It
builds for the simulator named as the app. With another app or none, a scheme
with no iOS Simulator destination, or the word `mac`, builds for this Mac
instead ([your own Mac app](/design/mac-app-builds.md)).

# Seeing and recording

Pictures come from `simctl io screenshot`: the device's own pixels, no
window and no Screen Recording permission needed. `record` uses `simctl io
recordVideo` and stops it with an interrupt so the file is finished.

# Flows

`app: "sim:${device}"` targets a simulator:

```yaml
setup:
  - build HarnessFixtureiOS run project=../../fixtures/ios/HarnessFixtureiOS.xcodeproj
steps:
  - long-press #hold-target 1
  - swipe #card left 200
  - device button home
teardown:
  - device quit io.github.therogue76.HarnessFixtureiOS
```

A swipe says where the finger moves.

`flows/ios/fixture.yaml` runs against the fixture app in
`fixtures/ios` (one of each control, all with identifiers), which builds in
seconds and needs no signing. CI has no iOS job
([flows](/design/flows.md)), so it runs locally before every merge. `flow
export` writes `simulator` requests as `device` lines.

# Policy and journal

The policy names every simulator `Simulator`: `read_only: [Simulator]`
allows reading and pictures on simulators but no actions, and
`blocked` entries also match an iOS app's bundle ID in `device` lines
(install, launch…). `device list` counts as reading. The journal records the
`sim:` target rather than Device Hub, redacts pasteboard text to its
length and keeps only the names of launch environment variables.

# Sliders

An iOS slider tells accessibility its place from 0 to 1, whatever range the
app gives it (`Slider(in: 0...100)` at 50 reads `0.5`). Setting `AXValue`
changes only what accessibility says: the app keeps its value and the two
come apart. So `set` steps it with `AXIncrement` and `AXDecrement`, which the
app hears, and gives each step up to 6 s, since the simulator's tree shows it
late. The number to give is the one the listing shows, so `set
#volume-slider 0.7` for 70 of 100.

Everything inside a scroll view on a simulator offers its paging actions, so
those don't tell what scrolls. Only a container with several elements in it
counts as a list that may hold more.

[^roadmap]: Roadmap, M8 decisions
[^s7]: S7: reaching the iOS Simulator through its window
