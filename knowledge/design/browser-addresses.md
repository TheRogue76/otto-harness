---
type: Design
title: "Going to an address in a browser's tab, and opening one"
description: "Step 7 of 3.0: how the lines `go` and `open` send a tab of Chrome's or Safari's to an address through the address bar, in the background: why not Apple Events, how the bar is found in any language, what keeps the browser from completing or searching the address, how the keys are borrowed and given back, how a page that has loaded is told from one that is loading, stayed or didn't load, and what was measured."
tags: [design, 3.0, browsers, address-bar, tabs, background-input, chrome, safari]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T07:45:00Z }
verified: { by: claude-code/claude-opus-5-6, at: 2026-12-26T07:45:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: measured
    resource: "`go` and `open` through `otto mcp` and the dev helper of step 7, on throwaway Chrome 159 profiles addressed by pid and on Safari, macOS 27.2 on an M3 Pro, with pages from a server on the same Mac; the test app in front, a key posted to the front app every 4 ms, the front sampled every millisecond; 26 December 2026"
    title: Step 7 against Chrome and Safari
    author: claude-code/claude-opus-5-6
  - id: parked
    resource: "The same two lines through Apple Events, on the local branch `api3/7-apple-events`, against the same Chrome, 26 December 2026"
    title: The version with Apple Events
    author: claude-code/claude-opus-5-6
---

# What it is

`go <url>` loads an address in the tab showing, `go <url> in <tab>` shows
another tab and loads it there, and `open <url>` opens a tab at one, which
then shows. The request is `navigate` (`NavigateMethod`, `BrowserNavigation`).
They work in Safari and in Chrome and the browsers made from its source.
Any other app, and every app on Linux, is refused with `launch <url>`, and a
phone with `device open <url>`.

# Why the address bar and not Apple Events

Both were built. Each loaded every page asked for; the rest decided it.

| | Address bar[^measured] | Apple Events[^parked] |
|---|---|---|
| Permission | none beyond Accessibility | an entitlement, and a question from macOS for each browser |
| Chrome comes to the front | never, in 80 loads | every time, for 9 ms in the middle and 17 to 29 ms at worst |
| Keys the user types meanwhile | none lost | one lost in 2 of 40 loads at a key every 80 ms |
| `go` in Chrome, median | 118 ms | 284 ms |
| `open` in Chrome, median | 171 ms | 372 ms |
| Safari | works, tested | its first event needs the user's answer |
| A window on another desktop | works there | would switch the user to it |
| A minimized window | loads nothing | is put back on the screen |

An Apple Event can also load a tab that isn't showing. Through the address
bar the tab has to show, so `go … in` shows it, which is what a caller who
looks next wants anyway.

# Addresses

`http`, `https`, `file` and `about:blank` (`WebAddress`). A name such as
`example.com` gets `https://`, and this computer's own names (`localhost`,
`127.0.0.1`, `[::1]`) `http://`, since hardly any server there has a
certificate. `javascript:` runs code in the page and `data:` is a page the
agent writes, so both are refused, like every other scheme. The parser
refuses them before anything is sent, and the helper again. A refusal never
repeats the address.

What stands in the bar always has its scheme, so a browser doesn't take it
for words to search for. Two kinds of site Chrome searches for all the same,
which would send the address to a search engine: a name ending in
`.invalid`, and four numbers that are no IP address. No site can have
either, so they are refused. If a search shows anyway, the line fails and
says so.

# The address bar

- **Finding it.** A Chromium browser gives its controls the class names of
  its source (`AXDOMClassList`: `OmniboxViewViews`, `ReloadButton`) and
  Safari gives its own identifiers, the same in every language; Chrome in
  German was tried. A field in a side panel or a page is passed by. For a
  Chromium browser without that class, any field that `AddressBar.holds`
  takes will do.
- **Setting it.** The address is set as the bar's value, followed by a
  space. Without the space both browsers complete it to a longer address
  they know, and Safari loaded `/one` for `/on`. Only an address in the
  history that itself goes on with a space gets past that, so when the bar
  doesn't hold exactly what was set, nothing is sent and it is set again
  with one more space.
- **Loading it.** Safari's field takes `AXConfirm`, so no key is needed.
  Chrome gets a Return, posted to its process, and for `open` ⌥Return, which
  opens the address in a new tab that shows. ⌘T, the New Tab button and the
  menu item each bring Chrome to the front; ⌥Return doesn't. In Safari the
  menu item for ⌘T opens a tab in the background, and the address is loaded
  there.
- **Knowing it was taken.** The bar no longer holds the text with its space.
  Until then the step is repeated, three times at most; after a window comes
  back from the Dock the first Return is lost.

# Keys

Return goes to the window that has its app's keys, so in Chrome the window
is made that one first, as `key` does it (`AXMain` and `AXFocused` set on the
window). Focusing the bar in a window that doesn't have the keys is what
brings Chrome to the front, so the order matters. SkyLight's focus records,
which a file dialog takes, did nothing for one of two Chrome windows.

Return is posted only while the window has the keys and the bar the focus:
anywhere else it could press a button of the page. The window that had the
keys gets them back at once, and is the first of the browser's windows again.
When the user works in the browser the step waits for a pause of theirs, by
the same rules as other keys ([several agents](/design/several-agents.md)),
and it takes a turn with the mouse and keyboard, so that two sessions don't
load into each other's windows.

Since the front isn't taken, both lines work while agents are kept to the
background only.

# What the reply says

The page's own element, its address and what the browser says of loading
tell what came of it: a page is another element than the one before, also at
the same address.

- **Loaded**: `= loaded "Title" at <address>`, where a redirect ended, and
  then the one asked is named too.
- **Loading**: after 1.5 s, `= loading <address>; …`. The action goes on, for
  10 s at most, and a line that reads waits for it; `~` says when the page
  has loaded (`pageLoaded`). Safari says in the identifier of the page's view
  whether it is loaded. Chrome keeps the old page until the new one
  arrives; its reload button says something else meanwhile, in any language.
- **Stayed**: `= sent <address>, but the tab is still at …`, for a download,
  an answer without a page, or an address another app opens.
- **Didn't load** fails the line. The browser's own error page has an address
  of its own (`chrome-error:`, `safari-resource:/ErrorPage`), and what it
  says is given: in Chrome its code, which is never translated, in Safari
  its text. An answer such as 404 with a page of its own is a page like any
  other. Safari shows nothing at all for an error without a page, which
  reads as loaded without a title.
- **A dialog in the way**, such as "Leave site?", fails the line with the
  dialog's text and buttons, and so does one that was open before.

# What it doesn't do

- **A minimized window** loads nothing in either browser. The line says so and
  names `window restore`.
- **Chrome with its find bar open** gives accessibility the find bar in place
  of the window, so the address bar isn't there. The line says to close it.
- **A window without an address bar**, such as a web app's, is refused.
- **Text the user left in the address bar** is replaced by `go`, and by
  `open` in Safari it stays in its tab. In Chrome `open` puts the old tab's
  own address back in it.
- Edge, Brave, Vivaldi and Arc weren't installed to try. Vivaldi and Arc draw
  controls of their own, and are refused if they show no address bar.

# Measured

20 loads each, the test app in front, a key every 4 ms typed into it:[^measured]

| | Loaded | Front lost | Keys lost | Median | Worst |
|---|---|---|---|---|---|
| Chrome, `go` | 20 | 0 | 0 | 118 ms | 134 ms |
| Chrome, `open` | 20 | 0 | 0 | 171 ms | 207 ms |
| Chrome, `go` in a second window | 20 | 0 | 0 | 174 ms | 191 ms |
| Chrome, `open` in a second window | 20 | 0 | 0 | 182 ms | 225 ms |
| Safari, `go` | 20 | 0 | 0 | 234 ms | 281 ms |
| Safari, `open` | 20 | 0 | 0 | 451 ms | 533 ms |
| Safari, `go` in a second window | 20 | 0 | 0 | 218 ms | 284 ms |
| Safari, `open` in a second window | 20 | 0 | 0 | 515 ms | 575 ms |

In a second window the browser's focused window and the order of its windows
were the same after every load.

Also tried: a redirect, a slow page, an answer without a page, a missing
file and site, `about:blank`, text left in the bar, a page that asks before
it is left, a window in full screen on another desktop, a minimized one, a
hidden browser, which stays hidden, and Chrome in German.
`flows/chromium/chrome-addresses.yaml` keeps the main ones.

What a user notices who is typing in another window of the same browser rests
on the borrowed keys of [several agents](/design/several-agents.md) and
wasn't tried here, since only the user's own keyboard counts as theirs.

[^measured]: Step 7 against Chrome and Safari
[^parked]: The version with Apple Events
