---
type: Analysis
title: "Address bars in the background"
description: "An address set through accessibility in Chrome's or Safari's address bar is loaded by a Return posted to the browser in the background, without the front; in Chrome a text inserted at the cursor is not, until the bar's value is set once more; and neither loads in a minimized window."
tags: [accessibility, browsers, chrome, safari, address-bar, background-input, navigation, 3.0]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T06:30:00Z }
verified: { by: claude-code/claude-opus-5-6, at: 2026-12-26T06:30:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: trials
    resource: "`set`, `type` and `key return` through the dev helper on a throwaway Chrome 159 started without Otto's flags and on Safari, macOS 27.2, with pages from a local server and from disk, the front sampled every 10 ms, 2026-12-26"
    title: Address bar trials
    author: claude-code/claude-opus-5-6
  - id: step7
    resource: "Trials through the dev helper of step 7 on throwaway Chrome 159 profiles and Safari, macOS 27.2, the front sampled every millisecond, 2026-12-26"
    title: Trials for `go` and `open`
    author: claude-code/claude-opus-5-6
---

# Question

Agents reported that an address typed into a browser never loads, and an
[earlier test](/research/apple-events.md) had it that only a paste and Return
in the key window does. What does a text put in the address bar through
accessibility do, and what loads it?

# What was found

With another app in front all the while:[^trials]

| | Chrome 159 | Safari |
|---|---|---|
| the value set (`AXValue`), then Return posted to the app | loads | loads |
| the text inserted at the cursor (`AXSelectedText`), then Return | **nothing** | loads |
| inserted, then the bar's value set to what it holds, then Return | loads | |
| ⌘T, the value set, Return | loads in the new tab | loads in the new tab |
| the value set, Return, in a second window that wasn't focused | loads | |
| the value set, Return, in a minimized window | nothing | nothing |

- The front stayed where it was, except that Chrome came forward for the new
  tab. That is unlike a navigation by Apple Event, for which Chrome brings
  itself forward every time.
- Nothing is loaded by the set or the typing itself: both only stand in the
  bar, and Chrome shows its suggestions, as a page of its own.
- A bare host (`127.0.0.1:8765/page.html`) loads as typed by hand.
- Every try with a set value in a window that wasn't minimized loaded in
  Chrome, about fifteen of them.

# The completion Chrome adds

An address that is set is completed like one that is typed: with
`…/second.html` in the history, setting `…/sec` left `…/second.html` in the bar
with the rest selected, and return loaded that instead of what was asked. Setting
it again, or deleting the selected rest through accessibility and setting it
again, brought the completion back. A space after the address keeps Chrome from
completing it and is no part of what it loads: `…/sec` was then loaded each time.
Safari held the address as it was set.[^trials]

# Why

Chrome's insertion changes the text of the bar without telling the part that
decides where Return goes; setting the value does tell it.

# What was found later

While `go` and `open` were built:[^step7]

| | Chrome 159 | Safari |
|---|---|---|
| ⌥Return in the bar | a new tab that shows, without the front | |
| ⌘Return in the bar | a new tab behind the one showing, without the front | |
| ⌘T, the New Tab button or menu item, in the background | a new tab, and Chrome comes to the front each time | a new tab, without the front (menu item) |
| `AXConfirm` on the field | not offered | loads, without a key |
| `AXFocused` set on the bar of a window without the keys | Chrome comes to the front | no effect on the front |
| `AXMain` and `AXFocused` set on that window first | it has the keys, without the front | the same |

- Safari completes too, without showing it in the bar's value: the field held
  `…/on` as it was set, and confirming it at once loaded `…/one` from the
  history. A space after the address prevents it there as in Chrome.
- The space doesn't help in Chrome when the address in the history itself goes
  on with a space. Two spaces do.
- Chrome searches the web for `https://name.invalid` and for
  `http://999.1.1.1`, scheme or not.

# What came of it

- `type` in an address bar sets the bar's value, so `key return` loads it as it
  does after `set` ([the address bar](/design/chromium-and-canvas.md)).
- After a set or a `type` the helper looks for a completion for 160 ms, and sets
  the address with a space after it and the cursor before the space when there
  is one.
- The lines `go` and `open` load addresses this way, without Apple Events, their
  entitlement or their prompt ([design](/design/browser-addresses.md)). Every
  tab's address is what only they have.

[^trials]: Address bar trials
[^step7]: Trials for `go` and `open`
