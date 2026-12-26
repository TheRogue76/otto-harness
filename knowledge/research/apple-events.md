---
type: Analysis
title: "Apple Events: what they add for browsers, and why they aren't a fast path"
description: "Two spikes in the dev helper on 25 December 2026: with one entitlement and one consent click per browser Otto can open, navigate, reload and close Chrome's tabs, though Chrome brings itself to the front on a navigation; per call an Apple Event takes 6 to 8 ms against 0.1 to 0.3 ms for an accessibility read, so they add reach, not speed, and only 38 of 131 installed apps answer them at all."
tags: [apple-events, automation, tcc, entitlement, chrome, safari, tabs, performance, spike]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: spike1
    resource: "`otto-dev spike apple-events check|tabs|go|open|close|reload <pid>` in a dev helper built from 17043d6 plus the patch kept as `~/otto-live-rig/api-shapes/ae-spike.patch`, signed with the entitlement, against a throwaway Chrome 159 addressed by pid, on the owner's MacBook Pro (M3 Pro, macOS 27.2), 25 December 2026; outputs `ae-*` in `~/otto-live-rig/api-shapes/apple-events`"
    title: "Spike 1: a browser's tabs through Apple Events"
    author: claude-code/claude-opus-5-6
  - id: spike2
    resource: "The same helper with timing commands added, 200 to 2,000 calls of each kind against the same Chrome and against the test app, `sample` of the helper and of Chrome during a burst, a survey of the 131 apps in the Applications folders for a scripting dictionary (the script `ae2-apps.py` is kept, its output is not, since it lists the owner's apps), 25 December 2026; outputs `ae2-*` in the same folder"
    title: "Spike 2: what an Apple Event costs and which apps answer"
    author: claude-code/claude-opus-5-6
---

# Why it was looked at

Agents' feedback asked for things `tabs` can't do: open a tab, go to an
address, close a tab. Through accessibility a browser's address bar
takes a value but doesn't navigate (seen again on 2.4.0 with Chrome
159: setting or typing the address through accessibility does nothing,
and only a paste and Return in the key window does). Apple Events, what
AppleScript sends, have verbs for all of it.

The owner's two questions: how much trouble is the entitlement, and
later, having watched the first spike run, what makes Apple Events so
fast, why only browsers have them, and whether they can help with other
apps.

# What it takes

- One entitlement on the helper,
  `com.apple.security.automation.apple-events`, which a developer adds
  on their own: it is passed to `codesign --entitlements` and needs no
  approval from Apple. The helper is already signed with the hardened
  runtime and has had no entitlements until now.
- `NSAppleEventsUsageDescription` in the helper's `Info.plist`, the
  sentence the system shows.
- One consent per target app. The first event to an app brings the
  system's "Otto wants to control Google Chrome" prompt; the answer is
  kept under Privacy & Security, Automation, and only the user can take
  it back. It is per app, not per profile or window.
- `AEDeterminePermissionToAutomateTarget` with asking turned off says
  where things stand without a prompt: 0 after consent, -1744 before
  it, -600 when the target isn't running.
- An app can be addressed by pid
  (`NSAppleEventDescriptor(processIdentifier:)`), so a throwaway Chrome
  can be told apart from the user's own.

Otto's existing grants, Accessibility and Screen Recording, were not
disturbed by adding the entitlement.[^spike1]

# What works in Chrome

With the entitlement and one click:[^spike1]

| | Event | Time | Chrome comes to the front |
|---|---|---|---|
| List windows and tabs, with titles and addresses | get properties | 51 ms | no |
| Go to an address in a tab | `core/setd` of `URL ` | 6 ms | **yes** |
| Open a tab at an address | `core/crel` | 21 ms | **yes** |
| Open a blank tab | `core/crel` | | no |
| Reload | `CrSu/Rlod` | 6 ms | no |
| Close a tab | `core/clos` | 11 ms | no |

Chrome activates itself on every navigation, un-hiding and
un-minimizing if it has to. That is Chrome's doing, not the event's,
and nothing in the event turns it off. So `go` and `open` belong with
the verbs that take the front, and Otto would give the front back
afterwards as it does after real input.

A window's bounds from Apple Events match Otto's exactly, so windows
can be paired by bounds and title. Their IDs are a different numbering.

The owner's call, with this in hand: worth having anyway, since the
alternative is not being able to do it at all.

# What an Apple Event costs

Per call, against the same Chrome:[^spike2]

| | Apple Event | Accessibility |
|---|---|---|
| A window's title | 6.0 ms | 0.13 ms |
| A window's bounds | 8.3 ms | 0.30 ms |
| Ten tabs' titles | 8.4 ms in one event, 83 ms one event each | 0.8 to 1.2 ms |
| The app's name, in a burst of calls | 8.3 ms each | 0.017 ms each |

An Apple Event is about a frame's worth of time whatever it asks, which
looks like the receiving app handling it on a turn of its event loop.
Accessibility reads are 28 to 47 times faster. Both travel as Mach
messages; neither is a shortcut past the other.

What made the first spike look fast was the absence of Otto's own
waiting. Of a `close tab` through the CLI:

| | Whole command | In the helper | Of which waiting for the window to settle |
|---|---|---|---|
| By default | 701 ms | 590 ms | 540 ms |
| With `--no-diff` | 137 ms | 22 ms | 0 |

A `set-value` is the same shape: 587 ms by default, 401 ms with
`--quick`, 180 ms with `--no-diff`, while the accessibility call and a
read-back of the field take 1.6 ms together. The settle wait and the
before-and-after comparison are where an action's time goes, which the
[journal](/research/real-sessions-in-the-journal.md) then put in
proportion: it is a small part of a real session.

# Which apps answer

Of 131 apps in the Applications folders, 38 declare a scripting
dictionary: 30 of Apple's 76, 5 of 42 other native apps, 3 of 4
Chromium browsers, none of 7 Electron apps.[^spike2] Chrome's verbs are
Chromium's own code, there since August 2010; nothing about them is
Apple's doing or special to browsers. An app without a dictionary still
answers the four events every app gets (open, reopen, open documents,
quit).

So Apple Events are worth using where an app has verbs accessibility
lacks, which today means a browser's tabs and addresses. They are not a
general fast path.

Two smaller findings:

- **Reopen**, `aevt/rapp`, gave the test app a window when it had none,
  in 61 to 86 ms, without changing the front app, five times out of
  five. That is what clicking the Dock icon sends, and a way for
  `launch` to give a running app with no window one.
- The check without a prompt says even reopen and quit need consent for
  another developer's app (-1744 for each of them before consent). An
  app signed by the same team needs none, which is why the test app
  took the event. Sending one for real to another developer's app
  without consent was not tried.

# Still to check before building on it

- How long Chrome stays in front when the front is given back at once.
- A notarized build with the entitlement, end to end.
- Safari: which of the verbs it has, and whether it comes forward.
- What a caller sees when the user denies the prompt or leaves it
  unanswered.

[^spike1]: Spike 1: a browser's tabs through Apple Events
[^spike2]: Spike 2: what an Apple Event costs and which apps answer
