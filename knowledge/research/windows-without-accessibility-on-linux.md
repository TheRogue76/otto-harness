---
type: Platform Constraint
title: Windows that accessibility doesn't know of on Linux
description: Ubuntu's snap rules keep a Qt app from asking whether accessibility is on, so it never publishes its window; Otto starts apps with Qt told to publish anyway, and works in a window that only the compositor lists as one with nothing in it.
tags: [linux, at-spi, qt, snap, sandbox, windows, accessibility]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-31T22:30:00Z }
stale_after: 2027-06-30T00:00:00Z
sources:
  - id: denial
    resource: "AppArmor's denials in the kernel log and the profile of a Qt app installed as a snap, Ubuntu 26.04, 2026-12-31"
    title: Snap denials
    author: claude-code/claude-opus-5-6
  - id: trial
    resource: "Trials by script in private headless desktops (Sway 1.11, KWin 6.6, GNOME Shell 50) with a made-up PyQt6 app, 2026-12-31"
    title: Trials of windows without accessibility
    author: claude-code/claude-opus-5-6
---

# Why a window is missing

Qt publishes its windows when `org.a11y.Status` says that accessibility is on, or
when `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1` is set. A snap's AppArmor profile
denies the app `org.freedesktop.DBus.Properties.Get` on `/org/a11y/bus`, so it never
learns that it is on.[^denial] With a GTK theme GTK still puts an empty entry on the
bus, and Otto said that the app has "no windows open". Without one the app wasn't found at
all. Apps made with a toolkit that has no accessibility look the same.

# What Otto does

- **Starting an app** with `launch` sets `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`, unless
  the environment says something else. A Qt app then has its whole tree.[^trial] It
  hasn't been tried with a snap.
- **An app that runs already** gets a stand-in, `UnlistedWindows`: an app with a bus name
  of its own (`org.otto.Unlisted.p<pid>`) whose windows are those the compositor has
  for that process, each a frame with nothing in it. It replaces an entry that shows no
  window, and an app that isn't on the bus is found through it by name or pid.
  Otto's own windows never get one.
- What reads the bus answers for such a name itself (`ATSPI.items`, `ATSPI.walk`,
  `LinuxDesktop.box`), so the rest needs to know little of it.

Scrolling, typing, keys, clicks by point and pictures work there on all three
desktops.[^trial] `type` without an element goes to the window as real keys, since what has
the focus can't be told. A notice says that the window can't be listed. Whether
something happened can't be told either, so an action is answered with "sent;
nothing has shown yet".

Whether such a window shows a password field isn't known. Windows of apps that keep passwords
are still left out of pictures, since those go by the app.

# When it isn't one

An app that has just started has its window in the compositor before it is on the
bus. A stand-in is taken only when the app has published none 150 ms later, and `launch`
waits 2 s. Every read asks the bus first, so a tree that comes later is used.

A sandboxed app may be on the bus with another process than the compositor has. In a listing
of all apps, a window with the title of one of such an app's is taken for that one.

[^denial]: Snap denials
[^trial]: Trials of windows without accessibility
