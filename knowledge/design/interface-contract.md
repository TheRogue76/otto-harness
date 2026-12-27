---
type: Design
title: Interface contract and compatibility
description: "What agents, scripts and flows can rely on from 3.0 until 4.0: the three tools, the lines and how they name an element, a point and an address, the marks and outcomes of a reply, the twelve commands with their exit codes and JSON, the keys of a flow, and the effect, via, change, notice and error vocabularies; and how a name changes."
tags: [design, interface, compatibility, mcp, cli, lines, flows, errors, 3.0]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T08:30:00Z }
---

# What's stable

From 3.0, what this note lists changes only in a major release. The detail
of each part is in the reference generated from the code:
[the lines](../../docs/reference/lines.md), [the MCP server](../../docs/reference/mcp.md),
[the command line](../../docs/reference/cli.md), all on one page in
[the API at a glance](../../docs/reference/api.md).

**Not covered**: the wording of replies, messages, notices and
descriptions, the order of JSON fields, how long things take, how much a
listing or a reply holds, and refs, which last as long as the app and the
helper. A program reads marks, codes and kinds, not sentences. Hidden
commands (`spike`, `parse`) and the helper's own socket protocol, which only
an `otto` of the same build speaks, aren't covered either.

**Additions come in any minor release**: a new line, option, command, tool
parameter, flow key, JSON field, notice kind, `via` value or error code. So
a client ignores what it doesn't know.

# The three tools

| Tool | Parameters |
|---|---|
| `look` | `app`, `window`, `find`, `inside`. With no `app`, the running apps |
| `do` | `lines` (required; a text with one command a line, or a list with one command each), `app`, `window` |
| `see` | `app` (required), `window`, `on` |

- `look` and `see` are marked read only, `do` isn't, and all three are
  marked to be always loaded. With `--no-pictures` there is no `see`.
- `app` is a name, a bundle ID, a process ID or an app's path;
  `sim:<device>` a simulator and `android:<device>` an emulator or phone,
  where `booted` is the only one running. `window` is an ID or part of a
  title, by default the focused window.
- A call without `app` runs only the lines that work in none: `clipboard`,
  `build`, `build status`, `record stop`, `record frames`, `device list`,
  `wait <seconds>` and `help`.
- A parameter a tool doesn't have, or an empty one, is refused.

# The lines

A line is a command word and what it needs. The words, with their forms and
options as the [reference](../../docs/reference/lines.md) gives them:

| For | Words |
|---|---|
| Looking | `look`, `find`, `read`, `see`, `menus`, `windows`, `tabs`, `clipboard` |
| Waiting and checking | `wait`, `expect` |
| Acting on an element | `press`, `select`, `set`, `focus`, `type`, `key`, `paste`, `choose-file`, `scroll-to` |
| The pointer | `click`, `hover`, `long-press`, `scroll`, `swipe`, `drag` |
| Menus, windows and tabs | `menu`, `window`, `tab`, `close-tab`, `reload`, `go`, `open` |
| Apps | `launch`, `quit` |
| Devices, builds and films | `device`, `build`, `record` |
| Help | `help` |

- **Lines that read** wait for the window to settle first; the others answer
  as soon as their own outcome is known
  ([when an action answers](/design/actions.md)).
- **A failed line stops the lines after it**, which aren't run.
- **A text runs to the end of its line** as it is written. When the whole of
  it is in double quotes they are taken off, and `\n`, `\t`, `\"` and `\\`
  are read. A quote left open is refused.
- **A slider or stepper** takes the number to reach, on the scale the listing
  shows, which is 0 to 1 on an iOS simulator.
- **Options** are words, or `name=value` with a value in double quotes when
  it holds spaces: `launch new arg="--name=My app"`. One the line doesn't
  have is refused.
- **`real`** after `click`, `scroll`, `type`, `key` or `menu` asks for the
  user's own mouse or keyboard.

## An element

Every line that takes an element takes each of these, as a listing prints
them:

| Form | Names |
|---|---|
| `k12` | The element a listing gave this ref |
| `"Save"` | The one whose label or value holds the text; one that is exactly the text comes first. An identifier counts too for an element without a label, such as a field, never to pick one that is called something else |
| `button "Save"` | The same, among elements of that role |
| `#save-button`, `button #save-button`, `#"my id"` | The one with that identifier |
| `exactly "Save"`, `button exactly "Save"` | The one whose whole label or value is the text, and no longer one |

When several fit equally well it is an error (1009), never a guess. Two forms are for some
lines only: a role alone (`expect row count 3`, `read every article`), and
`ocr "Total"`, a text drawn in the window's pixels, in `expect` and in the
pointer's lines.

## A point

`120,45`, in the lines of the pointer, is a pixel of the last picture this
session took of the window. It is refused when there is no picture, and once
the window has another size. In a flow it is a point of the window, from its
top-left corner.

## An address

`go` and `open` take `http`, `https` and `file` addresses and `about:blank`. A
name without a scheme gets `https://` (`example.com`), and this computer's own
(`localhost`, `127.0.0.1`, `[::1]`) `http://`. An address ends at the first
space, or goes in double quotes. Refused, before anything is sent (exit code
64):

- every other scheme, `javascript:` and `data:` among them;
- a name and password in the address;
- what a browser would search the web for: a site that doesn't parse or can't
  exist, and a port that isn't a number from 1 to 65535.

`go` without `in <tab>` loads nothing when another tab shows than the one the
caller left; the error names both. `go … in <tab>` insists, and after a `look`
or `tabs` the tab showing is the one the caller knows
([going to an address](/design/browser-addresses.md)).

`launch` takes web addresses with their scheme (`https://example.com`) and
paths; a path that isn't whole starts from the caller's folder, or the flow's.

The journal and `flow export` keep an address without its query and fragment,
and without a name and password.

# Replies

Each line gets one line back, in order. It starts with a mark:

| Mark | Meaning |
|---|---|
| `=` | It ran. What follows is what changed, or what was asked for |
| `!` | It failed, and why, or it wasn't run because a line before it failed |
| `~` | A change that landed after a reply had been given |

**An action has one of three outcomes**, given as `effect` in the JSON and in
words in the reply:

| `effect` | Meaning |
|---|---|
| `confirmed` | The window changed, or the action's own result was read back: the value a `set` left, the window a `window` line was for. What is as asked already counts |
| `unverifiable` | It was delivered and nothing has shown yet, or it may have worked without anything to see, or a `set` left a value that isn't what was asked and may still be right |
| `noChange` | It was delivered and nothing changed once the window had settled, or the app put its own value back. Never in a reply given before that |

An action whose own result turns out not to be there, such as a value that
didn't take or a window that didn't come forward, fails (1003); that is no
`noChange`.

# The command line

Twelve commands:

| Command | Options |
|---|---|
| `look` | `-a`/`--app`, `-w`/`--window`, `--find`, `--inside`, `--json` |
| `do [<line> …]` | `-a`/`--app`, `-w`/`--window`, `--json`; without lines, those of standard input |
| `see` | `-a`/`--app`, `-w`/`--window`, `--on`, `-o`/`--out`, `--json` |
| `ask <request …>` | `-a`/`--app`, `-w`/`--window`, `--json`; which requests it knows isn't covered, since more are added |
| `flow run <paths>` | `--var name=value`, `--junit`, `--artifacts`, `--record off\|failures\|always`, `--json` |
| `flow check <paths>` | `--var` |
| `flow export <session>` | `--name`, `--out`, `--journal` |
| `journal [<session>]` | `--limit`, `--json` |
| `doctor` | `--report`, `--out`, `--include-titles`, `--json` |
| `setup [<agent>]` | `--yes` |
| `permissions [status\|grant\|reset] [<item>]` | `--yes`, `--json` |
| `stop`, `resume` | `--json` |
| `mcp` | `--background-only`, `--no-pictures` |

Three environment variables: `OTTO_BACKGROUND_ONLY=1` does for the commands
what `--background-only` does for the server; `OTTO_LAUNCH=child` and
`OTTO_AUTO_APPROVE=1` are for CI ([flows](/design/flows.md)). The policy file
is `~/.config/otto/policy.yaml`, with `blocked`, `read_only` and
`background_only` ([policy](/design/journal-and-policy.md)).

## Exit codes

| Code | When |
|---|---|
| 0 | Every line ran; the command did what it was asked |
| 1 | The first line that failed was carried out and failed; a flow failed; any other error |
| 64 | The first line that failed couldn't be read, or an option or command couldn't |

## JSON

`look`, `do`, `see` and `ask` print a list with one result for each line:

| Field | Holds |
|---|---|
| `line` | The line; absent when the call was refused whole |
| `status` | `ran`, `failed` or `notRun` |
| `reply` | What the line answered, without its mark |
| `result` | The helper's result: for an action `app`, `window`, `element`, `performed`, `via`, `changes`, `moreChanges`, `notices`, `effect`, `suggestion`, `following`, `focus`, and for `go` and `open` `page` (`state` as `loaded`, `loading`, `stayed` or `closed`, `asked`, `url`, `title`); for a line that reads, what it read |
| `path` | The file a picture was saved in |
| `error` | `code` and `message` |
| `later` | The changes that landed after the reply |

`flow run --json` prints a result for each flow (`name`, `path`, `passed`,
`skipped`, `milliseconds`, `failure`, `artifacts`) with its `steps`
(`phase`, `index`, `summary`, `status` as `passed`, `failed` or `skipped`,
`message`, `milliseconds`, and `effect` for an action). The other commands
print the object they are about, and any of them that fails prints
`{"error": {"code", "message"}}`.

# Flows

| Where | Keys |
|---|---|
| The file | `name`, `app`, `vars`, `policy` (`blocked`, `read_only`, `background_only`), `private`, `platforms`, `min_macos`, `skip_if_running`, `setup`, `steps`, `teardown` |
| A step | A line; or `do` with a line, or `shell` with a command, and beside it `app`, `window`, `as`, `only_if`, `if_launched`, `refused`, `platform` |

`${name}` is a variable anywhere; `${home}` and `${flow_dir}` are there
already. A key there isn't, and a line that can't be read, are errors. What
each key means is in [the guide](../../docs/flows.md).

# Vocabularies

## via

How an action reached the app.

| Value | Meaning |
|---|---|
| `AX` | An accessibility action or attribute, on the Mac |
| `AX (the on-screen keyboard)` | A simulator key pressed on iOS's on-screen keyboard |
| `background keys` | Key events posted to the app without bringing it to the front |
| `background click`, `background scroll` | Mouse events posted to the window without moving the cursor ([S9](/research/s9-background-clicks.md)) |
| `real input` | The real mouse and keyboard, with the guard rails |
| `at-spi` | An accessibility action, on Linux |
| `virtual-pointer`, `virtual-keyboard` | The desktop's own input, on Linux |
| `dbusmenu`, `status-notifier` | A tray icon's menu, or the icon itself, on Linux |
| `adb` | An Android `input` command |

## Change kinds

`added`, `removed` and `changed`, in `changes`.

## Notice kinds

Notices are in a result's `notices`, each with a `kind` and a `message`.

Of a window that was read:

| Kind | Meaning |
|---|---|
| `systemDialog` | A system dialog is in front |
| `notFrontmost` | The app isn't frontmost |
| `disabledBehind` | `menus` listed disabled items of an app that isn't in front, which can be the only reason |
| `sheet` | A sheet is open on the window |
| `minimized` | The window is minimized |
| `otherSpace` | The window is on a Space (desktop) that isn't showing: reading and background input work, real input doesn't |
| `secureInput` | Secure Input is on; typed keys will be blocked |
| `hidden` | Password fields, or all of a password manager's window, are blacked out in the picture |
| `dryRun` | What the action would do; nothing was done |
| `truncated` | Limits left elements out |
| `offscreen` | Elements are scrolled out of view |
| `rowsOutOfView` | A table shows only its rows on screen; `read` gives the rest |
| `partialList` | Only part of a list's items was read; `read` on the list gives all of them |
| `notFromTop` | The list couldn't be scrolled up to its top, so reading started where it stood |
| `incompleteRows` | Some of a table's rows came back without all their cells, left empty in place |
| `tableItems` | The items read are cells or text inside a table, not its rows |
| `listStuck` | The list didn't scroll on through accessibility, so only what it held was read (Linux) |
| `treeEnabled`, `treeHidden` | A Chromium app's tree was switched on, or stays hidden: a browser's page counts as hidden after 2 s without elements |
| `toolbarOnly` | The text is only in a browser's own toolbar, tabs or address bar, not in the page |
| `tabChanged` | The browser tab showing isn't the one that showed after the session's last action in that window; with an action too |
| `coveredPage` | Other windows hide all of a browser's window, so its page may have stopped drawing; with an action too |
| `windowRelative` | Positions are the window's own, since the desktop doesn't say where windows are (Linux) |
| `simulatorLoading` | Device Hub doesn't list the simulator's elements yet |
| `secure` | A password field; its text isn't shown (Android) |

Of a picture:

| Kind | Meaning |
|---|---|
| `blank` | The picture is blank |
| `scaled` | The picture is smaller than the window, by the scale it gives |
| `covered` | The picture shows another app's window in front (Sway) |

Of an action:

| Kind | Meaning |
|---|---|
| `windowOpened`, `windowClosed` | A window opened or closed |
| `stillOpen` | A window asked to close is still open |
| `appQuit` | The app quit after the action closed its last window |
| `dialogInFront` | The window came forward, and a sheet or dialog of the same app has the focus in front of it |
| `activated` | The app was brought to the front |
| `raisedByFocus` | The window was focused because the app can't raise it |
| `frontRestored` | The front was given back |
| `cursor` | The cursor stays over a hover target |
| `editing` | A text field holds the value `set` gave it and nothing outside it changed, so the app may take it only when editing ends |
| `valueReverted` | The element took the value, then went back to what it held or was emptied |
| `addressNotLoaded` | The text stands in a browser's address bar, but no page was loaded |
| `pageLoaded` | After `go` or `open` had answered that the page was still loading: it has loaded, or the tab kept what it had |
| `fieldHoldsText` | Nothing else changed after `type` or `paste`, but the field holds the text |
| `fieldUnreadable` | Nothing visible changed and the field's value can't be read |
| `typedTextMissing` | The field lacks some of the characters typed or pasted |
| `outsideTree` | The field that took the text isn't inside the window `find` reads |
| `focusUnknown` | Accessibility didn't know the focus, so keys went to the window wherever the caret is |
| `keyWindow` | The window was made the app's focused one before keys went to it, or keys went to another window of the app |
| `userInWindow` | The user was working in another window of the app, so the keys waited for a pause |
| `userTyped` | The user typed while the keys were elsewhere, or while a menu was open |
| `panel` | Keys went to an open file panel's process |
| `clipboardChanged` | The clipboard changed while pasting, so it wasn't put back |
| `pasteTyped` | The desktop can't lend the clipboard, so the text was typed instead (GNOME, KDE) |
| `changedOutOfView` | Elements scrolled out of view changed, and nothing in view did |
| `pixelsOnly` | Only the pixels changed |
| `unconfirmed` | The app didn't confirm the action |
| `backgroundUnconfirmed` | A background click or scroll showed no effect and wasn't repeated |
| `backgroundNoEffect` | A background click or scroll couldn't be sent, or a right-click opened no menu, so the real mouse was used |
| `backgroundSkipped` | The target ignores background clicks, so the real mouse was used |
| `backgroundOff` | The user turned background clicks and scrolls off, so the real mouse was used |
| `backgroundOnly` | Agents work in the background only, so a menu command didn't bring the app forward |
| `waitedForInput` | It waited for another session's real input |
| `modifiers` | A stuck modifier was released first |
| `menuOpen`, `menuStayedOpen`, `noMenu`, `windowNotMenu` | What a menu bar extra did |
| `hiddenExtras` | The extras macOS hid behind « were shown to reach one |
| `floated`, `scratchpad` | The window floats now, or went to the scratchpad (Sway) |
| `keyboardHidden` | The keyboard covered the element, so it was hidden first (Android) |
| `longPress` | A right-click became a long press (Android) |
| `deviceHub`, `deviceHubRestarted` | Device Hub couldn't show a booted simulator, or was restarted |
| `failed` | An action that had answered failed after all |

Of a launch:

| Kind | Meaning |
|---|---|
| `opened` | Where a running browser opened the files or addresses: the window and the showing tab's ref |
| `launchArgumentsIgnored` | The app was already running, so the options weren't applied |
| `napArgumentDropped` | The app quit when it was started with App Nap off, so it was started again without that |
| `noWindow` | The app started and showed no window in time (Linux) |
| `ownCopy` | The app didn't hand the file over to the copy that runs, and this is another one (Linux) |
| `openedElsewhere` | The browser put the tab in a window another session works in, by itself (Linux) |
| `stillOpening` | The command that was to have a running app open a file neither ended nor showed a window (Linux) |
| `launchOptionsIgnored` | Options that do nothing on Linux: `appearance`, `language`, `locale`, and `activate` for a running app |
| `screenLocked` | The screen is locked, so the app's windows won't show until it's unlocked |

## Error codes

`--json` gives the code with the message. The text of a reply, over MCP
too, is the message alone.

| Code | Name | Meaning |
|---|---|---|
| -32700, -32600, -32601, -32602, -32603 | JSON-RPC | Parse error, invalid request, unknown method, invalid parameters (a line that can't be read), internal error |
| 1001 | pairingDenied | The user declined or hasn't answered the pairing prompt |
| 1002 | permissionMissing | The helper lacks a permission of the system |
| 1003 | failed | Valid, but couldn't be carried out (the catch-all) |
| 1004 | stoppedByUser | The user stopped this agent |
| 1005 | blockedByPolicy | The policy blocks the app, makes it read-only, or keeps agents in the background |
| 1006 | windowClaimed | Another session is working in the window |
| 1007 | inputBusy | Other sessions held the real mouse and keyboard too long |
| 1008 | notFound | Nothing matched the element, menu item or text named |
| 1009 | ambiguous | Several elements matched |
| 1010 | disabled | The element, menu item or extra is disabled |
| 1011 | timedOut | The client stopped waiting for the helper; the request may still finish |
| 1012 | declined | The user was asked before the step and said no, or didn't answer |

# How a name changes

Within 3.x a new name is added beside the old one, which goes on working as a
hidden alias: it is no longer in the help, the descriptions or the
reference, and using it says what to write instead, on standard error for a
command, a note in the reply for a line. The old one ends with the next major
release, whose notes name it. Nothing of it stays in the code then.

What 3.0 ended is in [Moving to Otto 3](../../docs/moving-to-3.md), and why
nothing of it was carried along in [the decisions](/plan/otto-3.md).
