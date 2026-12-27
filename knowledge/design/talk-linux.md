---
type: Design
title: Talking to Otto on Linux
description: How the Mac's talk bar, speech, question card and window come to Linux, and in what order.
tags: [design, linux, voice, talk]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T02:20:00Z }
stale_after: 2027-06-27T00:00:00Z
sources:
  - id: portal
    resource: https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html
    title: The GlobalShortcuts portal
  - id: kdehold
    resource: https://bugs.kde.org/show_bug.cgi?id=484525
    title: KDE bug on shortcuts that are held down
  - id: sherpa
    resource: https://k2-fsa.github.io/sherpa/onnx/c-api/html/index.html
    title: sherpa-onnx's C interface
  - id: vosk
    resource: https://github.com/alphacep/vosk-api
    title: Vosk
  - id: held
    resource: "A shortcut bound through the portal and held for 0.1 and 1.5 s with virtual keys, in private desktops with GNOME Shell 50.1 (portal version 1) and KWin 6.6.7 (portal version 2), 27 December 2026"
    title: The shortcut, pressed and held
    author: claude-code/claude-opus-5-6
  - id: loop
    resource: "A test program with Swift 6.4.1 that serves the main queue from GLib's loop, linked to the shared and to the static Swift libraries, 27 December 2026"
    title: The main actor in GLib's loop
    author: claude-code/claude-opus-5-6
---

The behaviour is the Mac's, as [talking to Otto](/design/talk.md) has it: one
way of working, parts done while they are said, and the thinker for the rest.
`TalkModel`, `TalkSession`, `SpokenPart` and the thinkers are in
`HarnessClient`, which builds on Linux already. What is missing is what the
Mac takes from the system.

# Where it runs

- **The bar is a window of `otto-tower`**, started by the helper as the panel
  and the markers are, and kept running while talking is turned on. The
  helper stays without GTK.
- **`TalkModel` runs there as it is.** It belongs to the main actor, which
  GTK's loop doesn't serve by itself. The loop watches the main queue's file
  descriptor (`_dispatch_get_main_queue_handle_4CF`) and drains it
  (`_dispatch_main_queue_callback_4CF`), as CoreFoundation's own loop does;
  2,000 hops to the main actor took 7 ms, with the static libraries too.[^loop]
- **Its requests are the user's.** The Mac's bar is in the helper, so its own
  connection counts as the person's. On Linux a connection becomes the
  person's by asking for it with the token the helper gave the bar, and only
  when it comes from the process the helper started for the bar.
- **The bar gives the focus back before the lines run.** Wayland has no panel
  that takes keys without focus. So the helper notes the window in front
  before the bar opens and activates it again before the first line; the bar
  stays in sight without the focus while it works, and gets it again only when
  there is something to put right or to pick.
- **The apps come from the helper**, which knows the desktop entries and what
  runs. An app's ID is its desktop entry's, and the lines have to find a
  running app by it: “switch to Text Editor” started a second copy, since
  accessibility calls that app gnome-text-editor.
- **It needs the compositor's help** (the Shell extension on GNOME). Without
  it neither the app in front nor the focus can be had, so the bar can't be
  turned on, and its setting says why.

# No agent can ask as the person

- **Otto's windows are the user's on Linux too.** Only `window` and `collect`
  refused them: an agent could read the setup window by the name `otto-tower`
  and press what is in it. Every line that acts refuses them now, as `OwnUI`
  does on the Mac; reading them is still allowed.
- **No real input while the bar has the keyboard.** The helper closes a gate
  before it shows the bar and opens it once the focus is back. Every key and
  click asks it, also in the middle of a long text, so that what an agent is
  typing can't end up in the bar. An agent is told why, and to try again.
- **No real click where a window of Otto's is on top**, whichever window the
  click is meant for. The marker doesn't count, since clicks go through it.
- What Otto can't prevent is a program with input of its own, such as one that
  uses Sway's virtual keyboard. That needs no Otto.

# The shortcut

The GlobalShortcuts portal, which the stop shortcut uses, says when a shortcut
is pressed and when it is let go,[^portal] so holding it to speak works as on
the Mac. The user picks the keys in the desktop's own dialog; Ctrl+Alt+Space is
what Otto suggests, since Ctrl+Space completes code in many editors.

- **GNOME says “pressed” again and again while the keys are held**, about 0.5 s
  after the first and then every 30 ms. All but the first count for nothing
  until the shortcut is let go.[^held]
- **KDE says each once**, and the time between them was right to 1 ms. The bug
  with shortcuts that are held[^kdehold] didn't show.[^held]
- **Sway has no such portal**; there it is a binding in its configuration that
  runs `otto ask` without a request, which opens the bar. It is refused to
  agents. The panel has a button for it too, on every desktop.

# Speech

Linux has nothing of its own. It has to run on the computer, give words while
they are said, and say them within a second.

| Candidate | Words as they are said | Notes |
|---|---|---|
| sherpa-onnx | Yes, with streaming models | A C library with builds for both processors[^sherpa] |
| Vosk | Yes | Small models of about 50 MB, older[^vosk] |
| whisper.cpp | No, only by running it over and over | The most exact, and the slowest here |

Undecided until sherpa-onnx and Vosk are timed on the recordings the Mac's
speech was tried with. Either way the engine and its model are downloaded only
when the user turns speaking on, after a question that says where from and how
large, and Otto's packages stay as small as they are.

# Order

1. The bar for typing, with the shortcut, the front app and the thinkers.
2. The question card, dry run and hidden passwords: the rules hold for
   everyone or for no one.
3. The window: home, agents, talk, rules, journal and settings.
4. Speech, and the setup that begins with it.
5. Pointing something out, through what draws the window markers.

[^portal]: The GlobalShortcuts portal
[^kdehold]: KDE bug on shortcuts that are held down
[^sherpa]: sherpa-onnx's C interface
[^vosk]: Vosk
[^held]: The shortcut, pressed and held
[^loop]: The main actor in GLib's loop
