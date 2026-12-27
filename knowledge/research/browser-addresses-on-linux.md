---
type: Analysis
title: Loading an address in a Linux browser without the keyboard
description: Through AT-SPI alone Firefox loads an address in its current tab even in the background, by setting the address bar and selecting the first suggestion; Chrome does so only while it has the focus, through "Paste and go"; both open one in a new tab in the background when their own program is run with the running profile.
tags: [linux, at-spi, browsers, chrome, firefox, wayland, clipboard]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T06:41:12Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: trial
    resource: "Trial by script in private headless Sway 1.11 desktops: Chrome 159.0.8154.112 with --force-renderer-accessibility and Firefox 161.0.1, each with a throwaway profile, 2026-12-26"
    title: Address trial in Chrome and Firefox
    author: claude-code/claude-opus-5-6
---

Each browser was tried in three places: with the focus, with another window
in front, and on a workspace that wasn't showing. Unless a line says
otherwise, the focus stayed with the window that had it. All of it was seen
in Sway only; KWin and GNOME weren't tried.[^trial]

# In the current tab

## Firefox

The address bar is a combo box with editable text. Set its text to the
address, wait for a suggestion row that holds the address, and do the row's
`select` action: the address loads. No Return is needed.[^trial]

* It worked in all three places, with `file:` and `http:` addresses, one with
  a query and a fragment, and one without a scheme and with a space in it.
* `select` there is the name of the row's own AT-SPI action, which the line
  `press` does. The line `select` asks the list instead, and loads nothing.
* The row came about 0.1 s after the text was set, and up to 1.5 s after it
  while the window was hidden. The first address set in the hidden window had
  no row after 0.8 s, and the trial didn't wait longer there. So wait for the
  row instead of a fixed time.
* The row's name is the address, then "— Visit" while the window shows and
  only "—" while it is hidden. Match the address: the word is probably
  translated in other languages.
* These did nothing: the bar's own `activate`, a newline set or inserted in
  its text, and AT-SPI's generated Return.

## Chrome

The address bar isn't editable through AT-SPI: setting its text fails, and
its `activate` action loads nothing.[^trial]

Its context menu (`showContextMenu`) has "Paste and go to" with the address
on the clipboard, and doing that item's action loads it in the current tab.
It is enabled only while Chrome has the focus. With another window in front
it reads "Paste and go" and is disabled, presumably because Wayland offers
the clipboard only to the client with the keyboard focus. The clipboard would
have to be lent for it too.

What is left for a Chrome in the background is real input: focus the window,
type the address, press Return. The trial didn't run that whole sequence.

# In a new tab

Running the browser's own program with the running process's profile and the
address hands it to the browser that is running, which opens it in a new tab.
The command ended after 0.06 s with exit code 0, in both browsers and in all
three places.[^trial]

* The profile has to be the running one, or the address could open in another
  browser process. The process holds it open, so its open files
  (`/proc/<pid>/fd`) tell it however the browser was started, the default
  profile included. Firefox has `<profile>/.parentlock` open. Chrome has files
  under its user data folder open, and that folder's `SingletonLock` is a link
  to `<host>-<pid>`. Handing an address to a Chrome and a Firefox that had
  been started without a profile argument worked with the folder found this
  way.[^trial]
* The command line is a poor source: it says nothing for a browser started the
  ordinary way, and Chrome rewrites its own, so that `/proc/<pid>/cmdline`
  separates the arguments with spaces instead of NUL bytes.
* It works for a Chrome that was started without
  `--force-renderer-accessibility` too, whose window has a single element in
  AT-SPI: no toolbar, no tabs and no page, until it is
  [asked for them](waking-chromium-on-linux.md).

* With several windows of one profile the tab goes to the one used last, also
  when none has the focus. Several addresses in one command open as tabs in
  Chrome and in a new window in Firefox.

# Not tried

Private windows, Flatpak, and Firefox through its snap launcher (the trial ran
the program inside the snap directly). KWin and GNOME.

# Learned while building `go` and `open`

* Firefox gives a page the place -1,-1 and the size -1 by -1 the first time
  anything asks where it is, and the right one about 20 ms later. Everything
  in the page then counted as out of view, so the first look at a Firefox that
  no program had read before had no page. `PagePlaces` waits for the place,
  once for each page. Seen in Sway, KWin and GNOME.
* Firefox takes a request for the focus while another window is in front (the
  page's `document.activeElement` is the field), but says so through AT-SPI
  only once its window is in front. `focus` took that for a refusal and
  clicked with the real mouse, which brought Firefox forward for two seconds.
  It now goes by Firefox's answer when its window isn't in front. Chrome shows
  the focus in the background. In both, `focus` leaves the browser where it
  is, and so does `set` in Firefox.
* Firefox updates the tree of a window that isn't on the screen once a second.
* Firefox keeps elements it has removed in its AT-SPI cache for a while, with
  a child count of -1.
* An incognito or private window's name has "(Incognito)" or the like after
  it, which the title the compositor has doesn't.

# What follows

`launch` with an address opens it in a running browser by its own command since
3.0 ([Actions](/design/actions.md)), and so does `open`. In the current tab `go`
uses the suggestion row in Firefox and real input in Chrome ([going to an
address](/design/browser-addresses.md)).
