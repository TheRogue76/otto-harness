---
type: Design
title: "The lines cover what the tools do"
description: "Step 2a of 3.0: how `do` came to have a line for what the 24 MCP tools of 2.x did without a change in the helper: the element forms, when `read` scrolls a list, how `expect`, tabs, `launch`, `device`, `build` and `record` are written, how `help` and the descriptions stay in step, and what has no line."
tags: [design, 3.0, lines, mcp, parser, help]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T12:00:00Z }
---

# What it is

[Otto live](/design/live.md) began with 13 lines. This step adds the
rest, each one mapped onto a request the helper already answers, so the
three-tool API of 3.0 can do what the 24 tools do. Nothing was removed
and the timing of a reply is as it was. The parser, the runner and the
wording were shared by `otto live` and `do`; [step 3](/design/three-tools.md)
removed `otto live` and the 24 tools, and `do` has every line.

# Naming an element

Every line that takes an element takes the forms a listing prints:

| Form | Sent as |
|---|---|
| `k12` | the ref |
| `"Save"` | the text |
| `button "Save"` | the text and the role |
| `#save-button`, `textfield #name` | the identifier, with the role if given |
| `exactly "Save"`, `button exactly "Save"` | the text, which has to be the whole label, value or identifier |

- A listing now prints an unlabelled element's identifier as `#name`
  where it printed `id=name`, so that what is copied is what is taken.
  An identifier with a space is `#"my id"`.
- `exactly` (step 5) is for what is hard to undo. Without it a label that holds
  the text is taken when nothing is called just that, so `press "Delete"` can
  reach "Delete All"; with it that is refused. An exact match anywhere in the
  window comes before a longer one in view either way
  ([actions](/design/actions.md)), but a phone's list doesn't say what is
  further down.
- A word before a quote or a `#` is a role when it is one of the roles a
  listing prints (`Render.printedRoles`), in any case. Taking any word
  made `wait gone the "Loading"` a wait for a role called "the", which is
  gone at once.
- What a listing prints is what a line reads back: the quotes in a label
  are escaped, a label cut to a listing's length is taken as the start of
  one, and ` ⏎ ` as a line break.
- The helper searches by nearly every printed role word as it stands.
  `securefield` is sent as `AXSecureTextField`; a phone's `screen` has
  no role to search by and is sent as the label alone.
- `look` and `see` need a ref, so any other form is read for its ref
  first, with `visible` set: a plain read of a long table would page
  through all of it.

# When `read` scrolls

`read` on a table reads it to its end, and on a list as far as the helper
can say. Whether that takes scrolling is decided here, not by the caller.

1. A plain `read <el>` asks for `read`. A table comes back whole from
   that, since the helper pages through its rows.
2. It goes on to `collect` only when the helper says that part is
   missing: a table with fewer rows read than it holds, or a list or
   scroll area with the `partialList` notice, which comes with the list
   itself as well as with something that holds one. When the scrolling is
   refused, as in a read-only app or a window another session holds, the
   text already read is given with a note.
3. With `until <text>` or `max <n>`, any list or table is collected.
   Something that holds neither is refused.
4. `read page` never scrolls by itself. With `until` or `max` it
   collects the page's articles or its rows, whichever the page itself
   has more of, then the other, then its fullest list.

The helper says `partialList` only when it knows that items are missing: a
Mac scroll area gives the height of all it scrolls over (`AXContentSize`),
which is compared with what was read; a simulator's list has it while it can
page up or down, and Android marks what can scroll. So a short list comes
without a note, and a long one is scrolled by a plain read. On Linux a GTK
scroll bar's limits give the height, and in a web page a list box taller
than the items made in it; nothing else there tells, so nothing is said.

Reading by scrolling starts at the top of any list and tells items with the
same text apart ([collect](/design/collect.md)). A list out of view is
scrolled to first, since a listing of it is empty. The reply says so when the
list couldn't be scrolled to its top, and for a helper that doesn't say where
it started, unless the columns show that it was a Mac table.

A list on a web page read plainly isn't scrolled: its tree usually
holds every item, in view or not, and nothing tells a page that loads
more as it scrolls from one that doesn't. `until` and `max` are the
caller's way to say so.

The items' role comes from a listing of the element: rows, else
articles, else the commonest kind of child of the fullest list. A
listing leaves out unlabelled groups, which is what the items of a web
list are, so for a list that shows none `AXGroup` is tried first and
the kind that shows second. `collect` gives at most 500 items, so it is
asked again with `continue` until the end, `until`, `max` or 45 seconds.

The reply says how many items and why it stopped, and gives each with
its ref. A reply holds 20,000 characters; when there is more, a list read
`until` a text keeps its last items, where the text is, and any other
its first. An item longer than that by itself is cut.

# Text

The rest of the line is the text exactly as written, unless the whole of
it, spaces at the ends aside, is one string in double quotes. Only then
are the quotes taken off and `\n`, `\t`, `\"` and `\\` read, so `type
C:\temp\new` types what it says.

A text that opens with a double quote and doesn't close it is refused by
every line that takes one. A caller that writes a real line break inside
quotes has its text cut there, and the rest would run as commands: `paste
"Dear all,⏎quit⏎thanks"` would quit the app. The refusal says to write `\n`,
and since a failed line stops the call, nothing after it runs. `lines` given as
a list isn't cut: each text is one command, line breaks and all.

`wait` is stricter, because a text no one meant is gone at once: what
starts like an element or a quoted text and goes on with anything but
`within <seconds>` is refused, and so is a quote in the middle. When what
should go wasn't there at the first look, the reply says so.

# Points

A point is a pixel of the last picture of its window. The server
replaces its session whenever a call names another app or window, so the
pictures' measures are kept beside the sessions, by window. A call that
names no window takes the app's last picture, and the action goes to the
window that picture shows. A point for a window with no picture is
refused. `find ocr` answers in the same pixels; when the window has no
picture of the whole of it, it answers in the window's own points, which
count as its picture from then on.

# The other lines

- **`expect`** checks as a flow's `expect` does, with the same code, for
  5 seconds unless `within <seconds>` says otherwise. A ref needs one
  check more: the helper goes on reading an element that a closed sheet
  has left behind, so the element counts as there only when a search of
  its own window for its role and the start of its text finds the same
  ref. `wait` with a ref is the same check. `count <n>` searches for one
  more than it expects, in flows as well, which stopped at 20 before.
- **`wait <seconds>`** pauses, for 30 seconds at most. A bare `wait` has the
  helper watch the window until it has stopped changing, whatever came before
  it ([actions](/design/actions.md)): `settled`, or `still changing after 5 s`.
  It asks for one second at a time, so that a call that is cancelled stops
  waiting.
- **`read <el> more`** goes on after the last item the last read of the element
  gave. The helper knows which items it gave (`collect`'s `continue`), and the
  session keeps those a reply had no room for.
- **`find #name`** looks for the text `#name` first and for the identifier only
  when nothing holds it, since the name of a channel is written the same way.
- **`drag … hold <seconds>`** keeps the button down that long before moving.
- **`tab` and `close-tab`** look the title up in `tabs` and act on the
  ref. A plain search by text in a browser window prefers the page. A
  ref or an identifier has to be one of those tabs. Closing presses only
  a button known as Close by its label, subrole or identifier, or uses
  the action a tab without one has, as in
  [Safari](/design/chromium-and-canvas.md); a tab with neither is
  refused with the shortcut to use. A window's only tab is never closed,
  since the window would close with it; the refusal names `window close`.
- **Lines that read** show the window after the action before them: since
  step 4 the helper has every read wait for it
  ([when an action answers](/design/actions.md)).
- **`go` and `open`** send a browser to an address through its address bar,
  which has a [note of its own](/design/browser-addresses.md). An address ends
  at the first space, so one with a space in it goes in double quotes; `in`
  after it takes a tab as `tab` does.
- **`launch`** stays outside the session, since a
  session can't start in a named window of an app that isn't running. Whether
  a running app is left as it is, asked for a window, or waited for because it
  is closing is the helper's to decide, so the line asks it each time.
  A bare word such as `launch Notes` is refused: it would be taken for
  a file. When the connection closes after the launch was sent it isn't
  sent again, since that could start a second copy.
- **`menu` and `menus`** start at the menu bar extras with `extras` in
  small letters and no quotes; any title can sit in quotes, where it may
  hold a `>`.
- **`drag … in <place>`** takes the place as a window's ID, then as a
  title of one of the app's windows, then as an app.
- **`window`** says when its effect wasn't seen, beside any notice.
- **Without pictures** (`--no-pictures`) there is no `see` line, and
  `help` leaves the lines about pictures out.
- **`device`** is written the same for both kinds and becomes the
  `simulator` or the `android` request by the app the lines are for.
  `launch` and `quit` start and stop an app on it, as the lines of those
  names do on the computer.
- **`build`** builds for the simulator when the app is `sim:<device>`.
- Options are `name=value`, and a value with spaces goes in double
  quotes. An option that isn't known is refused, not opened as a file.
- **A picture** from `see` comes after the text that ends with its reply
  line; until this step it came before.

# `help` and the descriptions

`Lines.verbs` holds everything said of a command: its lines in the
list, what more there is to know, and examples. The description of `do`,
`help`, `help <command>`, the generated reference and the
list of words in "isn't a command" are all made from it, and tests
parse every example. The description of `do` has to stay under 4,096
characters, where Claude Code cuts one; a test checks that. A line's
detail goes in what `help` adds, not in the list.

# What flows and the command line added

[Step 5](/design/command-line.md) made these lines the steps of a flow and the
arguments of `otto do`. What their checks needed and no line said yet:

- **`expect <el>`** with nothing after it: the element is there.
- **`expect <el> holds "text"`**: its label or value holds a text, where the
  text alone is the whole of it.
- **A role alone** (`expect link`, `expect row count 3`): any element of it. Only
  `expect` and `read every` take one, since a bare word is a text to `wait` and
  a label to `press`.
- **`ocr "text"`** in place of an element, in `expect`, with `gone` too, and in
  the pointer's lines: the text is found in the window's pixels when the line
  runs, where `find ocr` gives a point for a later one.
- **`read every <el>`** reads each element that matches, scrolling the window
  for more: a list's items by what they are, for a list whose items share the
  screen with other things and can't be told by their commonest kind.
- **`expect items <n>`, `expect first item "…"`, `expect last item "…"`** check
  what the last read of a list in the session gave, all of it and not only
  what the reply had room for. A read is a line of its own, so a list is read
  once however much is checked, and `max`, `until` and `more` mean what they
  do for `read`. They don't try again: the read is done. After a plain read of
  a list that fits, whose text was given whole, the items are looked up then.
- **`record frames <file> [every=<seconds>] [folder=<path>]`** needs no app.

`wait <text>` has no form for a role alone: `wait article` waits for the text.

# Choosing, and answering a file dialog

- **`select <el> <option>`** and `set` on any control are the helper's work
  ([actions](/design/actions.md)). What follows the element is the option, to
  the end of the line; an unquoted label can't be told from an option, so
  `select My notes` is still one label.
- **`choose-file <path>`** sends the path as it is written, so a path that
  isn't whole is refused by the helper and not read against the folder the
  MCP server runs in.
- **`find`** gives a match inside a table row with the row's text, cut to 120
  characters.

# What has no line

What the options of 2.x's command line did and no line does is in
[the command line](/design/command-line.md). What the parameters of the 24
tools did and no line does, dropped on purpose: `links`, a snapshot's `since` and limits,
`visible` on a read, `count`, a screenshot's `labels`, `grid` and size,
`diff=false`, a menu's `depth`, choosing a menu item without bringing the app
forward (but for `--background-only`, where it never is), choosing from the
menu bar extras without the extra's name, pasting with the real keyboard, a
quit's timeout, `collect`'s `key`, background apps in `apps`, and `doctor`. The helper lost the code behind most of these after 3.0.0.
`wait ocr`, `type real` and `menu real extras` came with [step 3](/design/three-tools.md).
