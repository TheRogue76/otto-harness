---
type: Design
title: Actions and safety rules
description: How agents act on apps (AX first, background keys second, real mouse and keyboard last with guard rails), how targets are chosen, what an action reports back and when, who waits for its window, the focus, typing and real-input guards, key combinations on any keyboard layout, stops, drags into other windows, menu bar extras, file dialogs and the clipboard.
tags: [design, m2, m3, actions, real-input, safety, mcp]
status: stable
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-06T19:15:00Z }
sources:
  - id: acceptance
    resource: /research/m2-acceptance.md
    title: M2 acceptance run
  - id: m3
    resource: /research/m3-acceptance.md
    title: M3 acceptance run
  - id: s4
    resource: /research/s4-background-input.md
    title: "S4: background input"
  - id: one-timing
    resource: "Step 4 of 3.0 on the development Mac (macOS 27.2), on mains, 26 December 2026: the dev helper built from 2707387 and then from the step's branch; each call 20 times, 1.2 s apart, on the test app and on a page in a throwaway Chrome, as commands and through one open `otto mcp`; `flows/fixture` three times each; real clicks as separate commands with the app in front read every 20 ms"
    title: The one timing, before and after
  - id: heldlinux
    resource: "Steps and spoken requests with Ctrl, Alt and Space held on a stand-in keyboard, and scrolls in a made-up chat page, in private desktops with GNOME Shell 50.1, KWin 6.6.7 and Sway, Chrome 159, 27 and 28 December 2026"
    title: Held keys and scrolls on Linux
    author: claude-code/claude-opus-5-6
  - id: linux-timing
    resource: "The Linux half of step 4 of 3.0, 26 December 2026: debug builds of 07a5707 and of the finished change, each with its own helper, in a private headless Sway desktop on Ubuntu; the GTK 4 fixture and a local page in a throwaway Chrome; `otto` as commands and one open `otto mcp`"
    title: Linux, before and after
    author: claude-code/claude-opus-5-6
---

# Lines and requests

An agent, a script or a flow writes [lines](/design/lines.md), and the
client turns each into a request of the helper's. The requests keep names of
their own, which this note and [the journal](/design/journal-and-policy.md)
use where they speak of what the helper does:

| Lines | Request | Does |
|---|---|---|
| `press`, `focus`, `select`, `scroll-to`, `type`, `key`, `paste` | `act` with that action | Acts on one element, or on the keyboard focus for `type`, `key` and `paste` |
| `set <el> <value>` | `act` with `set-value` | [Sets any control](#setting-any-control) |
| `select <el> <option>` | `act` with `select` and `option` | [Chooses an option](#choosing-an-option) in a pop-up button, menu button or combo box |
| `choose-file <path>` | `act` with `choose-file` | [Answers an open file dialog](#out-of-process-file-panels) |
| `click`, `hover`, `long-press`, `scroll`, `swipe`, `drag` | `pointer` | The mouse, on an element's visible center or a point: clicks and scrolls try the background first, the rest use the real mouse |
| `menu`, `menus` | `menu-select`, `menu` | The menu bar, or with `extras` the app's menu bar extras |
| `window <what>` | `window` | Window management |
| `go`, `open` | `navigate` | [Sends a browser to an address](/design/browser-addresses.md) through its address bar |
| `launch` | `launch` | Starts an app (background by default) and waits for its first window; the presets (`appearance`, `language`, `locale`) apply to that app only, as launch arguments, so an app that's already running gets a `launchArgumentsIgnored` notice ([#22](https://github.com/TheRogue76/macos-harness/issues/22)). It opens files and web addresses, which a running browser shows in a new tab, so a page is one line ([#112](https://github.com/TheRogue76/macos-harness/issues/112)) |
| `quit` | `quit` | Asks it to quit; says when it's stuck on "save changes?" |
| `wait` | `wait` | Looks until an element appears or disappears, or, naming none, until the window holds still |
| `look`, `find`, `read`, `see` | `snapshot`, `find`, `read` and `collect`, `screenshot` | Reading |

# Choosing the element

A line names an element by a ref (`k12`), by a text its label or value holds, by
a role and such a text, or by its identifier, and `exactly` asks for the whole
label ([naming an element](/design/lines.md)); the last three are selectors. With
several matches, one called just that wins, in view or not, over those called
something longer: `press "Delete"` never presses "Delete All" while there is a
"Delete" further down. Only a control that holds a value may still be the one
named by the text beside it, as the field "Email address" is by the text
"Email", when nothing called just that can be acted on. Then visible ones win,
then actionable ones, then exact matches. Still ambiguous means an
error listing the candidates with refs, never a guess.

On the Mac a selector is matched in one read of the window: up to 8,000
elements, 80 deep, within 5 s, a long table's rows out of view read last.
The "before" picture an action diffs against comes from the same read,
cut down to what its own read would have held (3,000 elements, 60 deep,
1.5 s counted over the elements it keeps, rows out of view left out), so
the window is read once where it was read twice, and the changes reported
are the same. `act` and the target of `pointer` do this; a drag's
destination (placing the target may have scrolled the window), refs, the
focused element, text recognition and a simulator's screen read as before.
Linux always read once. Why and what it saves: the
[comparison with Skyfall](/research/skyfall-comparison.md).

Refs are a letter plus a number. The letter changes on every helper launch
and numbers never repeat within one, so a stale ref fails ("from before the
helper restarted") instead of hitting another element.

A ref in a call that names no window targets the window that holds its element
(its `AXWindow`), not the app's focused window, whatever the line. The window
decides
the claim, the before-and-after diff and the outline drawn on screen, so
typing into a document behind another one used to mark and diff the one in
front ([#7](https://github.com/TheRogue76/macos-harness/issues/7)). Elements
whose `AXWindow` isn't one of the app's windows (context menu items, sheets)
keep the focused window.

# How actions run

1. **AX:** `AXPress` (or Confirm, Pick, Open; ShowMenu only for menu and
   pop-up buttons, since on anything else it opens a context menu, as on a
   Chrome web button that didn't list `AXPress`,
   [#30](https://github.com/TheRogue76/macos-harness/issues/30)), set `AXValue`,
   `AXFocused`, `AXSelected`, Increment/Decrement, `AXScrollToVisible`. `type`
   inserts through `AXSelectedText` when the element allows it, which works
   in TextEdit. Nothing is sent as keystrokes. In a page of Safari's `AXFocused`
   would bring it to the front, so the focus is given
   [another way](/design/chromium-and-canvas.md).
2. **Background keys:** `type` falls back to Unicode key events posted to the
   app's process; `key` always uses them. Key combinations follow the
   current keyboard layout (see Key combinations below); the cursor doesn't
   move. Characters the layout has no key for arrive too: "ä", CJK, emoji
   and decomposed accents reached an input, a textarea and a contenteditable
   in Chrome 157 (macOS 27.2, U.S. layout) by background and real keys, and
   its address bar through AX (`flows/chromium/chrome-typing.yaml`). A report
   of "ä" being dropped
   ([#106](https://github.com/TheRogue76/macos-harness/issues/106)) didn't
   reproduce, so after `type` or `paste` settles on a Mac field, its value is
   read back (secure fields aside), and a `typedTextMissing` notice names the
   characters it lacks, ignoring case, spaces and their order; text with
   returns or tabs isn't checked, since those act as keys.
3. **Background clicks and scrolls:** clicks, double clicks,
   right-clicks and scrolls, and `press` on an element with no AX action,
   first go to the window in the background through private SkyLight calls:
   the window is made key without being raised, then the events are posted
   to the app's process with the point inside the window
   ([S9](/research/s9-background-clicks.md)). The user's cursor, front app
   and key focus stay as they are, and nothing waits for the user. The step
   counts as done when the tree changed (elements scrolled out of view
   included: a `changedOutOfView` notice), a window opened or closed
   (untitled windows under 150 × 150 pt or 50 pt tall don't count: tooltips,
   and Chrome's 400 × 22 pt link status bubble, which opens on every link
   click and made a click that missed read as done), a context menu opened or,
   failing those, the window's pixels changed (`pixelsOnly` notice). The
   picture after the click is looked at again every 150 ms for up to 0.5 s
   until it differs, then once it holds still, since a page drew a click's
   result (an editor opening) after the tree had settled and the click read
   as unconfirmed ([#137](https://github.com/TheRogue76/macos-harness/issues/137)). The
   picture before the click is taken once the window stops redrawing after
   the focus record, and two kinds of pixel change don't count: a strip 3 px
   wide or less (a blinking caret), and the window turning from its inactive
   to its active look, which the click itself can cause (told by its close
   button changing color). Without those, TextEdit's text view read as
   clicked every other time and its clicks were lost
   ([#32](https://github.com/TheRogue76/macos-harness/issues/32)). The route is skipped while the user has it
   turned off in the panel's settings (a `backgroundOff` notice; see
   [Control Tower](/design/ui-control-tower.md)), and for held keys, `real`,
   drags, hovers, targets not on screen (they need scrolling
   into view), simulators and Android, and when any of the
   private calls doesn't resolve on this macOS, so a macOS without them
   only loses this rung (unit tests make them look missing through a
   task-local hook in `SkyLight`). A window on a Space that isn't showing
   takes the route too, since the window server delivers its events there
   ([S10](/research/s10-other-spaces.md),
   [#50](https://github.com/TheRogue76/macos-harness/issues/50)), and so does one that moved to another
   Space after it was resolved: the route asks the window server where the
   window is rather than trusting the mark made when it was resolved, and
   reading a list tries a failed scroll once more after a pause before stopping
   with `stuck`, after a user switching desktops stopped one mid-run
   ([#51](https://github.com/TheRogue76/macos-harness/issues/51)). A right-click waits
   until the user stops typing and takes a menu turn, because the menu it
   opens takes key focus until it closes.
4. **Real input:** mouse and keyboard events posted at the HID level, so
   they move the user's cursor and go to the frontmost app. Used by
   the pointer's lines and by `press` on an element with no AX action (at its visible
   center) for clicks on text inputs and in sheets (a `backgroundSkipped`
   notice) and when the background events couldn't be sent
   (`backgroundNoEffect`); for drags, hovers and held keys; and by `click real`,
   `type real` and `key real`. See the guard rails below. Before `press`
   falls back to a click, it hit-tests its visible center (`ClickTarget`):
   the element there must be the target, inside it, or one of its
   containers, else the press is refused, naming what covers it. Without
   this check a press on a web page clicked an overlay covering the element,
   and an agent triggered an action nobody asked for
   ([#178](https://github.com/TheRogue76/otto-harness/issues/178)).
   Background keys go to the app's focused window, so when the action names
   another window, `key`, typing without a field and `paste` first set that
   window's `AXMain` and `AXFocused`, and refuse when it doesn't become
   focused within 0.5 s, instead of sending the keys to another window
   ([#179](https://github.com/TheRogue76/otto-harness/issues/179)). `window
   activate` falls back to activating the app through `NSRunningApplication`
   when raising and focusing through accessibility didn't bring the window
   in front (some apps refuse `AXRaise` with -25205). `select` reads
   `AXSelected` back: SwiftUI rows can say it's settable and ignore it, and
   a row with neither that nor a press action is refused with its actions
   listed, pointing to `click`. After
   `type` or `paste` with no change in the tree, the field's own value
   decides: holding the text confirms it (`fieldHoldsText`), and a value
   that can't be read makes the result unverifiable (`fieldUnreadable`)
   instead of "No change seen", which a third-party app's sheet showed
   although all the text went in. A field whose parents don't lead to the
   window `find` reads gets an `outsideTree` notice
   ([#183](https://github.com/TheRogue76/otto-harness/issues/183)).

A background click that shows no effect isn't repeated with the real mouse
([#32](https://github.com/TheRogue76/macos-harness/issues/32)): it may have
worked out of sight, as a Catalyst list row whose effect is scrolled away
does (Catalyst, like iOS, lists only what's on screen, and the row's
highlight fades before the window settles), and repeating it did the action
twice. The result says `unverifiable` with a `backgroundUnconfirmed` notice,
and the agent repeats it with `real` if it didn't take. A right-click
that opens no menu in the background is the exception: it falls back to a
real right-click, since a right-click only opens a menu and repeating it
does nothing else. On GitHub's Intel runner a background right-click opened
no menu while the pointer rested on a hover target with its tooltip up, and
without the fallback the next step found no menu. Chrome shows its context
menu inside the window, beside the page (window › groups › scroll area ›
`AXMenu`, eight levels down), not as the app's own element, so the menu is
looked for there too, breadth first through the window's first 400 elements
without entering web pages; looking only at the app's children missed it,
and a background right-click without a diff fell back to the real mouse
([#38](https://github.com/TheRogue76/macos-harness/issues/38)). Targets known to
ignore background clicks skip the route instead and go straight to the real
mouse: AppKit text inputs (`AXTextArea`, `AXTextField`, `AXComboBox`, which
don't take the first click in an inactive window; TextEdit verified) and
anything inside a sheet (Catalyst alert buttons verified). A click on a point
uses the element the app reports there.
AppKit views that don't take a first click in an inactive app, such as
TextEdit's text view, always end up on the real mouse.

Where it works, from [S9](/research/s9-background-clicks.md): SwiftUI and
Catalyst content and VS Code (Electron) take background clicks,
double-clicks and scrolls, and Chrome's web content takes clicks; VS Code
opens no context menu for a background right-click, though the result
counts the changed selection as done. Catalyst alerts, which macOS
shows as sheets, ignore them, so their buttons need `press`. An effect
outside the window's view (a label scrolled away) reads as no change, so
the real mouse clicks a second time. An Electron or Chromium window that
other windows cover completely is backgrounded by Chromium and shows the
effect late or not at all; `launch` starts Chromium, Electron and CEF apps
with `--disable-backgrounding-occluded-windows` so the ones it launches
don't ([#34](https://github.com/TheRogue76/macos-harness/issues/34)). A background scroll posts each wheel
event through SkyLight only: posted through the public call as well, it
reached the app twice and went twice the distance asked
([#31](https://github.com/TheRogue76/macos-harness/issues/31)).

Before acting:
- Disabled elements are refused ("… is disabled, so nothing happened"),
  because `AXPress` reports success even when disabled.[^s4]
- `type` without a target refuses if the app's focused element sits in a
  different window from the one targeted. Focus lags behind a new window.
- `type` and `paste` without a target refuse when accessibility knows of
  no focused element, except with `real`: then the real keys go to the
  window wherever the caret is, with a `focusUnknown` notice. `key` sends
  either way, real or background, with the same notice, since a key
  combination goes to the app's focused window whatever has focus in it
  ([#136](https://github.com/TheRogue76/macos-harness/issues/136)). Pages whose
  tree accessibility doesn't have (before #103, a real click into a web
  field left the caret there unseen) needed it
  ([#107](https://github.com/TheRogue76/macos-harness/issues/107)).
- "Cannot complete" from AX (common when an action opens a modal) becomes a
  notice, not a failure.

# What an action returns

The performed step (`pressed button “7” (k10) via AX`), notices, then the
changes that showed by the time it answered (see [when an action
answers](#when-an-action-answers)). They are diffs of content and state,
not positions:
`~ k6 text "79" → "797"`, `+ k45 sheet "save"`, `- k12 button "OK"`,
`~ k53 checkbox "bold" off → on`. Windows that opened or closed are
notices. Toggles (Format › Bold) flip, so
read the change rather than assume.

When the tree shows no change, a Mac window's pixels are watched too, every
150 ms: for 0.5 s, or until they changed and then held still, within the
same cap. A popup on a page with no tree drew after the tree had settled,
so a screenshot right after the click showed the page before it
([#108](https://github.com/TheRogue76/macos-harness/issues/108)). Pixels
that ended up different add a `pixelsOnly` notice. Background clicks
compare pixels themselves, watching the same way, and skip this.

Every result of `act`, `pointer`, `menu-select` and `window` also says whether its
effect was seen ([#11](https://github.com/TheRogue76/macos-harness/issues/11)):
`confirmed` when the tree changed, a window opened or closed, or the pixels
changed; `unverifiable` for keys, menu commands, hovers and scrolls that
changed nothing in the tree (they can work without that: saving, copying,
tooltips, moving content into view); `noChange` for the
rest. An early reply never says `noChange`: with nothing to see yet it is
`unverifiable`, and says that the action was sent and nothing has shown. When it isn't confirmed, `suggestion` names what to try next, fitted
to the action and how it was sent. Elements scrolled out of view aren't
compared, so a press that changed one reads as `noChange`.

What the action itself was for is checked first; see the next section.

# When an action answers

Since 3.0 there is one timing, for the command line, MCP and flows alike,
with no option for another: **an action answers when its own outcome is
known, and whoever reads the window waits for it to settle.** The model's
own pauses are most of a session, so the wait costs least where nobody needs
it. How it came about, with the measurements that chose the times, is in
[otto live](/design/live.md).

## The reply

- What can be checked directly is checked before the reply: the value a
  `set` left, the option a pop-up shows, the focus, the selection, the
  window a `window` action was for. Text sent as keys or pasted is waited
  for in its field while the field goes on changing, for up to a second, so
  a press right after a long `type` doesn't overtake it. `choose-file` waits
  until the dialog has closed.
- Then the window is read once, 50 ms after the app's change notifications
  pause, or after 120 ms when it posts none. On Linux a press waits for the
  first change event as long as GTK takes to act on it, up to 300 ms, and
  the rest 50 ms. The reply has what that read shows.
- `effect` is what is known then: `confirmed` by the action's own result or
  by a change, and otherwise `unverifiable`, with words that say it was sent
  and nothing has shown yet. Never `noChange`, which only the settled window
  can tell. For typed and pasted text a focus that moved isn't a change: the
  field takes the focus before it takes the text.
- `typedTextMissing` is in the reply when the field has taken something by
  then and it isn't all of the text, and is checked again at the end.
- `following` says that the window was still settling, and
  `settledMilliseconds` when it was read. The lines say `sent; nothing has shown
  yet` when there was nothing to see.
- Some actions answer once, because what they are for shows later: a
  right-click with its menu's items, a hover, a long press, a swipe, a drag
  into another window, a menu bar extra, and everything on a simulator or an Android device, whose screens
  can't be watched for changes and whose taps take longer to show than the
  short wait.

## After the reply

The action carries on settling its window in the helper, also when the
command that sent it has ended and its connection is closed: reads of the
tree until two in a row are the same and 250 ms have passed, for up to 2 s.
**While the action has shown no effect** (the tree is the same but for the
focus, no window opened or closed, and its own result wasn't confirmed) the
reads go on until 0.9 s after it, with the window's pixels watched beside
them where the tree is unchanged. That is as long as 2.4.0 took for such a
window, and it catches a sheet that an app opens only after looking
something up. For `key` and a click into a text field the focus is the
effect. Then come, in this order:

1. the last checks: whether the value was put back (`valueReverted`),
   whether a window opened or closed or the app quit (`appQuit`);
2. the clipboard, given back after a paste: at once when the field holds the
   text or something other than the focus changed, and otherwise not before
   0.5 s after the keys, since the app may not have read it yet;
3. the last line, with the effect in the end. From here on the window may be
   read;
4. the front, given back after real input, which can wait for the user to
   stop typing.

What that adds goes to a caller that keeps its connection as `changes`
notifications, which MCP gives with its next answer as `~` lines. A command
on the command line has ended by then, and flows don't take
them, so there they are dropped. A last line that confirms what the reply
couldn't gives `~ it took effect`. The journal has an entry of its own for a
last line that says more than the reply did, or that nothing changed (see
[the journal](/design/journal-and-policy.md)).

**A client that doesn't read holds nothing up.** An MCP server reads its
connection only while a call runs, and a socket's buffer on the Mac is 8 KB,
less than one line of 40 changes. So each connection's lines are written by a
thread of its own (`Outbox`) and the helper never waits for it. At most 32
later lines wait; beyond that the oldest are left out, never an action's last
if another can go, and the next line for the same action counts the changes
they held in `moreChanges` and keeps their notices.

## Who waits

Each request does one of four things about windows still settling
(`RequestTiming`):

| Requests | What they do |
| --- | --- |
| `act`, `pointer`, `menu-select`, `navigate`, `closeTab` | End the wait of the same agent's action before them, on the same connection or in the same app and window on any other |
| `snapshot`, `find`, `read`, `collect`, `menu`, `tabs`, `windows`, `clipboard`, `wait`, and `window`, `launch`, `quit` | Wait until what they name has settled, whoever acted there |
| `screenshot`, `record stop`, `wait` with nothing named | The same, and for the pixels too |
| The rest | Nothing |

- The helper keeps the windows still settling in one place
  (`SettlingWindows`), so it holds between separate commands: `otto do … 'press
  "Next"'` and then `otto look …` gives the window after the press.
- **What a wait covers** is the window acted on, the windows the action
  opened, and the app when a read names no window. A read of another app, or
  of a named window nothing acted on, doesn't wait. One that names no app
  (`clipboard`, all `windows`) waits for the agent's own.
- `window`, `launch` and `quit` wait though they act, because the window
  they mean is the one the action before them leaves in front.
- A read asks the action to skip its pixel watch; a picture doesn't.
- A `window` action and a `launch` that started the app or opened something
  leave their window settling too: a read after them waits until it holds
  still.
- Reads go on once the action's last line is out. Only a request for real
  input also waits until the front has been given back.
- No wait is longer than the settling itself, and none longer than 10 s. The
  journal's duration includes it, and `waited` says how much it was.

**`wait` with nothing named** looks for itself, whatever came before it: it
reads the window, or the device's screen, until two reads in a row are the
same at the same places, then its pixels for up to a second, and fails when
the window is still changing at its timeout.

## Something that isn't there yet

An action ends the wait before it, so it may look for its element, its file
dialog or its menu item in a window that is still changing. When that fails,
because it isn't there, there are two of it, or it is disabled, one rule
decides on the Mac and on Linux (`Unsettled.left(for:)`):

- what is there but **disabled** is looked for after every change of the
  window until 2 s after the last action, whatever that has shown and also when
  its window has settled: a form that checks what it was given enables its
  button only then, and may say "Checking…" first;
- what is **missing** is looked for as long when nothing that follows from the
  action before has shown. What the acted-on element itself holds doesn't say
  that what follows has come, and nor does a control that turned disabled
  (`Settle.hasConsequence`);
- when something that follows had shown but the window hadn't settled, it waits
  for the window to hold still and looks once more;
- otherwise it fails at once.

An element that can be used is found at the first look, so none of this slows
an action that finds what it needs: a `set` and a `press` in one `do` took 390
to 434 ms before the rule for disabled elements and 391 to 415 after, on the
Mac's test app, medians of runs taken in turn. Looking up the app a request
names takes about 20 ms, so it isn't done again for an app that a recent action
named the same way and that still runs.

Nothing has been done to the app when it looks again: finding is a step of
its own (`locate`).

A **menu item** has a clock of its own: an app refreshes what it says of a menu
once a second at most, so an item chosen twice, or one that is disabled just
after the app came forward, is waited for until the app has looked again
([how old menus are](/research/menu-validation.md)).

## An app without a window

`menu` and `key` work in an app that has no window. The window the action opens
is waited for, for 0.9 s at most, and named in the reply (`windowOpened`)
(`Settle.finishWithoutWindow`).

## The front, with real input

A step with the real mouse or keyboard gives the front back when its window
has settled, after its reply, and once the user isn't typing; keys Otto posted
itself don't count as theirs. When the same agent's next real-input step
comes before that, on any connection, the target stays in front and the
front is given back once, after the last one. A single command gives it back
too, since the helper carries on after the command has ended.

When the helper is quit from its menu it first ends every wait and lets the
actions give back the clipboard and the front, for up to 3 s. A helper that is
killed can't.

## What holds where

| | Mac | Linux | Simulators, Android |
| --- | --- | --- | --- |
| An action answers before its window has settled | yes | yes | no, it answers once |
| Reads on the same connection wait | yes | yes | nothing to wait for |
| Reads on other connections and from other commands wait | yes | yes, also for a portal's dialog | nothing to wait for |
| 0.9 s for an action that has shown nothing | yes, its pixels too | yes, without its pixels | |
| A second look for what isn't there or is disabled | yes | yes | no |
| `window` and `launch` leave their window settling | yes | yes | |
| `wait` with nothing named | yes | yes; the pixels where no permission is needed | yes |
| `appQuit` | yes | yes | |
| The front and the clipboard are given back after the reply | yes | the clipboard before it, the front never | |

What is particular to Linux:

- The reads go on until 200 ms after the first one rather than 250 ms after
  the action, since GTK clicks a pressed button 250 ms late.
- The wait begins just before the action is sent, and again once it has been.
  A `set` or a menu choice takes several calls, and a read on another
  connection would otherwise see it half done.
- What a window that opened shows counts too, so a read of a new window waits
  until it has filled in.
- An element that isn't there at all fails at once after a settled window,
  where it took 3 s before 3.0.
- A dialog that a portal shows in a process of its own is followed with a wait
  of its own, and `choose-file` finds one that is on its way.
- Ordinary settling never takes a picture: on GNOME and KDE that can ask the
  user, and it hides Otto's own windows for a moment. `wait` with nothing named
  does where it needs no permission: on Sway, and elsewhere once screenshots
  are allowed.
- A pasted text stays on the clipboard for 300 ms, and up to 1 s when no app
  has read it by then. The user's own is back before the reply.
- Whose window a request names is looked up only while a window is settling,
  and an app that doesn't give its name in 250 ms is passed over.

## Measured

Medians in milliseconds, worst in brackets, before (the 2.4.0 timing for
commands, the early reply over MCP) and after:[^one-timing]

| Call | Test app, before | after | Chrome, before | after |
| --- | ---: | ---: | ---: | ---: |
| `otto press` | 546 (573) | 276 (318) | 514 (575) | 326 (339) |
| `otto set-value` | 558 (599) | 307 (321) | 549 (593) | 280 (347) |
| `otto press`, then `otto snapshot` | 671 (690) | 570 (595) | 647 (678) | 549 (589) |
| `press`, open MCP | 213 (227) | 212 (231) | 269 (288) | 270 (287) |
| `set`, open MCP | 216 (229) | 219 (233) | 219 (248) | 222 (241) |
| `press` and `look` in one `do` | 491 (512) | 509 (531) | 488 (677) | 492 (521) |

A command takes about half the time, and MCP, which had the early reply
already, is as it was. The fixture flows took 91 to 93 s where they took 98
to 100: most of their time is reads, scrolling and real input. One real
click as a command ended at 0.96 s and gave the front back at 1.22 s; four
of them in a row brought the test app forward once and gave the front back
once.

On Linux, in a private Sway desktop, 10 times each, 1.2 s apart, the early
reply everywhere before too, but nothing that waited for the window:[^linux-timing]

| Call | GTK test app, before | after | Chrome, before | after |
| --- | ---: | ---: | ---: | ---: |
| `otto press` | 336 (337) | 337 (339) | 116 (117) | 117 (119) |
| `otto set-value` (a field; a slider in Chrome) | 86 (87) | 87 (88) | 128 (133) | 131 (134) |
| `otto press`, then `otto snapshot` | 362 (363) | 608 (610) | 168 (171) | 444 (448) |
| `press`, open MCP | 321 (324) | 322 (323) | 102 (103) | 103 (105) |
| `press` and `look` in one `do` | 346 (347) | 593 (597) | 403 (405) | 432 (435) |

The replies are as fast as before. What a read costs more is the wait it was
missing.

# Checking the action's own result

Accessibility calls report success for things that didn't happen, so three
actions are checked before their effect is judged. A check that fails is an
error (1003), not a quiet `noChange`. The Mac and Linux helpers do this;
simulators and Android are as before. What follows is the Mac's; what differs
on Linux is at the end of this section.

- **A `set` reads the value back.** Chrome 157 answers success to a set
  on a checkbox, a slider, a `<select>` and a combobox built from divs, and
  changes nothing; so does a number field whose page puts its own value
  back. The value is read every 10 ms (40 ms after the first 200) until it
  is what was asked, for up to a second: a Chrome text field shows the new
  value 10 to 12 ms after the set, and only a set that fails waits the
  second. The value comes out as one of:
  - *took*: it is what was asked, ignoring surrounding whitespace, the kind
    of line break and how a number is written (`0.8` for `0.80`, but not `12`
    for `0012`, which may be a code), whether or not it was there before.
    `confirmed`.
  - *reformatted*: provably the same content written another way, so the
    same number (`1,234.50` for `1234.5`) or the same letters and digits
    with other whitespace, punctuation or case (`123-45` for `12345`).
    `confirmed`, and `performed` says what it holds now.
  - *changed*: something that can't be related to what was asked (`0` for
    `0.80`, `100` for `150` at a limit, a date in words). It may be right or
    wrong, so it is `unverifiable`, with what it holds and the advice to
    check it.
  - *refused*: it stayed as it was, or was emptied. The action fails with
    what the element holds and what to try.
  - *unread*: password fields and values that can't be read, judged by the
    window alone.

  All of this is known before the action answers, so its reply
  says what the element holds, or fails. The value is read once more after
  the window settles, because a page can take a value and put its own back
  a moment later. That adds a `valueReverted` notice, which the
  action's last later change carries, and makes the effect `noChange`. It isn't an error: a
  field that empties itself after taking its text (a tag field) did its
  work, and looks the same.
- **What is as asked already is done.** `focus` on the element that has the
  focus, `select` on what is selected and `set` to the value it holds
  are `confirmed` and say "as it was already"; they read as `noChange`
  before, which made agents try again. A focus, a selection and a
  `scroll-to` are read back like a value.
- **A window that stays open wasn't closed.** `window close` says it asked
  the window to close when it is still there afterwards.
- **An app that has quit is gone when its process is.** `quit` also looks at
  the process: LaunchServices can take five seconds more to call an app
  terminated, which made `quit` say it was still running.
- **A password never comes back.** `performed` for a password field names the
  field and not the text, for `set`, `type` and `paste`.
- **A web number field is set with text.** Chrome shows
  `<input type=number>` as an `AXIncrementor`, and a number sent to it
  emptied the field, reporting success. It takes text, so an incrementor
  whose `AXSelectedText` can be set gets text, and other steppers and
  sliders a number.
- **A ref's element must still be in a window.** A re-rendered or hidden
  element in Chrome and a re-rendered one in Safari stop answering at once,
  which the check that a ref still exists catches. Two others still give
  their role, enabled state and actions: everything in a Chrome tab that
  isn't showing, and the contents of a sheet for a moment after it closed. A
  press on the first did what it does, unseen, and read as confirmed.
  Neither has an `AXWindow` any more. Menu items have none either while
  they work, so when it's missing the parents are followed up: a chain that
  ends below a window, sheet, menu bar or the application means the element
  is gone, unless it has the app's keyboard focus (a field like the ones
  behind the `outsideTree` notice). `AXWindow` takes 0.05 to 0.25 ms, once
  1 ms in Safari; the parents, only read when it's missing, 0.2 to 0.6 ms.
  Reading a ref in a hidden tab (`read`) still works. Not caught: Safari
  keeps the window of an element hidden with `display: none` and its press
  still runs the page's handler. Its parent no longer lists it, but apps
  whose parents and children disagree are common, so that isn't checked.
- **`window activate` is checked on every route.** The app must be
  frontmost with the window as its main or focused one, looked at every
  50 ms for 0.5 s; if it isn't, the app is activated through
  `NSRunningApplication`, the window raised and focused again and looked at
  for 1.5 s more, and then the call fails saying what is in front. Main
  counts as well as focused because a sheet or panel can hold the focus; a
  `dialogInFront` notice then names the sheet or dialog that has it. A
  window that comes forward passes the first look, so it costs nothing.

The other `window` actions carry an effect too, read from the window as soon
as it is as asked, for up to 300 ms: where it is, its size, minimized, full
screen or gone.

What an element holds is left out of the journal: the failure message ends
with it, and the journal keeps the message up to there.

Flows show the effect of each step: `✓` when it was seen, `→`
when the step was delivered with nothing seen, saying whether nothing
changed or it can't be told, and `✗` for a failure. Only `✗` fails a flow.
For a helper that gives no effect (Android) a result that lists a change
counts as seen and one that doesn't as can't be told.

## On Linux

The outcomes, notices and marks are the same, from the same shared code. What
is particular to Linux:

- **`set`** on a checkbox or switch is a press, so a refused one was
  pressed already. A number for a slider is kept within the limits the app
  gives before it is sent, so one out of range is *changed*, and one at the
  limit already is *refused*. `inf`, `nan` and `1e400` aren't numbers.
- **A ref can outlive its window in three ways**, all refused before anything
  is sent. GTK keeps a closed dialog's contents under a nameless 0 by 0 window
  that claims to show, and its buttons still answered a press. Firefox 161
  keeps the pages of its other tabs in the window, only not showing, and a
  press there ran the page's handler. Chrome drops them, but its bridge's
  cache kept one after another client had read it, and `focus` then clicked
  the real mouse where the element used to be. So the parents must lead up to
  a window that has a size and shows, and the outermost web page on the way
  must show; what is only scrolled out of view still counts. `read` and `wait`
  take such refs. Not caught: the pages of a GTK stack or a Qt
  tab widget that aren't showing, which stay in the window like any other.
- **`window activate`** is checked against the window the compositor says has
  the focus, every 50 ms for half a second, by the compositor's own ID. When
  the app's own dialog has it (its role or its modal state says so) the window
  counts as in front, with `dialogInFront`; KWin and GNOME do that, Sway gives
  the focus to the window that was asked for.
- **Full screen** can't be read back on GNOME, so there it is `unverifiable`.
- **`minimize` right after another action was undone** on Sway and KWin:
  Otto's marker or panel takes the focus as it appears and gives it back, and
  giving it to a window minimized in the meantime restores it. It now looks
  first. On GNOME the Shell extension does the same and still needs it.
- **Text typed or pasted with the keyboard goes to whatever has the focus**,
  whichever element was named, so that element decides whether the text may
  be repeated. GTK 4 doesn't report the focus of its text entries, so often it
  can't be told: then the text is shown only when a plain field was named and
  the app shows no password field at all, and is left out otherwise. A
  password prompt inside a terminal is plain text to Otto.
- **Numbers from outside are never trusted to fit an integer.** Swift ends the
  process on `Int(x)` when `x` is infinite, NaN or too large, and a GTK slider
  holding 1e300 took the helper down. `init(bounded:)` in HarnessProtocol
  keeps a number within `Int32` and makes NaN 0; it is used for whatever comes
  from an app, the compositor, the bus or a request.

# Setting any control

`set` takes every control, and reads each back as above:

- **Switches, checkboxes and radio buttons** take `on`/`off`, `true`/`false`,
  `1`/`0`, `yes`/`no`. One that is as asked is left alone; any other is
  pressed, since Chrome accepts a set of the value and ignores it. A box
  with a third state is pressed twice at most. A radio button can't be
  turned off, and the error says to press another one. Anything but on or
  off is refused; until 3.0 it meant off. One whose value can't be read isn't
  pressed, since that could turn it the wrong way.
- **Sliders and steppers** take a finite number (`inf`, `nan` and `1e400`
  are refused). It is set directly where accessibility takes it. A SwiftUI
  slider's value can't be set, and Chrome's and Safari's range inputs
  report success and ignore it, so those are stepped with `AXIncrement` and
  `AXDecrement`: one step to learn its size, then as many as fit, up to 50
  at a time, then back by one if that is nearer, within 12 s, which is checked
  before every step, as Stop is. When several steps don't add up it goes on one
  at a time, and where the value wraps round to its other end it steps back. It ends at the
  nearest step or limit. When that isn't what was asked the effect is
  `unverifiable` with what it holds, and when that is where it was already,
  an error.
- **Pop-up buttons** choose the option with that name, as below. A **combo
  box** takes the text, and chooses the option when it doesn't keep it, as
  one a page builds from its own elements doesn't.

On a simulator, switches are pressed and sliders stepped the same way.

# Choosing an option

`select` with an option, and `set` on a pop-up, open the control,
press the item and read the control's value back, all in the background:

- **The name** is matched whole: the first item written exactly so, else the
  only one that differs in case alone. Two that differ from it only in case
  are ambiguous. A disabled item is refused.
- **An option that isn't there** is answered with the ones there are, as many
  as fit in about 200 characters.
- **Only the control's own menu.** The menus open before the press are noted,
  and one that isn't the control's is an error: a press would go to it, and it
  isn't Otto's to close. Only a menu that came up with the press, or is inside
  the control, is read, pressed and cancelled. A pop-up of Chrome's that is
  open already is known by the menu beside the page with the same items as the
  one inside it.
- **Which menu.** Chrome shows a `<select>` twice while it is open, as a menu
  inside the pop-up button and as the native menu beside the page. Pressing
  an item of the first changes the value and leaves the native menu open, so
  the one outside the control comes first.
- **The user's typing.** An open menu takes the keys from every app, so a pop-up
  or menu button is opened only once the user has paused.
- **Which list.** An `NSComboBox` opens with its button, has the list inside
  it, and its items have no actions: the item is made the list's
  `AXSelectedChildren`, then the box is confirmed. A page's own combo box
  isn't linked to its list, so of the lists that weren't in the window before
  the press it is the one the keyboard focus went into, or else the nearest
  above, below or over the control, within 80 points and sharing some of its
  width. With none there the control showed no options.
- **An option without a press** of its own is selected, or else clicked in the
  middle in the background. A button inside it is never pressed: that may
  remove the option.
- **Nothing is left open.** Whatever happens, the menu is cancelled if it is
  still there, `AXExpanded` is set to false, Escape is sent to the app in the
  background, and the control is pressed once more, until it is closed. Escape
  goes only while the control's window has the app's keys and no other session
  is working in it. If it still isn't closed, the error says so. Whether a page's list is still there is read
  from the window's tree: a hidden one goes on answering in Safari.
- **A page's button may not say it is open.** Pressing one that was open closes
  it, so a press that brings up nothing is repeated once.
- **`AXShowMenu`** opens the context menu of anything but a menu or pop-up
  button, so only those are opened with it.
- A menu button has no value that says what was chosen, nor has a button a
  page builds a pop-up from, so the effect is confirmed when its label is the
  option or changed to hold it, and is judged by the window otherwise.
- **Stop** is looked at before each press.

- **A plain `click` on an item of an open menu** is a `press` in GTK and
  Firefox (3.0), and then needs no real mouse, so agents that work in the
  background only can do it. In Qt an item has a press action that only
  highlights it or leaves the menu open, so there the click stays a real one.
- **A set that would flatten formatted text** is refused in Firefox's web
  editors (3.0). Chrome's take no text through accessibility at all, which the
  error says with the keys that work. Native text views aren't looked at.

## Launching a running app on Linux

As on the Mac (3.0), with these differences:

- **A browser** is run again with the profile the running one has open and what
  it is to open, which hands it over
  ([how the profile is found](/research/browser-addresses-on-linux.md)). It is
  refused when the profile can't be told, and for a browser in snap's or
  Flatpak's sandbox, whose program can't be run from outside. A command that
  hasn't ended after 5 s is ended, so that it doesn't become a second browser.
- **The window** is the one the browser used last, and Linux can't make another
  one that without giving it the focus. So a window named that isn't it is
  refused, with the advice to use `window activate` first. With one window, or
  one that has the focus, that window is claimed first. With several and none
  focused, it is refused when another session works in any of them, and
  otherwise the tab is looked for afterwards. The reply names the window the tab
  is in, not the one expected: in GNOME they differed once in 25 tries, right
  after `window activate`, for a reason not found.
- **Which Chromium window has the focus** is taken from the compositor. The
  `active` state in AT-SPI isn't set until some client has asked for window
  events, and goes stale after that. Firefox's is right.
- **Several addresses** go to Firefox one by one: given at once they open in a
  new window.
- **Other apps** are run again by their own command. Most hand over to the copy
  that runs. When the command shows a window of its own instead, the result is
  that copy, with `ownCopy`; when it neither ends nor shows one, `stillOpening`
  names its pid. An app whose command can't be told from its interpreter
  (`python3 app.py`) is refused, since the interpreter would run the file.
- **Not there:** `appearance`, `language` and `locale`, and `activate` for a
  running app. `launchOptionsIgnored` says so.

# Controls and file dialogs on Linux

`set`, `select` with an option and `choose-file` work as above, through
AT-SPI alone, with no key or pointer. What a toolkit allows differs:

| | Set | Choose an option |
|---|---|---|
| GTK 4 | switches, sliders, spin buttons | drop-downs, menu buttons |
| GTK 3 | spin buttons, combo boxes | combo boxes |
| Qt 6 | check boxes, radio buttons, sliders, spin boxes | refused |
| Chrome | all, ARIA sliders stepped | `<select>`, ARIA combo boxes, menu buttons |
| Firefox | all but ARIA sliders | the same, `<select>` only in a window with the focus |

- **Refused, with the reason:** GTK 4 check and radio buttons, which offer
  no action; Qt's pop-ups, where pressing an item only highlights it;
  Firefox's `<select>` in a window without the focus, which doesn't open.
- **Chrome leaves action names empty** in AT-SPI's `GetActions`. They are
  asked for with `GetName`, only when all are empty: about 25 ms on a
  560 ms snapshot. A browser tab's is `doDefault`.
- **A press goes to something inside an element** only when the element has
  no action for it and that is GTK's toggle, or has no name of its own. A
  tab in Chrome holds its Close button, so a press on the tab closed it.
- **`scroll-to` in GTK**, which refuses AT-SPI's `ScrollTo`, moves the scroll
  bars around the element, the inner first, as little as shows it.

What is scrolled out of view is found on Linux as on the Mac: `find` and
`wait` read a page or list whole, and a name is looked for there when nothing
in view has exactly that name. The real mouse goes to the middle of the part
of an element that shows. One that doesn't show is scrolled into view first,
and refused when that fails, since the pointer would land outside the page or
the window. Both ends of a drag have to show at once. What lies in a menu or
window of its own isn't held to the scroll area around it.

`choose-file` answers the app's own dialog, or the one a desktop portal shows
for it in another process, which is found by the bus connection that made the
portal's request:

| Dialog | Files it can be given |
|---|---|
| GTK 3's, and the GTK portal's | any |
| KDE's portal, Qt's | any |
| GNOME's portal, GTK 4's | in the folder shown or one above it |

The last two take a path only from the keyboard, and the error says how. A
folder of several thousand files is looked through for 12 s, and the error
says so when the file wasn't come to by then.
Open is pressed only when the path field holds exactly the path asked for, or
the one selected item is that file in a folder known by its whole path. A
file that a type filter hides or dims is refused, but KDE's filter can't be
seen, nor GTK 3's while it shows another folder, and those take the file.
With a window named, an app with several is refused, since AT-SPI doesn't say
which one a dialog belongs to. Firefox's own file dialog is untried.

# Focus and the user

- `menu` and `window activate` bring the app to the front (menu items
  act on the key window). They first wait for the user to stop typing (1.5 s
  quiet, up to 8 s) and refuse if they don't, because the user's keystrokes
  would land in the activated app. This happened during M2
  testing.[^acceptance] On Linux a request of the user's own, from
  [the bar](/design/talk-linux.md), waits for 0.2 s of quiet only: their last
  key was the Return that asked for it.
- If the user types anyway while an agent has the app in front, the result
  carries a `userTyped` notice.
- `launch` doesn't activate unless asked. Some apps come forward by themselves
  all the same: a new Chrome activates itself about 300 ms after it starts,
  with `activates` off, launched hidden or with `--no-startup-window` alike,
  so it can't be prevented. While a launch lasts the helper watches the front
  and gives it back, to the last app that had it and wasn't the launched one,
  which took 25 to 50 ms for Chrome (3.0). Only within a second of the app
  first coming forward, since Chrome does so twice. It stops at any key or
  click of the user's, who may have brought the app forward themselves, and
  stands by while a session has the real mouse and keyboard. So someone who
  types while Chrome starts gets it in front, as before.
- **Keys for one window while the user works in another of the same app**
  (3.0). Background keys go to the app's focused window, so keys for a named
  window make that the focused one first. When the app is in front with
  another of its windows focused and the user touched the mouse or keyboard in
  the last minute, that would take the window away from under them. The helper
  waits for a pause of 1.5 s, up to 8 s, and refuses if there is none; Stop
  ends the wait. The keys go back as soon as the app has taken the agent's:
  once the field holds the text, or the app has answered twice, not when the
  window has settled, or the user would type into the agent's window for a
  second or two. They go back only while the window they were taken for still
  has them: the user may have clicked elsewhere, or the keys may have opened a
  window. `userInWindow` says which it was and names windows by ID alone, since
  the title of the one the user is in is none of the agent's business;
  `userTyped` says when they typed meanwhile. The reply says nothing of where
  the focus went either.
- **The user's own input is told from Otto's in one place**, `UserInput` (3.0).
  macOS gives only the time of the latest event of each kind, whoever made it,
  so after Otto's own real input nothing was known of the user and they counted
  as idle for good. Now Otto's events are remembered as stretches of time for
  the keyboard and for the mouse, an event within 0.25 s of one of them is
  Otto's, and the user's last of each kind is kept.
- `window activate` raises with `AXRaise`; when the window doesn't support
  it, it makes the window main and focused instead and adds a
  `raisedByFocus` notice. Either way it succeeds only once the window is in
  front (see Checking the action's own result)
  ([#6](https://github.com/TheRogue76/macos-harness/issues/6)).

# Real input guard rails

Every real-input action runs in a session that:

- **Holds the input lease for the whole step.** One session at a time
  across all agents, even the same session twice, from bringing the app
  forward until the result has settled (and a right-click's menu is read).
  Others wait in line, first come first served, up to 20 s, then fail with
  error 1007 (`inputBusy`) naming who has it and how many wait ahead; one
  that waited gets a `waitedForInput` notice and retakes its "before"
  picture so its changes are its own. `window activate` takes its turn the
  same way. See [several agents](/design/several-agents.md).
- **Waits for the user.** Nothing is sent until the user's mouse and
  keyboard (modifier keys included) have been quiet for 1 s, up to 8 s;
  then it refuses. macOS counts the harness's own events as activity, so
  input only counts as the user's if it's newer than our last event.[^m3]
- **Brings the app to the front** with the typing guard, raises the window,
  and refuses if the app still isn't frontmost (a system dialog in the way).
- **Checks the target** before a click or drag (and a drag's end point
  when it's inside the window): the point must be on a screen, not on a
  part of the window macOS hides on another display (with separate Spaces
  per display a window shows only on the display holding most of it; see
  [displays](/research/displays-and-spaces.md)), and AX's hit test there
  must belong to the app. The window list
  can't be used for this: the Dock keeps a transparent full-screen window
  above everything.[^m3] Secure Input refuses keyboard sessions.
- **Stops between steps** if the user stopped the agent, moved the mouse,
  typed, or another app came to the front. A stop is checked first, since
  it explains the rest, and a key press waits 150 ms for a stop before it's
  blamed. The mouse counts as moved when the cursor is more than 3 pt from
  every place the step explains: the point it last posted, the points
  posted in the 0.25 s before (a window server running behind), and where
  the cursor rested before the step or was last warped to (the system can
  put it back there; then the step posts its last point again and goes
  on). The idle counters can't tell during a gesture, since the step's own
  events reset them every 16 ms; a key counts as typed when it's newer
  than the step's start and more than 0.25 s newer than the harness's own
  last key. See [why drags stopped on CI](/research/ci-drag-stops.md).
- **Gives the front back.** After the step, the app that was in front
  before is brought back (a `frontRestored` notice), unless a menu is open
  in the target app, the action was a hover or right-click, something else
  took the front meanwhile, or the user is typing.
- **Ends cleanly:** releases a held button and held modifiers, and puts the
  cursor back (except after `hover`, so tooltips stay up; keyboard-only
  sessions never move it). A drag stopped partway is cancelled rather than
  dropped where it stopped: Escape, then the button is released back at its
  start point.
- **Every event has flags of its own.** A mouse or wheel event made without
  takes on the keys the user holds. Otto acts while the user still holds the
  shortcut they speak with, so with ⌃ down a scroll reached Chrome as a zoom.
  Modifiers that are down since then don't count as stale either.
  `otto spike hold-control <seconds>` holds ⌃ down for trying this.
- **Presses modifiers like a keyboard.** Modifier key-down, the key or
  click, modifier key-up. Flags set only on the key event can leave ⌘
  latched in the system's state, after which every typed character became
  ⌘A.[^m3] Typed text never carries modifiers, and a session first releases
  modifiers macOS reports as held while the user is idle (a lost key-up),
  with a `modifiers` notice.

On screen, the ripple and the "<agent> is driving" panel appear before the
first event. Coordinates are window-relative like everywhere else; Chess's
board reports AX frames mirrored vertically (it's drawn with OpenGL), so use
AX presses or screenshot coordinates there.[^m3]

## Scrolling a window

`scroll <direction>` without an element is meant for the window's main
content. Linux has the whole rule, in `ScrollArea` (geometry only) and
`LinuxScrolling`. The Mac has its first two points, in `ScrollPlace`, and says
what it always said when nothing moved. Browsers there don't give the place of
what is out of view: it is one point high at the edge of its box, and a text has
the height that shows, with all its lines in the value. A chat with a box of code
in its middle moved in none of six scrolls before, and in all six since.

1. **The area:** of everything in the window that scrolls along the asked way,
   the one with the largest visible part. A smaller one inside it that covers
   more than three quarters of it takes its place, since a page that moves by a
   few points around a pane is not what is meant.
2. **The point:** in that part, the one nearest the middle that is over no
   smaller box that scrolls along the same way, and over no slider, stepper or
   pop-up, which take the wheel as well. Only the part on a screen counts. When
   all of it is covered, its middle.
3. **Whether it moved:** by the scroll bar's value where there is one, else by
   where up to six elements from all over the area are, looked at for up to
   0.4 s. A move counts only in the asked direction, so a page that plays by
   itself is not taken for one that was scrolled, nor for one that wasn't:
   something else changing means it can't tell.
4. **When nothing moved:** at its end already there is nothing more to try.
   Otherwise one other point follows, at least a quarter of the area's height
   away.
5. **What is said:** “Nothing moved: it is at the end already.”, “… at the top
   already.”, “… all of it shows already.”, or that something under the mouse
   seems to have taken it. The first three end a spoken request without asking
   the AI; the last goes to the AI, which can pick an element. When it can't
   tell, it says what it always said.

Two pictures of the window aren't compared where there is no tree: one takes
0.4 to 0.5 s, about as long as the whole scroll, and few apps are left without
one since Chromium's are asked for theirs. Such a scroll says what it always
said.

A chat is why: a list of messages with long code boxes in its middle took 8 of
13 scrolls into a box, and each was reported as done.[^heldlinux] What scrolls
is told on the web by content that reaches out of an element's frame, which
AT-SPI gives for the first and last children and for the one that holds the most,
and in GTK by the scroll bar.

The first and last children alone aren't enough: a page may begin and end with bars that
stay in place and have its long part between them. GitHub's repository pages do:
their long part is a child in the middle, and an empty fixed box near the end was all that
reached out. With the shortcut's keys held Otto asked Chrome to move that box, which moves
nothing, and then said "it is at the end already" at the very top of the page. So before Otto
says that, it also looks where up to 48 elements from all over the page are; two that lie
further along show that there is more, and the scroll counts as not landed.

For up to a second after a scroll Chrome tells accessibility the place the page had
before. A second scroll sent then, with the keys held, asked for the place the page was at already, and was
lost. So what was last asked for is remembered for 1.5 s, and a scroll the same way goes
on from there.

## Keys the user holds, on Linux

Otto acts while the user speaks, so the shortcut's Ctrl and Alt are down. The
events the Mac sends carry flags of their own; on Linux the compositor adds
the state of the whole seat. Without care a scroll zoomed the page, a click was
a Ctrl+Alt+click, and typed text, `key pageup` and `key ctrl+t` did nothing.

Can the modifiers be up just for the moment of the input?[^heldlinux]

| Desktop | What was tried | What it did |
|---|---|---|
| Sway | the virtual keyboard sets another modifier and then none before a button or the wheel | works; the user's next key sets the real state again, and the shortcut's release still arrives |
| GNOME | another remote-desktop device releases Ctrl, presses and releases it, or the right one, or the keysym | refused as an invalid key event, or no change: Mutter counts a key over all devices |
| GNOME | a virtual device inside the Shell, reapplying the keymap | ignored; a press too many leaves Ctrl stuck |
| KDE | a second fake-input device releases Ctrl, or presses and releases it; reloading the keyboard's settings | Ctrl stays down |

So the order is:

- **What needs no keys or mouse goes on at once**: presses, `tab next`, opening
  apps, and also **scrolls** where the window's tree offers another way: a GTK
  scroll bar's value, or AT-SPI's `ScrollToPoint` for a page. That one is given
  an element and where it is to go. It has to be one that reaches out of the
  area: an element that stays put as the page moves sent Chrome 2,304 points
  away, and one that scrolls by itself is moved in place of the page.
- **On Sway the modifiers are lifted** and nothing waits.
- **Everything else on GNOME and KDE waits until the keys are up** (`HeldKeys`,
  every 10 ms), and the element is found anew after that. What the user asked
  for waits up to two minutes, and after 0.6 s the bar says “Let go of the keys
  to go on.” Its stop button, the stop shortcut and closing the bar drop it.
  Escape doesn't while Ctrl and Alt are down: that is another shortcut. An
  agent's step waits 2 s and is then refused, having done nothing.

Which keys are down is told by GNOME's extension from version 10 on
(`Modifiers`, 0.1 ms) and by KWin's `org_kde_kwin_keystate`. KWin 6.6.7 gives
that to every app; Otto's desktop entry asks for it by name, since versions that
restrict it go by that. Where neither tells, as after an update of the extension
until the next login, Otto goes by its own shortcut: held until the desktop says
otherwise, and 0.3 s more for the modifiers.

## Points on no screen

The desktops stop the pointer at the nearest edge, so a click at a point beyond
it landed on something else, which a picture of a window larger than the screen
invites. Real input to a point on no screen is refused, also in a gap between
two screens. A drag may cross such a gap; only its ends count. A press through
accessibility needs no pointer and goes on working.

## Otto's own windows on Linux

The panel allows, resumes and sets up agents, so no agent may operate it. The
Mac refuses in its window service; Linux does the same in `OwnUI`:

- **Every line that does something in Otto's own app is refused**, with the
  Mac's words: presses, keys, text, pointer steps, window changes, menus, its
  tray icon, quitting it, launching it while it runs and scrolling through it
  to collect. Looking, reading, waiting and pictures stay allowed.
- **Real input is kept out of its windows whatever app a step is for**
  (`AgentInput`, which every compositor's devices are wrapped in). Before the
  first press or scroll at a point the topmost window there must not be
  Otto's, nor where a drag ends, and before the first key of a step the
  focused window must not be. Both are looked at after the step's window came
  forward. Window markers let clicks through and don't count; the driving
  panel does, since its buttons stop agents. A step cut short lets go of the
  buttons and modifiers it holds.
- **No agent opens its window either.** App menus list Otto, so its name starts
  it. A launch of any build's helper or `otto-tower`, or of a program that is
  given one of them or the desktop entry, is refused, as `otto-helper --window`
  is with an agent above it, also where no helper runs. The request it sends is
  refused when a helper is among the processes above it, and for 5 s after an
  agent's step in GNOME Shell, Plasma or KRunner, since one can choose Otto in
  their menus. This is a courtesy and no guard: what counts is that an agent
  can't operate the window, however it was opened.
- **Each Otto guards only its own windows.** The dev build may operate the
  release build's panel and the other way round, which is how the panel is
  tested. An Otto is known by its variant's app ID, alone or followed by a
  dot (the release's ID begins the dev build's), whichever helper started it.
  Without an app ID it is known by its program, the helper or the `otto-tower`
  beside it, and by the variant it was started as.

- **A window of Otto's that is to have the user's keys closes a gate first.**
  Everything `AgentInput` sends goes through `OwnUI.keyboard`, in parts of at
  most 32 characters on Sway and one on GNOME and KDE. `close()` holds back
  what comes after, waits for the part under way, lets go of the buttons and
  modifiers a step holds, and returns 50 ms after the last thing was sent, so
  the window can be shown then. Bringing an app's window forward, restoring it
  and making it full screen are held back as well. The step fails and says how
  many characters were typed, or that it stopped partway; steps aren't kept
  waiting, since the window they were meant for may not be in front afterwards.
  `open()` ends it, once the focus is back. The talk bar is the window that
  uses it ([when](/design/talk-linux.md)).
- **What marks an agent's work gives the focus back to the bar while the gate
  is closed**, not to the window that had it when the marker began.
- **The gate doesn't stay closed for a window that is gone.** `close(for:)`
  names the process that shows the window, and the gate opens when that ends.
  Closed for no process, it opens 60 s after the last `close()`.

What it doesn't see: a window of Otto's that takes the focus in the middle of
one long text without closing the gate, pop-ups that reach outside the window
they belong to, and on GNOME, whose list doesn't say which workspace a window
is on, a window kept above that is on another workspace and hides one of
Otto's from the check.

The desktop's own notification that asks whether to allow a new agent isn't one
of Otto's windows, so its buttons aren't covered.

# Drags into another window

A drag ends in the window it starts in unless `in <place>` at its end names
another one: a window of the same app by its ID or title, or another app, whose
focused window it then is ([`drag … in`](/design/lines.md)). What the drag ends
on is then in that window, and a ref resolves against the destination app, since
refs are per app.

- **Before the session**, the destination is resolved and refused if it
  crosses targets: a Mac window and a simulator's screen, two simulators,
  or anything and an Android device. A drag within one simulator or one
  Android device works as before. The policy checks the destination app
  too, so a drag can't end in a blocked or read-only app.
- **Bringing to the front:** the destination app is activated (with the
  typing guard) and its window raised first, then the source app and
  window, so the destination sits right behind the source.
- **Checks the drop point** before any button goes down: it must be on a
  screen, and the window under it must be the named destination window.
  AX's hit test is walked up to the app's window (past sheets and
  popovers) and compared by window ID; the window list is the fallback
  when the hit test can't tell. A drop point covered by the source window,
  another app, or another window of the destination app is refused, saying
  what's in the way. Wheel scrolls that bring a destination element into
  view get the same check.
- **What it reports:** `dragged … to … in TextEdit window 455 “Untitled”`
  (the app is left out for another window of the same app), the source
  window's changes, then the destination window's
  (`destination` in JSON, whose refs belong to the destination app). Each
  window settles in turn.

A drag that stays in its window checks its start point, and its end point
when that's inside the window; a drag ending outside the window (pulling a
tab out, say) isn't checked there.

# The clipboard

`paste` is for apps that ignore typed text. It saves every item on the
general pasteboard in every type, puts the text on it as one item marked
`org.nspasteboard.TransientType` (clipboard managers skip it), sends ⌘V,
waits for the window to settle, and puts the saved items back, unless the pasteboard's change count
moved meanwhile (the user copied something), which leaves it alone with a
`clipboardChanged` notice. An app that reads the pasteboard only after the
window settles (up to 2 s) would get the user's clipboard back instead.
Simulators and Android refuse it. Apps take ⌘V only while they're the
active app: background keys and an AX press on the ⌘V menu item both did
nothing in TextEdit behind another app. So ⌘V goes as background keys only
when the app is already in front (or to an open file panel), and otherwise
as a real keystroke after bringing the app forward (keyboard only, so the
cursor doesn't move; the front goes back after).

`clipboard` reads the pasteboard's types and text, but
not text marked `org.nspasteboard.ConcealedType`, which password managers
set. The journal redacts pasted text like typed text and never records what
was read ([#23](https://github.com/TheRogue76/macos-harness/issues/23)).

Since macOS 15.4 an app reading the general pasteboard without the user's
own paste can trigger a "paste from other apps" alert (`accessBehavior`
`ask`, the default once it has alerted); `deny` makes `clipboard` and
`paste` fail with a pointer to System Settings, and `doctor` shows which.
Saving the user's clipboard before pasting is such a read, so the first
`paste` can ask too.

# Context menus

A right-click returns the open menu's items as refs (`+ q213 menuItem
"Duplicate" id=cmdDuplicate`), whether the app hangs the menu off the window
(Finder) or the app (most others), without separators or the ⌥ alternates
hidden behind an item. `press` on one picks it. Commands run after the menu
fades out, so settling starts once the menu is gone, and a closing menu
shows as one change, not one per item.[^m3]

A plain `click` on an item of an open menu is done as a `press` (3.0). Sent as
a click it went to the window the menu is over, which closed the menu and chose
nothing, and the reply still read as fine: this is how refs from a right-click
menu failed on the next call. Pressed, they work on later calls too, after a
look, a picture or more than 30 s with the menu open. A click with the real
mouse or with modifiers stays one, and so does one on a menu item that a web
page draws, which is part of the page.

Selectors also look in the app's open menus when nothing in the window
matches, so `press menuitem "Mark as done"` picks a context
menu item without its ref.

# Menu bar extras

Status items on the right of the menu bar sit in each app's
`AXExtrasMenuBar`, not its `AXMenuBar`, so `menus` and `menu` read
them only in a path that starts with `extras`. The system's own belong to
background processes (MenuBarAgent on macOS 27, where each extra sits
inside a SwiftUI hosting group the harness looks into; Control Center on
earlier versions; SystemUIServer for some), which are named like any
app. The harness also takes an app's menu bar as its extras when every item
in it is an `AXMenuExtra`, for processes that keep their extras there. The
helper's own extra is refused, like the rest of its UI: its controls are
the user's.

- **Names.** Most extras show only an icon, so an extra is called by its
  description, then its title, help or identifier, and answers to any of
  them. Matching ignores case and typographic punctuation (Wi‑Fi's
  non-breaking hyphen, curly apostrophes, `…`), first exactly, then by a
  unique part of a name; misses and ambiguities list the extras. An app with
  a single extra needn't name it: a path that doesn't start with its exact
  name is taken to be inside its menu.
- **Opening.** Status items are expected to list their menu in the tree
  only while it's open (scripts have long had to click one before reading
  its menu), so reading or choosing presses the extra (`AXShowMenu` when it
  offers one and a menu is wanted, else `AXPress`). An `AXPress` that opens
  a menu may not return until the menu closes, so the press gets a 0.5 s AX
  timeout and the harness then looks for the menu: an `AXMenu` under the
  extra, or under the app for one it pops up itself. Its items are read and
  pressed like the menu bar's. When an extra already lists its menu, `menus`
  reads it without pressing. Menus that fill themselves in after opening
  (the input menu shows "Loading…" first) are read once their items stop
  changing, for up to a second.
- **Nothing left open.** `menus` closes the menu after reading it, and both
  lines close it when choosing fails: `AXCancel` on the menu, then Escape
  to the app only while it still has a window of its own at the menu level
  on screen, so a stray Escape can't reach one of its windows.
- **Windows and clicks.** An extra may open a window instead (a panel such
  as the helper's own). `menu` with just the extra as its path
  leaves it open and returns its elements as refs to press; `menus`, or a
  longer path, closes it again (Escape to the app, then pressing the extra
  once more) and says so. An extra that shows neither acted on the press
  itself, which the result says.
- **Extras that open only on a click.** A SwiftUI `MenuBarExtra` with the
  window style ignores the accessibility press (on the fixture, launched
  with `--menu-extra`, it opened the panel once right after launch and
  never again), and on macOS 27 the whole menu bar is one window server
  window, so there's no status item window to send a background click to.
  `menu real extras > <name>` clicks the extra with the real mouse instead,
  waiting for the user like any real input and refused when agents work in
  the background only. While open, the panel is the app's focused window
  and in its `AXWindows` (an `AXSystemDialog` at the menu level), so the
  usual window handling applies: `menu` leaves it open and the app
  in front (the panel closes when the app loses focus), returning its
  elements and window ID for listings, pictures and presses; Escape
  closes it on macOS 27 but not on GitHub's macOS 15 and 26 runners, where a
  second click on the extra does, so closing tries Escape, the press, then
  that click; `menus` closes it again and gives the front back. The panel
  opens with an animation, and a press on its button straight after once
  did nothing (1 run in 10), so `menu` waits 0.4 s after a real click
  opens a window before listing it. A press that shows nothing suggests
  `menu real`
  ([#53](https://github.com/TheRogue76/macos-harness/issues/53)).
- **Panels another app draws.** On macOS 27 the panels of MenuBarAgent's
  extras are Control Center's windows (Notification Center's for the
  clock), so the harness watches those apps' windows too, and the panel's
  refs belong to that app. These extras always get `AXPress`: after
  `AXShowMenu`, Control Center draws the panel but leaves it out of its
  accessibility windows, so it could be neither read nor closed.
- **Extras hidden behind «.** When the menu bar is full, macOS 27 hides the
  newest extras behind a « button, MenuBarAgent's extra
  `menu-bar-overflow-indicator` ("Show Hidden Menu Bar Items"), and the app's
  `AXExtrasMenuBar` stops listing them. When the extra asked for is missing
  (the app lists none, or none of several has that name) and the button is
  there, `menus` and `menu` press it, look again for up to 2 s, and
  afterwards press it once more if it still shows them, judged by its label,
  which reads "Hide Menu Bar Items" meanwhile (its identifier gains
  `-expanded`); a `hiddenExtras` notice says so. Bringing an app forward for
  a real click hides them again, so `menu real` shows them once more just before
  clicking. While they show, accessibility's hit test at a revealed extra
  can return a hidden extra of another app, so a real click on an extra
  trusts any point in the menu bar strip. `flows/fixture/menu-extra-overflow.yaml`
  fills the bar with a fixture launched with `--fill-menu-bar` (80 extras)
  and opens another copy's extra; it needs macOS 27 (`min_macos`)
  ([#113](https://github.com/TheRogue76/macos-harness/issues/113)).
- **The user.** Opening waits until the user stops typing (an open menu
  takes the keyboard) and doesn't bring the app to the front.
- **Policy.** Listing an app's extras reads; reading one's menu presses
  it, so for read-only apps it's refused like `menu`.

# Off-screen targets

Visibility accounts for the window and every scroll area around an
element. A pointer action whose target is scrolled out of view, or past
the edge of the display, first tries the element's (or an ancestor's)
`AXScrollToVisible`, then the scroll area's scroll bars, then the real
wheel over the innermost scroll area that hides it, and re-reads every
position inside the session. SwiftUI scroll areas only respond to the
wheel. The scroll bars are set by where the element is in all the area
scrolls over (`AXContentSize`): a lazy list's own frame ends at the last row
it made, which sent the bar far past the element.

`scroll-to` tries accessibility first and looks whether the element shows.
When no way there is offered, it turns the wheel over that scroll area, in
the background where the window takes that and otherwise with the real mouse,
as a click on an off-screen element does. SwiftUI forms take the scroll bar
or the background wheel, so the mouse is rarely needed.

# Launching a running app

- **With no window** it is asked to open one, for every caller (3.0); an app
  with a window, or one that is hidden, is left as it is. That is acting in the
  app, so it is refused where the policy makes the app read-only.
- **While it is closing** it counted as running, and the launch came back with
  nothing started: `launch` sent 0 to 300 ms into a `quit` did so in five
  tries of six before this. The helper now remembers what it asked to quit, waits
  up to 5 s for that to be gone, and then looks for the app again, since another
  copy may run; an app that has ended is never taken for a running one though
  macOS still lists it for a moment. After those 5 s it is probably asking to
  save, and counts as running.
- **By its path** a running app is known as well as by its name, so claims and
  the check for several copies hold then too.
- **By a process ID** that copy alone is meant. When it has ended and another
  copy runs, that is an error rather than a launch in the other.
- Stop ends each of these waits, and nothing is started or opened after it.

# Text fields

`set` on a text field focuses it first. Written without an editing
session, the field shows the text but some apps never hear of it (a
Reminders title kept its old name).[^m3] Many apps still save only when
editing ends. The result says so with an `editing` notice (send `key tab` or
`key return`) only when it may matter: the field holds the new text and
nothing outside it changed. A label, a button or a list that reacted means
the app took the value, and the notice is left out; a focus that moved isn't
a reaction. It is decided when the action answers, and again when the
window has settled. Inline rename fields
(Notes, Finder) select their text when editing starts, so typing replaces
it; don't send ⌘A first, which can end the edit.

A set replaces all of a field's value with plain text, so one that would
flatten a formatted editor is refused (3.0): a web editor with a heading, a
list, a link, a table or an image in it, or a text view of the Mac's own with an
image or a list. The error says what it holds and to select what is to be
replaced and `type` or `paste` over it. Emptying the field (`""`) is let
through. Several plain paragraphs don't count, since a code editor's lines and a
chat's are blocks as well; nor do fonts and colours; nor links in a native text
view, which may be ones the app found by itself.

# Key combinations

A combination names characters, not key positions: `cmd+z` means "the key
that types z", wherever the user's layout has it
([#15](https://github.com/TheRogue76/macos-harness/issues/15)). Apps work
out the characters of a key event from its key code and modifiers through
their own layout, so the key code has to be the one that layout puts the
character on; US positions sent ⌘Y for ⌘Z on German QWERTZ.

- **Printable keys** are looked up in a table built from the current
  layout's Unicode data (the layout an input method types with, when one is
  selected): the key that types the character on its own, else with Shift,
  and Shift is then added to the event. With ⌘ in the combination the
  layout's ⌘ layer is searched first, because some layouts type other
  characters with ⌘ held: Dvorak – QWERTY ⌘, Russian and Greek switch to
  QWERTY. So on French AZERTY `cmd+a` goes to the US Q key, and `cmd+1` to
  the &/1 key with Shift, because AZERTY types digits with Shift, even
  with ⌘.
- **Named keys** (return, tab, space, delete, esc, arrows, home, end, page
  keys, f1–f12) keep their fixed codes on every layout.
- **Fallback:** a character the layout can't type with or without Shift
  (`[` on German needs ⌥), or a layout without Unicode data, gets its US
  position. Characters beyond the US set (`cmd+ö` on German) are accepted
  when the layout has them.
- **The display** stays as written: `cmd+1` reads ⌘1 even when Shift is
  added.
- The table is built once per input source and keyboard type and rebuilt
  when either changes; reading the input source happens on the main thread.
- **Not affected:** typed text, which carries its characters in the event,
  so the key code doesn't matter. **Not changed:** simulators, whose keys
  and typed text still use US positions (see [iOS
  Simulators](/design/ios-simulator.md)).

# Stops

The menu bar panel's Pause and Stop, and ⌃⌥⌘. anywhere, stop one agent or
all of them; calls then fail with "the user stopped …" until the user
resumes from the panel. Stops are saved, so restarting the helper doesn't
clear them: agents with a shell could otherwise restart it to get around a
stop. (That's a guard against mistakes, not a security boundary: an agent
running as the user can edit the helper's settings.)

# Out-of-process file panels

Open and Save panels run in "Open and Save Panel Service (<app>)". AX
reaches them through the app's own tree, but keys sent to the app don't.
`key` notices an open sheet and posts to the panel's process instead, so ⇧⌘G
(Go to Folder) and Return work.[^acceptance] The process is found by the app
responsible for it, since two copies of a browser have services of the same
name. An app started from a terminal isn't responsible for its own, so the
only service with the app's name will do, unless another copy of the app is
responsible for that. When it can't be told, the keys aren't sent.

`choose-file` answers an open panel, a sheet or a window of its own, without
the real keyboard and with the user's app left in front
([how, and what was tried](/research/file-panels-in-the-background.md)): it
makes the panel's window its app's key window, sends ⇧⌘G to the service, puts
the path in the Go to Folder field through accessibility, focuses that field
and sends Return. Open is pressed only when what the panel has selected is the
file asked for, by the URL the panel gives it and the file on the disk that
means, so a file that was selected before, another of the same name or another
suggestion isn't opened. For a folder, the panel has to show it with nothing
selected, or have it selected: a file left selected in it is deselected first.
It is done when the panel has closed after that. A panel that closes earlier
was cancelled, which is an error, and an app that doesn't answer for a moment
hasn't closed it.

It takes a turn with the mouse and keyboard, since the app's windows share the
panel's process, looks for a stop before every key and before Open, waits
until the user stops typing when another window of the same app has the keys
and gives them back to it. With a window named it answers only that window's
panel.

If the field doesn't come up after two tries the real keyboard sends ⇧⌘G and
Return, the app comes to the front and the front goes back. The path must be
whole (`~` is fine) and exist. No panel, and a save panel, are refused. A
panel that doesn't take the file stays open and the error says so. One that
takes only folders, or files of one type, shows the others dimmed, and Open
would hand over a dimmed file all the same, so those are refused.
The panel's own elements are left out of the changes, since they are the
user's files.

# On screen

Each action shows a ripple where it acted, the window outline with
"<agent> · step N", and the "<agent> is driving" panel for 8 s. Pause stops
that agent; Stop stops everyone (see [the UI design](/design/ui-control-tower.md)).
Real input shows them before it starts, not after.

# Pointing something out

`point <el> [<note>]` shows the user where something is and presses nothing.

- It goes through `act` as the action `point`, so finding the element, claims
  and the policy are the same as for a press, and it scrolls the element into
  view as `scroll-to` does.
- It is drawn over everything, so it is refused while another window covers
  the element: the ring would be around the wrong thing.
- It stays 4 s and a little more for a long note, and clicks go through it.
- Desktop apps only, on the Mac and on Linux. A simulator and Android refuse
  it. What differs on Linux is in
  [Control Tower](/design/ui-control-tower.md#linux).

[^acceptance]: M2 acceptance run
[^m3]: M3 acceptance run
[^s4]: "S4: background input"
[^one-timing]: The one timing, before and after
[^heldlinux]: Held keys and scrolls on Linux
