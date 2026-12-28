---
type: Analysis
title: Asking a running Chromium app for its tree on Linux
description: A Chrome or Electron app started without --force-renderer-accessibility builds its AT-SPI tree, and keeps it, once a client reads the attributes of its window; reading names, roles, children or places doesn't do it, and neither does the screen reader flag. What that costs the browser, and where it was tried.
tags: [linux, at-spi, chrome, electron, chromium, accessibility, performance]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T22:50:00Z }
stale_after: 2027-06-27T00:00:00Z
sources:
  - id: trial
    resource: "Trials by script in private headless desktops (Sway 1.11, KWin 6.6, GNOME Shell 50) with throwaway profiles: Chrome 159.0.8154.112 and Visual Studio Code on Electron 39.8.8, pages from a server on the same computer, 2026-12-27"
    title: Waking trials
    author: claude-code/claude-opus-5-6
---

# What wakes it

A Chrome started the ordinary way gives 3 objects in AT-SPI. Calls on its own
objects, each tried in a fresh browser:[^trial]

| Call | Wakes it |
|---|---|
| `Accessible.GetAttributes` on the window | yes, 3 to 360 objects |
| `Accessible.GetRelationSet` on the window or the app | yes |
| `Name`, `Description`, `AccessibleId`, `GetRole`, `GetRoleName`, `GetState`, `GetChildren`, `GetIndexInParent`, `GetInterfaces` | no |
| `Component.GetExtents`, `GetAccessibleAtPoint`, `Action.GetActions`, `Text.CaretOffset` | no |

Otto reads its trees with one call for all items and the places, which are all
in the second half, so it never woke one by accident.

`org.a11y.Status`'s `ScreenReaderEnabled` doesn't wake Chrome 159 or Electron
39.8.8: turned on for 3 s with each of them running, neither gave more than
its window. The programs hold the interface's name and not the property's.[^trial]

# How it goes

- The page's own elements were there 0.03 s after the call for an ordinary
  page. The toolbar comes before the page.
- It lasts until the app quits: after another page, a new tab, a closed one, a
  second window (whose tree took about 3 s), on a new connection, and after 5
  minutes in which nothing asked.
- It works in Sway, KWin and GNOME, on Wayland and through Xwayland, behind
  another window, and in Sway on a workspace that isn't showing.
- A first `look` took 70 to 80 ms in Chrome and 135 to 165 ms in VS Code, a
  later one 65 to 75 ms and 95 to 140 ms.

# What it costs the browser

A page with 3,000 entries of a heading, a link and a button each, in Sway, all
of the browser's processes together. Memory is the proportional set size and
moves by some 40 MB between runs without a tree too.[^trial]

| | Without a tree | With it |
|---|---|---|
| Memory at rest | 370 to 470 MB | 440 to 540 MB |
| Processor time in 10 s at rest | 0.02 s | 0.02 to 0.04 s |
| The same while 20 lines are scrolled | 0.35 s | 0.45 s |
| Loading the page again | 0.2 to 0.4 s | 1.1 to 1.5 s |
| Building the tree the first time, with the look | | 2.2 to 2.7 s |

A look at that page takes 2.4 s, and 3.1 s the first time. An ordinary page is
far below that.

# Not tried

Other browsers made from Chromium's source, Flatpak and snap, CEF apps, and a
browser with dozens of tabs open.

[^trial]: Waking trials, 27 December 2026.
