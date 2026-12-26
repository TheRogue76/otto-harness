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

Chrome's insertion changes the text of the bar without telling the part that
decides where Return goes; setting the value does tell it.

# What came of it

- `type` in an address bar sets the value once more, so `key return` loads it
  as it does after `set` ([the address bar](/design/chromium-and-canvas.md)).
- An address can be gone to in the background with what Otto has, without
  Apple Events, their entitlement or their prompt. They still have what
  accessibility lacks: every tab's address, and a tab opened behind the one
  showing.

[^trials]: Address bar trials
