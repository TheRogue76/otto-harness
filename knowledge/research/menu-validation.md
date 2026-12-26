---
type: Platform Constraint
title: "How old an app's menus are to accessibility"
description: "AppKit looks a menu over for accessibility once a second at most, so within that second an item shows and does what it did before: Bold chosen twice stays bold, and an item stays disabled after its app came forward; and how Otto waits only when it matters."
tags: [accessibility, menus, macos, appkit, 3.0]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T09:40:00Z }
verified: { by: claude-code/claude-opus-5-6, at: 2026-12-26T09:40:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: trials
    resource: "Menu items of TextEdit read every 5 to 20 ms and pressed at set times through a diagnostic build of the dev helper, macOS 27.2, 2026-12-26"
    title: Menu trials
    author: claude-code/claude-opus-5-6
---

# What an app says of its menus

An app sets the state of its menu items (enabled, ticked, and at times which
command they stand for) when it looks a menu over, which it does before the menu
opens. Accessibility reads and presses items without opening anything, so
AppKit looks the menu over for it, but **once a second at most**:

- After a press on TextEdit's Bold, its tick was the old one until 1,000 to
  1,010 ms after the last look, whatever was done in between: reading the menu
  or its parents again, selecting an item, cancelling the menu, making the window
  the main one again, or posting events. The first read after that second
  brings the next look about and has the new state at once.[^trials]
- The second is **each menu's own**. Reading another menu, also the one the
  submenu is in, doesn't start it.[^trials]
- It runs from the last look, not from the press or the app coming forward.
  An item read 300 ms before its app came forward stayed disabled for another
  700 ms, and one read 1,200 ms before was enabled at once.[^trials]

# What went wrong because of it

- **Bold twice.** An item that adds a trait and one that takes it away are the
  same item, given another meaning at each look. Pressed again within the
  second it still stood for "make bold", which did nothing to text that was
  bold by then. The press reported success. Bold, Italic and Underline in a row
  worked, since each was as it should be.
- **Disabled just after the app came forward.** When the menu had been read
  shortly before, for `menus` say, its items were still those of an app in
  the background.

# What Otto does

`MenuAge` keeps, for every menu read, between when and when the app can have
looked it over last (a request can wait for a busy app, so the moment itself isn't
known), and which items were chosen since.

- **The same item again** waits until the item shows another state, and at most
  until the second is over.
- **An item that choosing leaves as it was**, such as Bigger, is remembered as
  one, so only its second press waits: five in a row took 1.7 s the first time and
  three more 0.4 s.[^trials]
- **A missing or disabled item** is looked for until the app has looked its
  menu over since; when that was already so, it fails at once.
- **`menus`** waits the same way when an item of that menu was just chosen,
  so it lists no old tick.
- Not covered: a menu read less than a second before the same state was changed
  another way, as by the button in the toolbar. The item then does what it stood
  for at that read.

An app in the background is another matter: many disable the items for their
windows until they are in front ([S4](/research/s4-background-input.md)), so
`menus` says that when it lists a disabled one.
