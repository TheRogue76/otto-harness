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
  - id: linux
    resource: "`go` and `open` through the Linux helper on throwaway profiles of Chrome 159 and Firefox 161 in private headless desktops (Sway 1.11, KWin 6.6, GNOME Shell 50), with pages from files and from a server on the same computer, 26 December 2026"
    title: The Linux half against Chrome and Firefox
    author: claude-code/claude-opus-5-6
---

# What it is

`go <url>` loads an address in the tab showing, `go <url> in <tab>` shows
another tab and loads it there, and `open <url>` opens a tab at one, which
then shows. The request is `navigate` (`NavigateMethod`, `BrowserNavigation`).
On the Mac they work in Safari and in Chrome and the browsers made from its
source, on Linux in Firefox and in Chrome, by other ways ([below](#on-linux)).
Any other app is refused with `launch <url>`, and a phone with
`device open <url>`.

# Why the address bar and not Apple Events

Both were built. Each loaded every page asked for; the rest decided it.

| | Address bar[^measured] | Apple Events[^parked] |
|---|---|---|
| Permission | none beyond Accessibility | an entitlement, and a question from macOS for each browser |
| Chrome comes to the front | never, in 160 loads | every time, for 9 ms in the middle and 17 to 29 ms at worst |
| Keys the user types meanwhile | none lost | one lost in 2 of 40 loads at a key every 80 ms |
| `go` in Chrome, median | 132 ms | 284 ms |
| `open` in Chrome, median | 202 ms | 372 ms |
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

- **What a browser would search for is refused**, since that sends the whole
  address to a search engine, scheme or not: a site that doesn't parse, a
  port that is no number up to 65535, a name ending in `.invalid`, and
  numbers that are no IP address. Otto doesn't try to tell a search from the
  page it gets: a sign-in page carries the whole address in its query too,
  so the reply just says where the address led.
- **A name and password in an address are refused**, with the advice to sign
  in on the page.

# Which tab

`go` without a tab replaces what shows, so it has to be what the caller means.

- The tab showing when the line begins is remembered, and when another shows
  after the waits for a turn and for the user, nothing is loaded.
- A tab that changed since the session's last action in the window
  (`tabChanged`, see [what a session is told](/design/chromium-and-canvas.md))
  isn't replaced either.
- Both refusals name the two tabs, and `go <url> in <tab>` is the way to
  insist, or `look` or `tabs`, after which the session knows what shows. The
  tab a line leaves showing is remembered with its reply, so that a switch
  right after it isn't taken for its own.

The window is looked at again after every wait, for being minimized or having
a dialog over it.

# The address bar

- **Finding it.** A Chromium browser gives its controls the class names of
  its source (`AXDOMClassList`: `OmniboxViewViews`, `ReloadButton`) and
  Safari gives its own identifiers, the same in every language; Chrome in
  German was tried. A field in a side panel or a page is passed by. For a
  Chromium browser without that class, any field that `AddressBar.holds`
  takes will do. Other browsers, such as Firefox, are refused.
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
  menu item for ⌘T opens a tab in the background, pressed only once the
  window has the app's keys, since the tab goes to the window that has them.
  It is there when another tab shows and the bar holds still, whatever new
  tabs open with.
- **Sending it once.** The browser has taken the address when the bar holds
  something else, the reload button says something else, there is another
  page, or there is a tab more. After 800 ms without any of that it is sent
  again, as after a window comes back from the Dock, when the first Return
  is lost. A browser that is busy answers late or not at all; that is no
  sign either way, so it is asked for up to 3 s and then nothing is sent
  again. A second ⌥Return would leave a second tab, so it is sent only when
  the tabs can be counted.
- **Leaving it.** When the line ends before the address was sent, stopped by
  the user or refused, the bar gets back the text it held.

# Keys

Return goes to the window that has its app's keys, so in Chrome the window
is made that one first, as `key` does it (`AXMain` and `AXFocused` set on the
window). Focusing the bar in a window that doesn't have the keys is what
brings Chrome to the front, so the order matters. SkyLight's focus records,
which a file dialog takes, did nothing for one of two Chrome windows.

Return is posted only while the window has the keys and the bar the focus:
anywhere else it could press a button of the page. The window that had the
keys gets them back at once, and is the first of the browser's windows again.
When the user works in another window of the browser the step waits for a
pause of theirs and borrows its keys, by the same rules as other keys
([several agents](/design/several-agents.md)); `go` in Safari needs no keys and
borrows none. It takes a turn with the mouse and keyboard, so that two
sessions don't load into each other's windows.

Since the front isn't taken, both lines work while agents are kept to the
background only.

# What the reply says

What came of it is told from the page's element, its address, what the
browser says of loading, and in Chrome the address bar, which shows the
address asked for until the page is there (`PageVerdict`).

- **Loaded**: `= loaded "Title" at <address>`, where a redirect ended, and
  then the one asked is named too. It takes another page element than
  before, or the same page at the address asked for with another `#`. A
  change of address in the old page, by its own script, and a sleeping tab
  that wakes up are not it.
- **Loading**: after 1.5 s, `= loading <address>; …`. The action goes on, for
  10 s at most, and a line that reads waits for it; `~` says when the page
  has loaded (`pageLoaded`). Safari says in the identifier of the page's view
  whether it is loaded.
- **Stayed**: `= sent <address>, but the tab is still at …`, for a download,
  an answer without a page, or an address another app opens. Said only when
  nothing loads any more: in Chrome when the bar shows the old page again and
  the reload button says what it says at rest, which is learned for each
  browser process, since its words are the user's language. For `open` in
  Chrome the tab it opened closes again, and the line says that.
- **Didn't load** fails the line. The browser's own error page has an address
  of its own (`chrome-error:`, `safari-resource:/ErrorPage`), and what it
  says is given: in Chrome its code, which is never translated, in Safari
  its text. An answer such as 404 with a page of its own is a page like any
  other. Safari shows nothing at all for an error without a page, which
  reads as loaded without a title.
- **A dialog in the way**, such as "Leave site?", fails the line with the
  dialog's text and buttons, and is left as it is; so does one that was open
  before. One that a page shows once it has loaded is added to the reply, or
  comes as `~` after it. A dialog counts for the window its middle lies in:
  one that says it is a dialog, or as Chrome draws a page's message, a window
  of no kind that has the keys. Safari shows such a message in place of the
  page. The keys go back to the window that had them, except from Chrome's
  "Leave site?", which holds all of Chrome's windows until it is answered; the
  line says so. A page's message brings Chrome to the front, and the front is
  given back.

# What it doesn't do

- **A minimized window** loads nothing in either browser. The line says so and
  names `window restore`.
- **Chrome with its find bar open** gives accessibility the find bar in place
  of the window, so the address bar isn't there. The line says to close it.
- **A window without an address bar**, such as a web app's, is refused.
- Edge, Brave, Vivaldi and Arc weren't installed to try. Vivaldi and Arc draw
  controls of their own, and are refused if they show no address bar.

# On Linux

`LinuxNavigation`, `BrowserWindow` and `TabVerdict`. Chrome's address bar
takes no text through accessibility there, and no key reaches an app that
isn't in front, so the Mac's way isn't open. What is instead rests on [what
the browsers take](/research/browser-addresses-on-linux.md).

- **`open`** runs the browser's own program with the profile the running one
  has open, as `launch <url>` does. It stays in the background in both
  browsers. The browser puts the tab in the window it used last, so another
  window that is named is refused; a private window's `open` lands in an
  ordinary one, which the reply says. A Chrome without an accessibility tree is
  [asked for it](/design/chromium-and-canvas.md) first; `open` also works where
  none comes, and the reply can then give only the window's title.
- **The front in KDE.** KWin gives a browser the front up to a moment after it
  was handed an address, where Sway and GNOME leave it. `FrontWindow` notes the
  window that had it, waits up to 0.6 s for KWin's switch and brings that window
  forward again before the reply, for `launch <url>` and `go` in Firefox as
  well. Later would take the front from the agent's next line. Otto's own marker, which KWin gives the
  focus for an instant when it comes up, doesn't count as that window. 37 of 40
  lines ended with the user's window in front; the browser shows in between.
  Otto's driving panel sometimes [keeps KWin's focus](/research/implementation-notes.md)
  for seconds, though; the window before it isn't known then, and the browser stays
  in front, which is probably what the other three were.
- **`go` in Firefox** sets the bar and presses the row below it that return
  would take, in the background. The row must load just the address asked for:
  its address is compared, and one without an address counts only with a
  page's icon, since a search has the engine's. Neither depends on the
  language. If no such row comes, nothing is loaded and the bar gets back what
  it held. Firefox lists none in a window that isn't on the screen, so there
  `go` is refused and names `open`.
- **`go` in Chrome** takes the real keyboard, in a turn: the window comes
  forward, Ctrl+L, the address and a space, and return only once the bar holds
  just that and the window still has the keyboard. It is refused, naming
  `open`, for an agent kept to the background, where the desktop hasn't allowed
  real input, and in a Chrome that gives no tree even when asked, where the bar
  can't be checked. The key has to be named as the desktops' input names a
  character (`U006C`, not `l`): GNOME's and KDE's don't know the plain letter,
  so until 3.1 the shortcut was never sent there and `go` always failed.
- **What came of it** is told as on the Mac. Firefox gives its own error page
  the address asked for, so it is known by what the page is made of together
  with what the site button in the toolbar says: a website can copy the first,
  not the second.
- **Whose tab it is.** The tab that shows when the line replies is the one the
  session left. One that comes up while the window still settles is someone
  else's, so the next `go` without a tab doesn't replace it. After other
  actions, such as a press on a link that opens a tab, the tab showing once the
  window is still counts: whether the press or the user brought it up in that
  moment can't be told.

10 each in Sway with another window in front (Chrome 159, Firefox 161):[^linux]

| | Median | Worst | Front |
|---|---|---|---|
| Chrome, `open` | 202 ms | 218 ms | stayed |
| Firefox, `open` | 263 ms | 286 ms | stayed |
| Firefox, `go` | 291 ms | 332 ms | stayed |
| Chrome, `go` | 1033 ms | 2794 ms | goes to Chrome |

In KWin and GNOME Shell `open` in both and `go` in Firefox were tried and
work. `go` in Chrome was tried there for 3.1, in a Chrome started without the
flag, four loads in GNOME and two in KWin: 0.4 to 0.6 s each. A tab that changes while the line runs is refused in the code, which no
trial hit; one that changed before the line was.

# Measured

20 loads each, the test app in front, a key every 4 ms typed into it:[^measured]

| | Loaded | Front lost | Keys lost | Median | Worst |
|---|---|---|---|---|---|
| Chrome, `go` | 20 | 0 | 0 | 132 ms | 223 ms |
| Chrome, `open` | 20 | 0 | 0 | 202 ms | 244 ms |
| Chrome, `go` in a second window | 20 | 0 | 0 | 231 ms | 249 ms |
| Chrome, `open` in a second window | 20 | 0 | 0 | 254 ms | 395 ms |
| Safari, `go` | 20 | 0 | 0 | 233 ms | 311 ms |
| Safari, `open` | 20 | 0 | 0 | 513 ms | 597 ms |
| Safari, `go` in a second window | 20 | 0 | 0 | 329 ms | 653 ms |
| Safari, `open` in a second window | 20 | 0 | 0 | 606 ms | 684 ms |

In a second window the browser's focused window and the order of its windows
were the same after every load. Chrome stopped for 2.2 s in the middle of an
`open`, at 14 moments from 30 to 355 ms after the line was sent, opened one
tab each time.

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
[^linux]: The Linux half against Chrome and Firefox
