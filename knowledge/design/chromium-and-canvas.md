---
type: Design
title: Chromium apps and text recognition
description: How the harness reads Electron, CEF and Chrome apps (switching on their hidden accessibility trees), browser windows, tabs and address bars, runs a throwaway browser instance, and works with content that has no tree through text recognition and points in pictures.
tags: [design, m6, electron, chromium, cef, ocr, canvas]
status: stable
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-07T15:00:00Z }
sources:
  - id: roadmap
    resource: /plan/roadmap.md
    title: Roadmap, M6 decisions
  - id: acceptance
    resource: /research/m6-acceptance.md
    title: M6 acceptance run
  - id: waking
    resource: /research/waking-chromium-on-linux.md
    title: Asking a running Chromium app for its tree on Linux
---

# Hidden trees

Chromium-based apps build their accessibility tree only when an assistive
app asks. The helper recognizes them by the framework in their bundle:
`Electron Framework` (VS Code, Slack…), `Chromium Embedded
Framework` (Spotify) or a Chromium browser framework (Chrome, Edge, Brave,
Arc…).

The first time an agent reads or acts on one, the helper:

1. reads the first window; 40 nodes or more means the tree is already on
   (VS Code switches it on for any assistive client);
2. otherwise sets `AXManualAccessibility` on the app, waits up to 2 s for
   the tree to grow, then tries `AXEnhancedUserInterface` the same way;
3. reports `treeEnabled` ("Switched on Slack's accessibility tree…") or,
   when neither worked, `treeHidden` with the fix: launch the app again with
   `arg=--force-renderer-accessibility`.

Chromium browsers (Chrome, Edge, Brave, Arc…) show their toolbar and tabs to
any client, so a window's node count says nothing about the page. For them
the helper looks for the page (`AXWebArea`) in **the window the call is
about**. While that is empty or missing, the helper sets
`AXManualAccessibility` and `AXEnhancedUserInterface` and waits up to 2 s for
the page's elements; Chrome 157 to 159 on macOS 27 build them only after the
second ([#103](https://github.com/TheRogue76/macos-harness/issues/103)). It
reports `treeEnabled` when the page appears. `launch` adds
`--force-renderer-accessibility` to Chromium browsers and CEF apps when it
starts them, so their pages have a tree from the start.

**When a page counts as missing (3.0).** `treeHidden` was a false alarm in
2.x whenever something stood in front of the page: the check read the app's
focused window, which is the sheet while a file dialog is open, found no page
there, waited 4 s and advised quitting the browser. Now:

- Only the window named by the call is looked at, and what can't hold a page
  (sheets, menus, lists, buttons) isn't looked into, so a dialog with
  hundreds of files doesn't use up the look.
- A dialog or a file panel is none of this. Another window with neither a page
  nor tabs nor a toolbar, as one that a page opened, is asked for its page like
  any other, but nothing is said when it has none.
- A browser started with `--force-renderer-accessibility` gives every page, so
  an empty one is blank or still loading: no wait, no notice.
- In a browser that has given a page before, an empty one gets half a second
  and is mentioned only once it has been empty for 2 s.
- The notice says what is so and to look again or work from pictures, once for
  each session while it lasts. It never advises quitting the browser: it is the
  user's.

A page that is there costs one look at about sixty elements, at most every 3 s.
`flows/chromium/chrome-started-by-hand.yaml` starts Chrome without Otto's
flags and reads it behind a file dialog.

`tabs` lists a browser window's tabs in order, each a ref
with its title (tab buttons: `AXRadioButton` with subrole `AXTabButton`,
outside the page), marks the one showing (`AXValue` 1), and gives the page's
address from its web area's `AXURL`. An agent had used `osascript` to find
and switch tabs, and reloaded the wrong one when the user opened a tab and
the numbers shifted ([#141](https://github.com/TheRogue76/macos-harness/issues/141)).
Switching is `tab`, a press on the tab's ref, which keeps every guard and lasts
while the tab is open, wherever it moves. Other tabs' addresses would need
AppleScript (an Automation permission prompt per browser), so they're left
out.

`tabs` also names the window's **profile** (3.0) when the browser does: a
browser with several puts it at the end of the window's title, `Inbox - Google
Chrome - Work`. A browser with one profile says nothing, and neither does
Safari in its title.

On Linux the profile is in the window's name in AT-SPI (`… - Google Chrome -
Work`) and not in the title the compositor gives. A window whose title hasn't
changed since the second profile was made names none yet.

What a Chromium browser draws as pages of its own around the one showing is
never taken for the page (3.0): while the address bar's suggestions are open
they are an `AXWebArea` at `chrome://omnibox-popup.top-chrome/`, which `tabs`
gave as the page's address. Hosts ending in `.top-chrome` are left out.

`find`'s answers named the place of everything in a Chrome window, its toolbar
included, as `in group "<page title> - Google Chrome"`, since a group with the
window's own title holds all of it. A group named like its window is no place,
and is left out (3.0). That was the wrong "in group" an agent had reported.

In a browser window (one with an `AXWebArea`), a `wait` for text counts only
matches inside the page: an agent's wait for a word on a settings page
returned at once because the address bar's URL contained it
([#139](https://github.com/TheRogue76/macos-harness/issues/139)). When the
text is only in the toolbar, tabs or address bar, the timeout says so with a
`toolbarOnly` notice. `find` lists matches in the page first and gives the
same notice when every match is in the toolbar. An element named by role or
identifier is searched for in the whole window as before, and so does text with role `window`: the
window's title is its own, and Electron apps like VS Code have a web area,
so flows waiting for a VS Code window by title timed out from 1.3 on
([#191](https://github.com/TheRogue76/otto-harness/issues/191)).

Reading a page took agents many calls
([#180](https://github.com/TheRogue76/otto-harness/issues/180)), so:
`read page` reads just the window's first
`AXWebArea`, without the browser's controls; `find` orders the page's
matches as they appear on screen (rows top to bottom, tops within 4
points making one row, left to right), since web trees often differ from
what's shown; and `read` runs a group with no label around one line of
inline text into its neighbours' line, since a web mail page wraps
highlighted search words in such groups and a sentence came back in four
pieces. Only groups whose frames show one line count: without frames a
group might be a block, like a feed post's text, which must keep its own
line.

Agents couldn't tell where a URL went or keep hold of a browser window
([#182](https://github.com/TheRogue76/otto-harness/issues/182)), so: `launch <url>` in
a running browser ends with an `opened` notice naming the window and the showing
tab's ref (read from the focused window 0.6 s after opening); a launch in a named window makes that
the browser's main window first, since browsers open URLs in their last active window; `window`
(`-w`) takes part of a window's title as well as an ID, which the client turns
into an ID with `windows`, exact titles first, refusing when no window or several match,
since IDs don't survive a restart. With URLs to open, `launch` uses the running copy's own
bundle, and refuses when several copies of the app run (the user's Chrome beside a throwaway
one), since macOS picks which copy opens them. The refusal says how to open an address in the
window meant: name the window and write `go <url>` or `open <url>`. `tabs` reads the tab strip until two reads
250 ms apart agree (up to a second), since Chrome kept listing a tab it had just closed.

Once a browser's page has shown its elements, the helper looks for it again
at most every 3 s, since an agent found the page empty again later the same
day in a browser it hadn't started with the flag: Chromium can turn renderer
accessibility off again when no client uses it. When the page has emptied, it
sets the attributes again
([#135](https://github.com/TheRogue76/macos-harness/issues/135)). Electron
apps aren't looked at again: a small window there can have few elements
anyway. An Electron or CEF app that keeps its tree hidden gets `treeHidden`
with the flag it needs, and the advice to ask the user before it is quit.

It switches the tree on automatically.[^roadmap]

On Linux `launch` adds `--force-renderer-accessibility` to Chromium and
Electron apps (a binary beside `icudtl.dat` and V8's snapshot, or a launcher
script that starts one). One that was started otherwise gives a single element
for its whole window: no toolbar, no tabs, no page. It is asked for its tree
(3.1): `HiddenTrees.wake` reads the attributes of the window
(`Accessible.GetAttributes`), which has Chromium build the trees of all its
windows and keep them ([what was measured](/research/waking-chromium-on-linux.md)).

- Only the window a call is about is asked, only when it has nothing in it, and
  only in an app whose program is Chromium or Electron.
- It is waited for up to 600 ms, and then up to 1.5 s for something in the page
  it shows, since the toolbar comes first. `treeEnabled` says it was switched on.
- A window that gave nothing is asked again at each look, without the wait.

`treeHidden` stays for a window that gives nothing even so. Where the window
is empty it is said each time it is read, since an agent may forget what it was
told and otherwise sees only a title. For any other window with fewer than 10
elements that isn't a dialog, of an app started without the flag, it is said
once a session: the first look waits up to 2 s for the tree, or half a second in
an app that has given one before. The message names the way that is left, a
picture with `see` and then `click <x>,<y>`, or `find ocr` and `click ocr` for a
caller that gets no pictures. For a browser it adds that `open <url>` opens an
address, for another app to ask the user whether it may be quit and started
again.

With `OTTO_GLOBAL_ACCESSIBILITY=1` in the helper's environment (opt-in until
the Linux Control Tower has a setting) the helper turns AT-SPI's
`ScreenReaderEnabled` flag, which every app sees, on for at
most 3 s, once per app, and back off (`treeEnabled`). It does that only for a
window that gave nothing when it was asked, so for Chrome and Electron it has
nothing left to do. It wouldn't help Chrome 159 and Electron 39.8.8 either:
their programs don't hold the flag's name, only that of its interface.[^waking] Setting the flag through `org.a11y.Status` doesn't change
GNOME's saved `screen-reader-enabled` setting; `IsEnabled` alone doesn't wake
Chromium. GNOME Shell announces each change of the flag aloud ("Screen
reader on", "off"), and there's no quiet way to set it, which is why it's
opt-in and the notice says so.
CEF apps such as Spotify ignore both attributes; launched with the flag,
Spotify exposes over 4,000 nodes.[^acceptance] The flag can be passed
as `launch arg=…`.

Chromium trees reach some elements by two paths. Searches and listings
count an element once (by identity), so selectors don't report false
ambiguity.

# The address bar

An address `set` or typed through accessibility stands in the address bar and
the page stays as it is until return, so neither counts as done: the action is
`unverifiable`, with an `addressNotLoaded` notice that names `key return`
and the lines that do both, [`go` and `open`](/design/browser-addresses.md). A background `key return` then loads it, in Chrome and in
Safari, without bringing the browser forward, but not in a minimized window; see
[address bars in the background](/research/address-bars-in-the-background.md).

In Chrome that holds for a value that is set, not for a text that is inserted
at the cursor. So `type` in an address bar sets the bar's whole value, with the
text in place of what is selected in it, and puts the cursor after it. A
completion the browser had offered is selected, so it goes as it does when it is
typed over. One that it offers after a set or a `type` is taken away, since
return would load it instead of what was asked; a space after the address keeps
it away. The notice names what the bar holds then, not the text that was
typed, and an emptied bar gets none.

The bar is a text field with a toolbar above it and no page: a field in a
toolbar that a page draws has the page above it as well. Only Chromium browsers
and Safari are known; Firefox's address bar isn't, and a text put there reads
as done.

## On Linux

Firefox's address bar takes a text through accessibility and Chrome's takes
none (3.0):

- A text `set` or typed in Firefox's only stands there, as on the Mac, with the
  same `addressNotLoaded`. A `press` on the first row of the list below the bar
  loads it in the background; `key return` does too, with the real keyboard,
  so it brings the window forward. Firefox completes an address it knows, and
  either would load that instead of what was asked: the notice then says that
  the browser completed it, and its `launch` keeps the address that was asked.
- In Chrome a `set` or `type` is refused before anything is sent, naming
  `launch <url>` and the keys that work: `key ctrl+l`, `key ctrl+a`, `type real`
  and `key return`. A click on the bar followed by `type real` lost the text.

The bar is known by a toolbar around it and no page, as on the Mac, in the
browsers known by the name of their program.

# Tabs in Safari

- **Closing.** A tab of Safari's shows no Close button to accessibility, but has
  an action that does the same: `Name:close tab … Selector:_closeButtonClicked:`.
  Its name is in the user's language, so it is known by the selector. It closes
  that tab whichever shows and without the front or the window's keys, which
  File > Close Tab would need, so Otto uses it (`TabClosing`). The tab counts as
  closed when it is no longer among the bar's tabs and the others are.
- **A page that asks first** ("Are you sure you want to leave this page?") is
  shown by Safari, which comes forward with a dialog. The front is given back,
  the dialog is reported with its buttons and left open. While it is open the
  page and what holds it answer accessibility only after 1.5 s each, so the
  dialog in front is looked for before anything in the window.
- **One tab.** Safari has no bar of tabs then. `tabs` gives the one, under the
  window's ref, when the window has an address bar.

# The focus in a page of Safari's

Telling an element of a page to take the focus (`AXFocused`) brings Safari to
the front within a few milliseconds, whatever the element is. It is WebKit that
does so: the same in Chrome leaves the front alone, also in a window that
doesn't have the keys. Up to 2.4.0 `set` and `focus` did that and left Safari in
front. Setting only the value is no way out, since a page's field takes none
without the focus. What Otto does while another app is in front
(`BackgroundFocus`):

- **A text field** gets its cursor set (`AXSelectedTextRange`, to where it is
  already). WebKit focuses the field with it and leaves the front alone. It
  works in inputs of every kind tried (text, email, number, password, search,
  telephone), text areas, editors and fields in a frame.
- **Anything else**, such as `focus` on a link, a checkbox or a button, has no
  such way. A pause in the user's typing is waited for, and the front is given
  back as soon as it is taken: it was away for about 21 ms, 51 at worst. A
  `press` focuses these too, without the front, so `focus` on them is seldom
  needed.
- **`type` and `key`** without an element go to the one with the focus. Safari
  names none while it isn't in front, but the field itself goes on saying that
  it has the focus, so it is looked for in the page. Keys posted to Safari reach
  it there; text inserted through `AXSelectedText` doesn't, in front or not.
- **A pop-up** opens a menu that takes the user's keys until it closes, though
  its app stays behind: of 150 keys typed meanwhile about 88 were lost. So
  `select` with an option waits for a pause in the typing first, as a
  right-click does.

Measured with a key typed into another app every 4 ms, 20 runs each:

| Line | Front away | Keys lost |
|---|---|---|
| `set` on a field, on an editor; `focus` on a field; `type` | never | none |
| `focus` on a link | 21 ms, 51 at worst | 76 of 3,000 |
| `focus` on a checkbox | 21 ms, 25 at worst | 70 of 3,000 |
| `set` and `focus` in Chrome | never | none |

The typed keys were posted by the test, which Otto doesn't take for the user's,
so the two lines with losses show what happens without the pause.

# What a session is told of a browser's window

Each is said when it is true, once per situation, to the session it is about.
A call carries at most one of them and of the notices on hidden pages. When the
call fails, or its answer has no place for notices (`tabs`, a bare `wait`), the
session is told with its next one.

- **`tabChanged`**: the tab showing isn't the one that showed after this
  session's last action in the window. Remembered by the tab's element, when
  an action has ended, so a tab the action itself opened is no surprise.
- **`coveredPage`**: other windows hide all of the browser's window. A page
  nobody sees stops drawing: Chromium goes by whether the window is covered, unless it was started
  with `--disable-backgrounding-occluded-windows`, as `launch` does. Told by
  subtracting the frames of the normal windows in front of it; once while it
  stays covered, and again after it has shown.

On Linux:

| | |
|---|---|
| `tabChanged` | as on the Mac. The tab is taken from the last read while the action's window settles, so one the user switches to in that time counts as the action's |
| `treeHidden`, `treeEnabled` | as above; `treeHidden` each time an empty window is read |
| `coveredPage` | not told: only Sway's code knows what is in front of a window. It would be true: a Chrome page fully covered in Sway drew no frame in 3 s, against about 60 a second while it showed. Its timers ran on, its tree went stale and `visibilityState` still read `visible` |
| `userInWindow` | doesn't arise: there are no background keys, and the real keyboard is taken in turns |

# A browser of the agent's own

`launch new` starts another copy of an app that's already
running, and the reply gives its pid to name as the app (`-a 97121`). With a
temporary profile, that's a Chrome with no sign-ins, beside the user's:

```yaml
- do: >-
    launch new arg=--user-data-dir=/tmp/macos-harness-chrome-profile
    arg=--no-first-run arg=--no-default-browser-check arg=file:///…/page.html
  app: Google Chrome
  as: test-chrome
```

Later steps say `app: test-chrome`. `do: quit` with that app and `if_launched:
true` quits that copy only. On
GitHub's runner, launching a second Chrome never completed, so that flow is
local only; any launch now gives up after its timeout plus 15 s.

Electron apps take the same treatment: VS Code with its own
`--user-data-dir` and `--extensions-dir` is a second instance beside the
user's, with no account or workspace of theirs
(`flows/chromium/vscode-background.yaml`). Such an instance is launched
behind the user's windows, and Chromium backgrounds a window that is
completely covered, which delays or swallows the effects of background
clicks and scrolls ([S9](/research/s9-background-clicks.md)). So `launch`
adds `--disable-backgrounding-occluded-windows` whenever it starts a new
process of an app built on Chromium, Electron or CEF (the same engine check
as hidden trees); `launch idle` leaves it off
([#34](https://github.com/TheRogue76/macos-harness/issues/34)). Apps the
user started themselves keep their own behaviour.

`flows/chromium/chrome-background-clicks.yaml` clicks links in a throwaway
Chrome that rebuild the page under the pointer: such clicks crashed Chrome's
renderer while background clicks stamped event field 58
([S9](/research/s9-background-clicks.md),
[#37](https://github.com/TheRogue76/macos-harness/issues/37)).

# Text recognition

For text the tree doesn't have (canvases, a hidden tree, rendered
images):

- `find ocr Play` reads the window's pixels with Vision
  (accurate mode, no language correction) and returns each match with a
  click point. When the text is part of a longer line, the point is that
  text's own box, not the line's. The matches come with points to click, not
  refs. Vision
  sometimes gives no box, or an empty one, for part of a line, so the
  line's own box stands in and no match comes back at 0,0; OCR lines are
  printed whole, since there's no element `read` could give in full
  ([#186](https://github.com/TheRogue76/otto-harness/issues/186)).
- `click ocr "Play"`, and the same with `hover`, `drag` and `scroll`, acts on that point,
  preferring a line that is exactly the text, and list the places instead
  of guessing when there are several. `press` and other accessibility
  actions refuse OCR text.
- `expect ocr "Total"` checks drawn text.
- `wait ocr Ready` reads the window again until the text appears. A pass over a large window takes
  seconds, so it doesn't start one the last pass says won't finish within
  the timeout. On a timeout it returns the lines its last pass read
  (`lastRead`), so an agent sees what's there instead, such as an "Access
  Temporarily Blocked" page
  ([#104](https://github.com/TheRogue76/macos-harness/issues/104)).

It reads labels and running text well and single glyphs in round buttons
poorly (Calculator's digit keys).

On Linux desktop apps, as on Android, the window's pixels come from the
compositor (the same capture as `see`) and Tesseract reads them
(`tesseract` on the `PATH`, sparse-text mode, words grouped into lines);
matches are in the window's points, and the rest works as above. Without
Tesseract, the error says which package to install. `flows/fixture/ocr.yaml`
waits for, checks and clicks drawn text on Sway in CI, which installs
`tesseract-ocr`; Mutter's job skips it, since nothing captures there, and
KWin's does too, since KWin can't take screenshots without a GPU (see the
platform quirks). It passes in a headless KWin on a machine with one.

On macOS, Vision's text recognition leaves out a lone digit: in the test app's
window it reads "Count" and never the number at the other end of its row, at one
pixel a point or two, so `expect ocr "Count 0"` can't pass there. Tesseract
reads the row whole, which is why `flows/fixture/ocr.yaml` is for Linux.

# Points on a canvas

What has neither a tree nor text is reached by `see` and then a point of that
picture ([points](/design/lines.md)). For a small target a picture of the
element that holds it (`see <el>`) is the way to more pixels.

[^roadmap]: Roadmap, M6 decisions
[^acceptance]: M6 acceptance run
