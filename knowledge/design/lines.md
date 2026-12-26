---
type: Design
title: "The lines cover what the tools do"
description: "Step 2a of 3.0: how `otto live` and `do` of the slim MCP profile came to have a line for what the 24 MCP tools do without a change in the helper: the element forms, when `read` scrolls a list, how `expect`, tabs, `launch`, `device`, `build` and `record` are written, how `help` and the descriptions stay in step, and what has no line."
tags: [design, 3.0, live, lines, mcp, slim, parser, help]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T12:00:00Z }
---

# What it is

[Otto live](/design/live.md) began with 13 lines. This step adds the
rest, each one mapped onto a request the helper already answers, so the
three-tool API of 3.0 can do what the 24 tools do. Nothing was removed
and the timing of a reply is as it was. The parser, the runner and the
wording are shared by `otto live` and `do`, so both have every line.

# Naming an element

Every line that takes an element takes the forms a listing prints:

| Form | Sent as |
|---|---|
| `k12` | the ref |
| `"Save"` | the text |
| `button "Save"` | the text and the role |
| `#save-button`, `textfield #name` | the identifier, with the role if given |

- A listing now prints an unlabelled element's identifier as `#name`
  where it printed `id=name`, so that what is copied is what is taken.
  An identifier with a space is `#"my id"`.
- A word before a quote or a `#` is a role when it starts with a small
  letter, as every printed role does, or is one of the common roles in
  any case. So `Button "Save"` is a role and a label, while
  `set Name "Ada"`, where the quotes are missing from the label, still
  gets the refusal that says so. The grammar's own words (`to`, `down`,
  `until`, `within` and the like) are never roles.
- The helper searches by nearly every printed role word as it stands.
  `securefield` is sent as `AXSecureTextField`; a phone's `screen` has
  no role to search by and is sent as the label alone.
- `look` and `see` need a ref, so any other form is read for its ref
  first, with `visible` set: a plain read of a long table would page
  through all of it.

# When `read` scrolls

`read` on a list or a table reads it to its end; whether that takes
scrolling is decided here, not by the caller.

1. A plain `read <el>` asks for `read`. A table comes back whole from
   that, since the helper pages through its rows.
2. It goes on to `collect` only when the helper says that part is
   missing: a table with fewer rows read than it holds, or a list or
   scroll area with the `partialList` notice.
3. With `until <text>` or `max <n>`, any list or table is collected.
   Something that holds neither is refused.
4. `read page` never scrolls by itself. With `until` or `max` it
   collects the page's articles or its rows, whichever there are more
   of, else its fullest list.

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
its ref. Lists, tables and pages may fill 20,000 characters; when there
is more, a list read `until` a text keeps its last items, where the
text is, and any other its first. The text of any other element is
still cut at 2,000 characters, which was set for small local models and
is to be raised when `do` replaces the `read` tool.

# The other lines

- **`expect`** checks as a flow's `expect` does, with the same code, for
  5 seconds unless `within <seconds>` says otherwise. A ref needs one
  check more: the helper goes on reading an element that a closed sheet
  has left behind, so the element counts as there only when a search of
  the window for its label finds the same ref.
- **`tab` and `close-tab`** look the title up in `tabs` and act on the
  ref. A plain search by text in a browser window prefers the page.
  Closing presses the tab's Close button, or its only button where the
  browser speaks another language. Safari gives a tab no such button,
  and the line says so and names the shortcut.
- **Lines that read and whose request would cut a live wait** (`menus`,
  `windows`, `tabs`, `clipboard`, and the scrolling of `read`) first let
  the running action finish, so they show what it did.
- **`launch`** stays outside the session in the slim profile, since a
  session can't start in a named window of an app that isn't running.
  A bare word such as `launch Notes` is refused: it would be taken for
  a file.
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

`LiveLines.verbs` holds everything said of a command: its lines in the
list, what more there is to know, and an example. `otto live
--describe`, the description of `do`, `help`, `help <command>` and the
list of words in "isn't a command" are all made from it, and tests
parse every example. The description of `do` has to stay under 4,096
characters, where Claude Code cuts one; a test checks that. A line's
detail goes in what `help` adds, not in the list.

# What has no line

Waiting for the helper: `select` with an option, `choose-file`, `set` on
a switch or a pop-up, `find` giving a match's row, `scroll-to` in a
scroll area that takes only the wheel. Waiting for Apple Events: `open`
and `go`. A `look` or a `read` with `max` inside an area some of whose
frames are infinite fails in the helper's encoding.

Parameters of the tools that no line has: text recognition (`ocr`),
`exact`, `links`, `role` alone, a snapshot's `since` and limits, a
drag into another app or window, `real` for keys and menu bar extras,
`count`, a screenshot's `labels` and `grid`, a recording's or quit's
timeout, `collect`'s `key`, background apps in `apps`, and `doctor`.
