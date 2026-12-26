---
type: Design
title: Collecting the items of a long list
description: "How `read` gets a list to its end: the helper's `collect` request scrolls a list that shows only part of itself at a time (a web timeline, a long table, an iOS or Android list) and returns each item once, with its text and links: how it finds items, tells them apart, scrolls without the real mouse, stops, and picks up where it left off."
tags: [design, collect, lists, virtualised, scrolling, chromium, ios, android, tables, 1.0]
status: draft
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-17T20:30:00Z }
sources:
  - id: issue
    resource: https://github.com/TheRogue76/macos-harness/issues/47
    title: "Collect every item of a scrolling or virtualised list once (#47)"
  - id: tables
    resource: https://github.com/TheRogue76/otto-harness/issues/181
    title: "Tables: collect and read rows of macOS tables and SwiftUI lists (#181)"
---

# Why

Long lists keep only part of themselves in the tree. A web timeline renders
about a dozen posts and drops earlier ones as it scrolls; iOS and Android
list only what's on screen. Reading one means scrolling, reading,
deduplicating and deciding when it's over, which every agent otherwise
writes for itself, slowly, one call per step.[^issue]

# The lines and the request

An agent writes `read <el>`, and scrolling is Otto's business: when `read`
finds that a list or table holds more than was read, or is given `until` or
`max`, it goes on with the helper's `collect` request. `read <el> more`
carries on after the last item, and `read every <el>` takes the items of the
whole window by what they are ([when `read` scrolls](/design/lines.md)). The
request takes:

| Parameter | From the line | Meaning |
| --- | --- | --- |
| `role`, `text`, `identifier`, `exact` | `read every article`; for a list, the role its items have | Which elements are the items; at least one is needed. `article` names a web page's `<article>`s, the posts of feeds and timelines |
| `within` | `read <el>` | The list or scroll area to read and scroll; default the window |
| `key` | none | Tell items apart by their first link whose URL contains this (a post's permalink) instead of by their text |
| `max` | `max <n>` | Most items to return, default 50, at most 500; a line asks again for more |
| `until` | `until <text>` | Stop after the first item whose text contains this (a date past the window being read) |
| `maxSeconds` | none | Longest time to keep scrolling, default 45 s, so an MCP call returns before clients give up; 180 s from the command line |
| `continue` | `more` | Leave out items this session already got from this list, to carry on after a limit |

Each item comes back with a ref (good while it's still in the tree), its
text as `read` gives it (inline text joined into lines, a line per block)
and its links with their URLs. The result says why it stopped: `max`,
`until`, `end` (no new items after scrolling three times: the end of the
list, or it stopped loading), `time` or `stuck` (it couldn't scroll
further).

# How it works

One loop for every kind of target, with the reading and scrolling plugged
in, so the loop itself is unit-tested against a fake list:

0. Go to the top of the list, unless continuing ([below](#where-it-starts)).
1. Read the list (`within`, or the window) and find the items with the
   same search `find` uses, in tree order, which is reading order. A first
   read with no items is tried again for 2 s (6 s on simulators and Android)
   before failing: an Android dump taken while a list is still settling
   after a scroll once left the whole list out.
2. Take each item not seen before. Its identity is its `key` link's URL
   when it has one, else its text and its place among the items read
   before ([below](#items-with-the-same-text)); an item with neither text nor
   links (a placeholder still loading) is skipped until it has some.
3. Stop at `max` or `until` as soon as they're reached.
4. Scroll from the last item, wait for the list to redraw, and read again.

Scrolling never uses the real mouse, so a scheduled job doesn't interrupt
the user:

- **Mac:** bring the last item into view through accessibility
  (`AXScrollToVisible`). In a virtualised web list that scrolls about half
  a page and makes the page render the next items (a local timeline went
  from posts 0–11 to 5–16), and it works in a covered window. When the last
  item is already in view and nothing moves, a background wheel scroll of
  80% of the list's height follows, when the window can take one (on
  screen, on the current Space, and the user hasn't turned the background
  route off). Otherwise it's `stuck`.
- **iOS Simulator:** the list's page-down action, the same one `find` uses
  to page through a list.
- **Android:** a swipe up most of the main scrollable element's height
  through adb, as `find` does.

A lazy SwiftUI list (`LazyVStack`) is scrolled by its bar, measured against
the scroll area's `AXContentSize`: the list's own frame ends at the last row
it has made, which skipped rows.

Pages that load more over the network take a moment: a scroll that brings
nothing new counts as idle, and three idle scrolls in a row end the run.

# Where it starts

Every list is read from its top, and `continue` carries on where the last call ended. The top is that of the
items, not of what scrolls them: a list can sit far down a form or a page. So
a scroll up is repeated only while it brings items into view above the first
one, for at most half of the time a call has. When one goes past all the items
to what is above them, the way back is a page at a time, as the collection
itself scrolls, until they show again; the first to appear is the first of the
list. A screen without items is read again for up to 2 s before it counts as
past them, since one can be blank while it still moves.

- **Mac:** the scroll bar is set to 0, and the bar says when it is there. In a
  web page the first item is brought into view, and when that moves nothing a
  background wheel scroll goes up twenty times the list's height. The list
  taken to its top is the one the last item is in, since that is the one
  scrolled on from there. When items of another list that isn't at its top are
  among them, `started` is `stood`.
- **Simulator:** pages up while the list has a page above.
- **Android:** swipes down. At the top of a list that refreshes when pulled,
  that swipe refreshes it.

The result has `started`: `top`, `continued` or `stood`. When nothing can
scroll the list up it is `stood`, and a `notFromTop` notice gives the first
item read.

# Items with the same text

Two rows that say "Milk" are two items, and a row that is still in view after
a scroll is one. Each read is laid over the one before it: the longest end of
the last read that the new one starts with is what stayed in view, and what
comes after is new. When no end fits, because something was inserted or
changed, the most items both have in the same order stand in for it. An
element read both times is only ever itself, so a run of identical rows is
counted by its elements even when the list reuses the ones that left at the
top.

Texts are compared with every run of spaces and line breaks as one space. A web
page that makes its posts anew as it scrolls gives a post's lines broken in one
read and run together in the next, and the Chrome flow's timeline gave 60 posts
of which 36 were different until that was left out of the comparison.

A list that sorts itself between two reads gives nothing twice: when items
whose text occurs once come in another order with the same elements, every item
is looked up by its element and text first, wherever it was. A list that
reuses elements looks the same at first sight, and is told apart by the other
texts that show in the reused ones.

Elements count on the Mac (native and web). On simulators and Android what
stands for an element is a place on the screen, so only text and order do: a
run of identical items longer than what stays in view after a scroll is
counted short there. A matching text far from the end of the last read isn't
taken for the same item when more of what followed it is gone than matched,
so a repeated "Advertisement" is counted each time.

A row's position (`AXIndex`) tells it apart only in a Mac table. A web page's
is its place among the rows the page has made, which starts again in a list
that drops rows, and in a second table on the page.

# Tables

Tables and outlines on the Mac (NSTableView, SwiftUI `Table` and `List`)
get their own path, from 2.2,[^tables] because their rows out of view are slow to
read and, in SwiftUI, come back missing cells
([table accessibility](/research/table-accessibility.md)):

- **Collecting rows** of a table (`within` it, or a window holding
  one, the one with the most rows) starts at the top (unless continuing),
  reads the rows on screen (`AXVisibleRows`), reading again up to twice any
  row missing a cell or a cell's text, then moves the vertical scroll bar
  down by a screenful less a row, since tables refuse to scroll by page or
  to a row. At the bottom it brings the last row into view, for tables that
  load more, and two reads without new rows end it. Each item's text is its
  cells separated by " | ", items are told apart by their position
  (`AXIndex`), so a row whose cells filled in later isn't taken twice, and
  the result names the columns from the headers.
- **`collect` with `cell` or `text` items** in a table adds a `tableItems`
  notice pointing to its rows.
- **`read` on a table** (or a scroll area holding one) pages through it the
  same way, puts the scroll bar back where it was, and returns the column
  headers and every row as cells (200 rows in 5–7 s). With `visible` the
  request reads only the rows on screen and doesn't scroll. Rows still missing cells keep the
  cells they have under their columns, by position, and an
  `incompleteRows` notice says how many.
- **Listings and change reports** leave out the rows of tables of 40 rows
  or more that are out of view, with a `rowsOutOfView` notice; other reads
  (`find`, `wait`, `read` of a window) read them last, after the rest of the
  window, so a long table no longer leaves the controls beside it unread.
  The fixture's tables window went from 3 s to 0.2 s per listing.

`flows/fixture/tables.yaml` collects each kind of table.

# On Linux

| Toolkit | Scrolled by | What the tree holds |
|---|---|---|
| GTK 4 list, grid and column views | the scroll bar's value | only rows near the view |
| GTK 4 `ListBox`, GTK 3 `TreeView` | the scroll bar's value | every row |
| GTK 3 `ListBox` | the scroll bar's value | every row, without a place for those out of view |
| Qt lists and tables | nothing | every row |
| Chrome, Firefox | AT-SPI's `ScrollTo` | what the page has made |

- **GTK 4's cache goes stale as a list scrolls**: it keeps the rows that
  left and misses the new ones, and keeps a closed menu's items too. An
  element whose children's indexes repeat, run past its count or are too few
  is walked again and replaces what the cache had.
- **A GTK 4 window that isn't showing** swaps rows without placing them, so
  the bar is put back and the reply is `listStuck`.
- **Going to the top** sets a GTK bar to its lowest. In a page the element
  right before the first item is brought up, and the first item itself when
  that moves nothing.
- **Elements keep their own paths** in GTK 4, Chrome and Firefox, except in
  GTK 4's grid, which gives a row's path to one far away, never one in the
  same place. So elements count for telling items apart; row numbers don't.
- **`read`** takes in what a page has scrolled away; `visible` keeps to what
  is on screen, and `page` reads the page alone.

Not covered: a virtualised web list that hasn't made its items yet, because
it is far below the view, gives "Nothing in the list matches"; a page that
reuses a fixed set of row elements for items with the same texts is counted
short; and GTK 3 stops marking what is in view once a window is scrolled
past its own height, so lists there fail or end early.

# Limits and rules

- **It scrolls the app**, so the policy treats it as acting (a read-only app
  refuses it) and it claims the window like any action. It checks for a
  stop between scrolls; a stopped run returns an error, and its items
  aren't marked as seen.
- **Seen items** are remembered per agent session, app, window and item
  selector for an hour, for `continue`.
- **Items scrolled away** keep their text and links in the result but their
  refs end once the list drops them.
- **Up to macOS 15 a scroll area doesn't say how high its content is**
  (`AXContentSize` came later), and SwiftUI makes about two views' worth of
  a lazy list ahead. A long list and a short whole one look the same
  there, so a read of a scrolling list of up to two views says that it
  may have more.
- **Chromium pauses minimised and hidden pages**, so a list in one doesn't
  load further; the reading then ends with `end`. Background wheel scrolls
  also need the window on the current Space
  (`docs/unattended.md` has the setup that works).

[^issue]: Collect every item of a scrolling or virtualised list once (#47)
[^tables]: Tables: collect and read rows of macOS tables and SwiftUI lists (#181)
