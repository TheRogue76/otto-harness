---
type: Platform Constraint
title: Qt windows that call themselves fillers, and apps on the bus twice
description: On Linux Qt gives a top-level window that is a plain widget the AT-SPI role "filler", which its tooltips and hidden windows have too, so Otto takes those that the compositor has a window for; and a Qt app with a GTK theme is on the accessibility bus twice, once for its GTK file dialogs, so Otto takes the entry that shows a dialog or a window.
tags: [linux, at-spi, qt, windows, accessibility, file-dialogs]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-31T20:35:00Z }
stale_after: 2027-06-30T00:00:00Z
sources:
  - id: trial
    resource: "Trials by script in private headless desktops (Sway 1.11, KWin 6.6, GNOME Shell 50) with made-up PyQt6 apps, 2026-12-31"
    title: Qt window trials
    author: claude-code/claude-opus-5-6
---

# Plain widgets as windows

What Qt says of its top-level windows:[^trial]

| Window | Role |
|---|---|
| `QMainWindow` | frame |
| `QDialog` | dialog |
| `QFrame` | panel |
| plain `QWidget`, whatever its window flags (tool, splash, frameless) | filler |
| plain `QWidget` as a tooltip, or never shown, or hidden again | filler |
| popups and menus | not listed among the app's windows |

Large apps that draw their own controls are often plain widgets at the top. Otto
knew windows by their role, so such an app had "no windows open", and every
line failed.

`PlainWindows` gives those that are windows the role "frame" as an app's items
are read, so nothing after it has to know. An element counts when it

- is at the top, shows, and has a name;
- has a window in the compositor's list with its title. The lists of Sway, KWin
  and GNOME's extension have no tooltips. Of several with one title only as many count as the
  compositor has beyond the app's ordinary windows, the active one first: with
  an application display name set, an untitled tooltip is called just like an
  untitled window.

When the compositor can't be asked, or has no window for the app's process, as
may be with a sandboxed app, all that show and have a name count. A window once
found is remembered by its path, so reading an app again asks nothing more.

A window that is a `QFrame` still doesn't count: other toolkits use "panel" for
more than windows.

Qt says "showing" of a minimized window and never "iconified"; whether it is
minimized comes from the compositor.

# One app, two entries

With Qt's GTK theme one process is on the bus twice: as Qt, and as GTK, whose
entry is empty until the app opens a GTK file dialog.[^trial] While that dialog
is open the Qt entry shows an empty dialog with the same title. The GTK one is modal
and has the content.

So entries of one process are ordered by what they show: a modal window, the
active window, any window, anything at all. An empty entry is left out beside
one that isn't. Only processes that are there twice cost the extra read.

# What a chat that draws itself says

Its messages aren't in the tree, and neither is a scroll area. A scroll of the
window moves it, and Otto answers "sent; nothing has shown yet", since it
can't see that it moved.[^trial]

[^trial]: Qt window trials
