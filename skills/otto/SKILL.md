---
name: otto
description: See and operate the apps on this computer, iOS Simulators and Android devices from the shell with otto - list what is in a window, press, type, set values, choose menu items, drag, read long lists, take pictures, build and run an app. Use when a task needs an app's UI, such as checking an app you built or driving one that has no command line.
license: MIT
compatibility: macOS 15 or later with the Otto app installed (brew install --cask therogue76/tap/otto-harness), or a Linux desktop under Wayland with Otto's package.
---

# Otto

Three commands. Look first, then act, sending the lines you have already decided on together:

```bash
otto look                            # the running apps
otto look -a Notes                   # what is in the window, each element as: ref role "label" state
otto do -a Notes 'press "New Note"' 'type Shopping' look
otto see -a Notes                    # a picture, saved to the file it prints
```

- `-a` is an app's name, bundle ID or pid, `sim:<device>` for an iOS Simulator or
  `android:<device>` for Android (`booted` for the one running). `-w` is a window's ID or part of
  its title.
- `otto do` takes lines, one an argument, so quote each; or one a line on standard input. Each
  answers with one line: `=` ran, and what changed; `!` failed, and why, and the lines after it
  weren't run; `~` is a change that landed later.
- An element is its label in double quotes, `"Save"`; its role and label, `button "Save"`, when a
  label is shared; its identifier, `#save`; or its ref, copied from a listing. `exactly "Delete"`
  can't mean "Delete All": use it before anything hard to undo.
- `--json` gives a result for each line. The exit code is 1 when a line failed and 64 when one
  couldn't be read.

## The lines

```lines
look [<el>]             find <text>             read <el>                 see [<el>]
read page               press <el>              set <el> <value>          select <el> [<option>]
focus <el>              type <text>             key cmd+s                 paste <text>
choose-file <path>      scroll-to <el>          click [twice|right] <el>  hover <el>
drag <el> to <el>       scroll <el> down        swipe <el> up             long-press <el>
menu File > Save        menus [<path>]          windows                   window activate
tabs                    tab <el>                close-tab <el>            reload
go <url> [in <tab>]     open <url>              wait [gone] <text>        expect <el> <state>
launch [<file or url>]  quit                    clipboard                 record start [<file>]
record stop             build [<scheme>] [run]  device boot               device install <path>
help [<command>]
```

`otto do 'help'` says what each does, and `otto do 'help set'` everything about one. Lines that
read wait for the window to settle first, so no pauses are needed.

- `set` replaces a field's text, or sets a switch, slider or pop-up; `type` types where the focus is.
- A point, `click 120,45`, is a pixel of the last picture you took of that window; after it changes
  size, take a new one.
- `click`, `scroll` and keys work in the background. `real` after the word uses the user's own
  mouse or keyboard, for an app that ignores the other: repeat with it only when nothing happened.
- `menu extras > <name>` is an icon on the right of the menu bar.
- `go <url>` loads a page in the tab that shows, `open <url>` in a new one, in the background, in
  Safari and Chrome on a Mac and in Firefox and Chrome on Linux; elsewhere `launch <url>`. When `go` says another tab shows than the one
  you left, the user switched: `look`, or name yours with `in "<title>"`.
- A slider takes the number the listing shows, 0 to 1 on an iOS simulator.

## When it can't

The numbers are the codes `--json` gives with an error.

- **The user stopped you** (1004): stop, and ask them to resume. Never restart Otto to get
  around it.
- **The policy blocks an app or makes it read-only** (1005): tell the user; don't look for another way.
- **A window is in use by another agent** (1006): work in another, or try again when it is quiet.
- **It waits, or isn't allowed** (1001): the user has to answer a prompt in the menu bar.
- Anything else: `otto doctor` says what is missing.

Checks to repeat go in a YAML file whose steps are these lines: `otto flow --help`.

## Manners

You share the user's computer while they work. Do only what the task needs, and ask before
anything hard to undo: sending, deleting, buying, changing settings. Leave their own browser
profile, simulators, emulators and phones alone unless they said otherwise: `launch new
arg=--user-data-dir=<folder>` starts a browser of your own, and its reply gives the pid for `-a`.
