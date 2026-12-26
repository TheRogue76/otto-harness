---
type: Design
title: Listing format and pruning rules
description: What `look`, `find` and `see` show an agent, the tree a failed flow leaves, how the raw AX tree is pruned, and how refs, coordinates and pictures work.
tags: [design, m1, snapshot, refs, coordinates, accessibility]
status: stable
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-06T17:55:00Z }
sources:
  - id: s3
    resource: /research/s3-ax-tree-quality.md
    title: "S3: AX tree quality and speed"
  - id: acceptance
    resource: /research/m1-acceptance.md
    title: M1 acceptance run
---

# Output

A `look` answers with one line: the window's elements in tree order, with ` | `
between them and the notices at the end.

```
= e1 window "Harness Fixture" | e4 text "0" #count-value | e5 button "Increment" | e6 button "Locked" disabled | e11 switch off #enabled-toggle | e16 slider "Volume" = "0.5" | (note: 12 elements are scrolled out of view; a label still finds them)
```

- `eN` is the ref. Roles are shortened (`AXStaticText` → `text`; subroles win
  where they're clearer, as with `switch`, `tab` and `searchfield`).
- Label (title, then description, then placeholder) in quotes; a value follows
  as `= "…"`. Static text shows its text directly. Toggles show `on` or `off`.
- `#name` is the identifier, shown for an element without a label. Toolkit
  noise such as `_NS:8` or `_TtGC7SwiftUI…` never is.
- `disabled`, `focused` and `selected` appear only when true.
- What only holds others, with neither label nor value, is left out, but for a
  selected row.
- What is printed is what a line takes back, so quotes and backslashes in a
  label are escaped ([naming an element](/design/lines.md)).
- Long labels and values are shortened (labels at 80 characters, values at
  120, and the reader keeps 300 of any value), so a listing stays an
  overview. `read eN` gives one element whole: its label and value, all the
  text inside it in reading order (inline text such as links and spans runs
  on, each block starts a line, and a container's own label counts only when
  nothing inside it has text, since web pages often label containers with
  their contents), and its links as refs with their URLs. Values up to 100,000
  characters come back whole
  ([#44](https://github.com/TheRogue76/macos-harness/issues/44)).
- A web page's `<article>` elements, the posts of feeds and timelines, show
  as `article` even without a label.
- A listing holds 200 elements at most, from a snapshot of at most 250 nodes;
  `(+N more)` marks what was left out, and `look <el>` lists what is inside one
  element. A window's title-bar buttons are always read, past the limits, and
  don't count toward them, so they never crowd out content.
- After a whole window's listing come the app's other windows.
- `--json` has the elements whole, with what the listing leaves out:
  `identifier`, `actions`, `url` (where an element points; always a web page's
  own address, on its `webArea`), `hit` (the click point) and `frame`.
- A match of `find` inside a table row ends with `in the row "…"`, the row's
  cells cut to 120 characters (`row` in the JSON), since a cell alone doesn't say what
  it belongs to. It is left out when the row says no more than the match.

The file a failed flow leaves, `failure-tree.txt`, is the same snapshot as a
tree, one element a line, children indented two spaces, with the identifier as
`id=`, the actions other than press, and the click point as `@x,y`:

```
e5 button "Increment" id=increment-button @69,131
e16 slider "0.5" id=volume-slider actions: increment, decrement @291,415
e1 window "Cupertino" (+34 more)
```

The helper's `snapshot` request takes a root, limits, a query and a "since
last", of which the lines use the root and the limits.

# Pruning

The helper reads the raw tree (hard limits: 2,000+ nodes, a 3 s budget, a
1.5 s AX timeout per call), then:[^s3]

1. Drops scroll bars, their parts and splitters.
2. Collapses groups, scroll areas, split groups and generic elements that
   have no label, value, meaningful identifier or meaningful action; their
   children move up a level.
3. Clips to the window and to each scroll area. Fully hidden elements are left
   out and counted in an "offscreen" notice; `find` still searches them.
4. Names window buttons from their subrole (`close`, `minimize`, `zoom`,
   `full screen`; the name wins over any AX label) and hides their insides.
   The name is the element's label from the moment it's read, so `find`,
   lines (`press "close"`, `press button "zoom"`), change lists and `expect`
   show and match the same names. Only buttons directly under
   the window (or under collapsed groups there) skip the limits; one with
   these subroles deeper in the tree is named the same way but counts. When
   the reader's own limits run out partway through a window, it still reads
   the window's title-bar buttons, found through the window's
   `AXCloseButton`, `AXMinimizeButton`, `AXZoomButton` and
   `AXFullScreenButton` attributes.
5. Drops bookkeeping actions (`AXCancel`, `AXShowMenu`, scroll-by-page,
   `AXConfirm`, `AXRaise`) and turns UIKit custom actions into their names.
6. Drops static text that only repeats its parent's label.
7. Rejects any geometry that isn't finite or is absurdly large.

# Refs

- A letter plus a number (`k12`). The letter changes each time the helper
  starts; numbers never repeat within a launch, across all apps.
- The same element keeps its ref from one look to the next while it exists.
- Unknown refs, refs from an app that has since relaunched, and refs from an
  earlier helper launch all give an error asking for a new listing, never a
  different element. Since a ref's number belongs to one app's pid, the error
  names the cause: "z14817 was from Google Chrome's previous run (pid 4998)",
  or the other app a ref belongs to; agents had blamed lost refs on the MCP
  server reconnecting ([#110](https://github.com/TheRogue76/macos-harness/issues/110)).
- An app given by a pid that has exited, if the helper saw that pid, gets
  "Google Chrome (pid 4998) has quit; it's running again as pid 12735"
  instead of "No running app matches"
  ([#109](https://github.com/TheRogue76/macos-harness/issues/109)).

# Coordinates and pictures

- The helper works in window-relative points, top-left origin. A picture
  reports its scale: window point = pixel ÷ scale, plus the crop origin when
  cropped. An agent gives a pixel of the picture and Otto does the sum
  ([points](/design/lines.md)): when agents did it, one had to divide every
  coordinate by 0.741 by hand and got it wrong
  ([#140](https://github.com/TheRogue76/macos-harness/issues/140)). A flow gives
  the window's own points.
- A picture is at most 768 pixels on its longest edge, since a model's reading
  time goes by its size; a flow's, kept for a person, is at most 1,600.
- A picture of one element (`see <el>`) is cut from the window before
  any shrinking, so the cap applies to the element and a small element
  in a large window comes at its own size. Its `crop` is the area shown,
  the element's visible part rounded out to whole pixels, and an
  element that isn't visible is refused.
- Pictures capture one window only, even when it's covered or minimized
  (a minimized window shows its last contents). On-screen windows that one
  display holds whole are taken from that display with only the window
  included, because the single-window filter also draws child windows and
  shrinks the result; a window across two displays or past a screen edge
  is captured on its own, whole
  ([displays](/research/displays-and-spaces.md)).
- Where pictures go: over MCP the image is part of the tool result and
  nothing is saved. The command line writes the PNG to `-o`, or else to a
  temporary folder of the user's own, where each run deletes PNGs older
  than an hour, since they can show personal data
  ([#18](https://github.com/TheRogue76/macos-harness/issues/18),
  [the command line](/design/command-line.md)). Files written with `-o` are the
  user's and are left alone.
- `find ocr` reads text from the window's pixels and answers with points to
  click (see [text recognition](/design/chromium-and-canvas.md)).
- AX frames can be wrong for apps that draw their own content. Chess's
  squares are flat rectangles over a 3D board, so click points near the bottom
  miss. Prefer acting through AX over clicking at coordinates.[^acceptance]

# Notices

A listing ends with its notices, each as `(note: …)`. Their kinds are in the
[interface contract](/design/interface-contract.md); the lines leave out
those that say nothing an agent can use (`notFrontmost`, `outsideTree`,
`frontRestored`, `cursor`, `scaled`) and word the commonest ones shorter than
the helper does (`Lines+Wording.swift`).

[^s3]: "S3: AX tree quality and speed"
[^acceptance]: M1 acceptance run
