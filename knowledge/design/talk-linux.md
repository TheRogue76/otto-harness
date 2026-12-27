---
type: Design
title: Talking to Otto on Linux
description: How the Mac's talk bar, speech, question card and window come to Linux, and in what order.
tags: [design, linux, voice, talk]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T01:50:00Z }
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
- **Its requests are the user's.** The Mac's bar is in the helper, so its own
  connection counts as the person's. On Linux the helper gives that standing
  only to the process it started for the bar, with the token it gave it.
- **The bar must not take the focus from the app the request is for.** Wayland
  has no panel that takes keys without focus, so the helper notes the app in
  front before the bar opens, and gives the focus back before the lines run.

# The shortcut

The GlobalShortcuts portal, which the stop shortcut uses, says when a shortcut
is pressed and when it is let go,[^portal] so holding it to speak works as on
the Mac. The user picks the keys in the desktop's own dialog. Sway has no such
portal; there it is a binding in its configuration that runs `otto`. Not
measured yet: KDE has had a bug with shortcuts that are held.[^kdehold]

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
