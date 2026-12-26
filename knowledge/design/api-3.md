---
type: Design
title: "The 3.0 API: three tools and one line language"
description: "The design that follows from the owner's 3.0 decisions: `look`, `do` and `see` as the whole MCP API, the lines `do` takes and how an element is named in them, what a reply says and when it comes, what each 2.x tool becomes, where the agents' feedback lands, what is removed, and the order of the work."
tags: [3.0, api, design, mcp, lines, replies, cli, flows, migration, plan]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T01:00:00Z }
sources:
  - id: tested
    resource: "The three-tool design, kept outside the repository on the development Mac, as it was written and run in the head-to-head of 25 and 26 December 2026"
    title: The three-tool design as tested
    author: claude-code/claude-fable-5-2
---

# Where this comes from

[The 3.0 decisions](/plan/otto-3.md) are the owner's: three tools, the
old API and `otto live` removed, an early reply for everyone, no live
approval, the feedback in scope, one release. This note is the design
drawn from them. Where it goes beyond what was decided it says so, and
those parts are open to change.

The shape is the one that ran in the
[head-to-head](/research/api-shapes-head-to-head.md),[^tested] itself
the slim profile of [otto live](/design/live.md) extended. What that
run taught is folded in: three verbs dropped, `see` as a line, an
element named the way a listing prints it.

# The three tools

| Tool | Parameters | What it does |
|---|---|---|
| `look` | `app?, window?, find?, inside?` | With no app, the running apps and how many windows each has. With an app, what is in its window, one element a line. `find` keeps the elements whose label or value holds a text, in view or not; `inside` lists one element's contents. Reads only. |
| `do` | `app?, window?, lines` | Runs lines, one command a line, and answers each with one line. A line that fails stops the rest. |
| `see` | `app, window?, on?` | A picture of the window or of one element. Reads only. |

- `do` without an app runs only the lines that need none: `clipboard`,
  `build`, `record stop` and `help`.
- `app` is a name, bundle ID or pid; `sim:<device>` or
  `android:<device>` for a device. `window` is an ID or part of a
  title, by default the focused window.
- All three carry `"_meta": {"anthropic/alwaysLoad": true}`, so Claude
  Code loads them at the start instead of making the model search for
  them. Other hosts ignore it.
- Each description stays under 4,096 characters, where Claude Code
  cuts a description that loads up front; the server's instructions
  are a few sentences. As tested, `do`'s description with every line
  in short form is 2,588 characters.

# The lines

A line is a verb and what it needs. The same lines are what `otto live`
took, with more verbs.

```
look [<el>]                  list the window, or what is inside one element
find <text>                  elements whose label or value holds the text, in view or not
read <el> | read page        the whole text of an element or the web page; a long list or
                             table is read to its end   [until <text>] [max <n>]
see [<el>]                   a picture of the window or one element, in the reply
wait [<text> | gone <text>]  until the text shows, or goes; alone, until the window is still;
                             wait ocr <text> reads the window's pixels
expect <el> <state or "text">   fail unless the element is so

press <el>                   press a button, link, tab or other control
set <el> <value>             a field's text, or any control's value: a switch, checkbox,
                             slider, stepper, pop-up
select <el> [<option>]       select a row or item; with an option, choose it in a pop-up
focus <el>                   put the keyboard focus there
type <text>                  type at the keyboard focus; type real "<text>" with the real keyboard
key <keys>                   a key or shortcut: return, tab, escape, cmd+s; key real <keys>
paste <text>                 through the clipboard, which is put back
choose-file <path>           answer the open file dialog
scroll-to <el>               bring it into view

click [twice|right|real] <el or x,y>
hover <el or x,y>
drag <el or x,y> to <el or x,y>
scroll <el or x,y> <up|down|left|right> [amount]
long-press <el or x,y>       swipe <el or x,y> <up|down|left|right>

menu <path>                  choose a menu command: menu File > Save; menu extras > <name> an icon on
                             the right of the menu bar, menu real extras > <name> with a real click
menus [<path>]               list the menu bar, or one menu
windows                      the app's windows
window activate | move <x>,<y> | resize <w>,<h> | minimize | restore | fullscreen | exit-fullscreen | close
tabs                         a browser window's tabs
tab <el>    close-tab <el>    reload    open <url>    go <url>
launch [<file or url> …]     quit
clipboard                    the clipboard's text
device …    build …    record …
help [<verb>]                a verb's options, with an example
```

**Naming an element.** `<el>` is written the way a listing prints it:

- a ref, copied as it stands: `k12`;
- a label in double quotes: `"Save"`;
- a role and a label, when the label alone could mean two things:
  `button "Save"`;
- an identifier, for an element that has one: `#increment-button`.

The third form is there because a model copies it unasked: Haiku named
an element `webArea "To do"` straight from a listing, and nothing
matched.

**What an action carries** is the rest of the line: the text for `set`,
`type` and `paste`, the keys for `key`, the option for `select`, the
path for `choose-file`. Text is taken as written to the end of the
line; in double quotes it may hold `\n`, `\t`, `\"` and `\\`.

**A point** is a pixel of the last picture the caller got, as in the
slim profile today.

**Changed from the design as tested**, the Mac session's choices:

- `collect` is gone: `read` on a long list or table reads to its end,
  scrolling if it must. Whether Otto has to scroll is Otto's business.
- `settle` is gone: `wait` alone waits for the window to be still.
- `increment` and `decrement` are gone: `set` takes a slider's or
  stepper's value and steps to it. Nothing in 126 runs missed them.
- `see` is a line as well as a tool, so a batch can end in a picture.
  One feedback session took 652 of its 799 screenshots straight after a
  `steps` call.
- `windows`, `clipboard`, `focus` and `help` are added; the tested
  design had no way to list an app's windows but a listing's first
  line.

**The long tail** (launch's options, the device, build and record
verbs, pointer modifiers, a wait's timeout) is in the description in
short form and in full behind `help <verb>`. A model pays for the
detail only when it needs it, and the three definitions stay small
enough to be always loaded.

# What a reply says

One line for each input line, in order:

- `= done: …` the action's own effect was seen, then what changed;
- `= no effect: …` it was delivered and nothing changed;
- `= sent: …` it was delivered and has nothing of its own to check;
- `! …` why the line failed; the lines after it answer `! not run`;
- a listing, text or picture for a line that reads;
- `~ …` at the top of a reply, a change that landed after the last
  reply on this connection.

The three outcomes are the `effect` every action result has carried
since 1.0 (`confirmed`, `noChange`, `unverifiable`) under plainer
words. 2.x works them out from whether anything in the window changed.
What 3.0 adds is a check of the action's own result first, which is
the answer to the feedback's untrue replies: a `set` is read back
before it says done and fails when the value didn't take, a press on
an element that has left its window fails, `window activate` says done
only when the window came forward. Flows and the command line show the
same three marks where they showed a tick.

A listing is one element a line as `ref role "label" = value state`,
indented by depth: 770 characters for the test app's window, where
2.4.0's snapshot is 1,328.

# When a reply comes

The owner's decision, spelled out:

- **A line that acts** answers when its own outcome is known: at once
  when the effect can be checked directly, after the first changes for
  a press or a key, and as `sent` when there is nothing to see within
  the short wait live mode uses today.
- **A line that reads** (`look`, `find`, `read`, `see`, `expect`,
  `menus`, `tabs`, `windows`) waits for the window to settle first, if
  it is changing. So `press "Next"` followed by `look` in one `do`
  gives the page after the press, and a model that wants the result
  with the action asks for it in the same call.
- **A line that acts on an element that isn't there** while the window
  is still changing waits for it to settle and looks once more before
  failing.
- **`wait` alone** is for a caller that wants stillness without a read. It
  looks for itself, whatever came before it.
- **`window` and `launch`** leave a window that is still changing as well,
  so a read after them waits for it too, and `window`, `launch` and `quit`
  themselves wait for the action before them, whose window they are about.
- Over MCP, later changes come as `~` lines with the next reply. On the
  command line they are dropped.

How the helper does it is in [when an action
answers](/design/actions.md).

Nothing ends a reply with a listing unasked. That was tried: no fewer
trips for Sonnet, replies a third to a half longer.

# What each 2.x tool becomes

| 2.x MCP tool | 3.0 |
|---|---|
| `apps` | `look` with no app |
| `windows` | the `windows` line |
| `snapshot` | `look` |
| `find` | `look` with `find`, or the `find` line |
| `read`, `collect` | the `read` line |
| `screenshot` | `see`, as a tool or a line |
| `tabs` | the `tabs` line |
| `menu` | the `menus` line |
| `menu_select` | the `menu` line |
| `wait` | the `wait` line |
| `act` | `press`, `set`, `select`, `focus`, `scroll-to`, `type`, `key`, `paste` |
| `pointer` | `click`, `hover`, `drag`, `scroll`, `long-press`, `swipe` |
| `steps` | `do` |
| `window` | the `window` line |
| `launch`, `quit` | the `launch` and `quit` lines |
| `simulator`, `android` | the `device` line |
| `build`, `build_status` | the `build` line |
| `record` | the `record` line |
| `clipboard` | the `clipboard` line |
| `doctor` | the command line only; an error already says what is missing |

Removed with them: `otto live` and its `--describe`; the live approval
card, its badge and its stored answers; `otto mcp --slim`; `quick`.
None of them is left as an option that does nothing. The guide `docs/live.md`
and its example host became `docs/any-model.md` and
`docs/examples/mcp_host.py`. How the step was built is in
[three tools](/design/three-tools.md).

# The command line and flows

The owner's decision: the same three verbs, and nothing kept from 2.x.

- **`otto look`, `otto do`, `otto see`** take what the tools take:
  `otto look -a Notes`, `otto see -a Notes`, and `otto do -a Notes`
  with its lines as arguments, one line each, or on standard input.
  `otto do -a Calculator 'press "7"' 'press "×"' 'press "6"' 'look'`.
- **Beside them** stay the commands that set Otto up or control it and
  operate no app: `doctor`, `setup`, `permissions`, `stop`, `resume`,
  `journal`, `flow` and `mcp`. Eleven commands, where 2.4.0 has 44.
- **The rest are lines**: `press`, `click`, `launch`, `window`, `tabs`,
  `sim`, `android`, `build`, `record` and the others are no longer
  commands of their own. A command that no longer exists is an unknown
  command like any other; its message says that Otto has three verbs for
  apps and names `otto do 'help'`. No table of old names is
  kept in the code.
- **A flow's steps are lines.** The file keeps its frame (`name`,
  `app`, `platforms`, `policy`, `setup`, `steps`, `teardown`, the
  variables, `only_if`), and each step is a line as `do` takes it, with
  `expect` as the check. The flows in the repository are rewritten once
  by a script that is not shipped; `flow export` writes lines.
- **The JSON** a command prints with `--json` is one result for each
  line, with the fields results have today.

How it was built, with what differs from the server and the forms the checks of
flows added to the lines, is in [the command line](/design/command-line.md),
[flows](/design/flows.md) and [the lines](/design/lines.md).

The reason one language matters is the feedback's own: in 2.x `text`
finds the element in `act` and is what gets typed in `steps`, and there
are four dialects (the CLI's flags, the tools' parameters, flow keys,
live's lines) for one set of verbs.

# The old name

Also the owner's decision: what [2.0 kept](/plan/otto.md) for people
coming from macos-harness is removed.

- the `macos-harness` and `macos-harness-dev` links to the command;
- `MACOS_HARNESS_*` variables read when `OTTO_*` isn't set;
- the `macos-harness` MCP server name, in `setup` and in the helper;
- the move of the policy file, journal, logs and state from the old
  folders at first start, and reading them where they couldn't be
  moved;
- the old skill name;
- on Linux, the old unit, autostart and extension names and their
  migration;
- in the tap, the rename entry that carries `macos-harness` cask users
  across.

Someone still on 1.x installs 3.0 fresh.

What does not change, also the owner's decision: the Mac app's bundle ID,
`io.github.therogue76.macos-harness`, so that no user grants
permissions or pairs agents again; and the places the name lives where
no client meets it, the Swift targets, the test app's bundle ID and
the names of the test areas.

# Where the feedback lands

| Feedback | Where |
|---|---|
| `set-value`, `window activate` and a press on a stale ref report success unchecked | the three outcomes |
| A picture at the end of a batch | `see` as a line |
| Close a tab | `close-tab` |
| `select` with the option to choose | `select <el> <option>` |
| One set of argument names | one way to name an element, one line language |
| Shorter output | the listing, and replies of one line |
| `collect` saying which roles a list holds | `read`'s reply for a list |
| Choose a file | `choose-file` |
| Go to an address, open a tab at one | `go` and `open`, through Apple Events |
| "Quit Chrome and relaunch" false alarm; an address typed into the bar never loads; the four notices; `launch` respecting claims; `tabs` showing the profile | fixes in the helper, in step 6 |

# The faults the head-to-head found

They are fixed in 3.0 and not in a 2.4.1, by the owner's decision.

| Fault in 2.4.0 | Where |
|---|---|
| Claude Code cuts Otto's instructions at 4,096 characters; they are 4,873 | step 3: the instructions become a few sentences |
| "The field is still being edited" after every `set`, costing a trip where the change had landed | step 1: said only when the read-back shows the value hasn't reached the rest of the window |
| "No effect" for focusing a field that already has the focus | step 1: an own result that already holds is done |
| `find` gives a table cell without its row | step 2: a match inside a row comes with the row's text |
| `scroll-to` can't scroll the test app's scroll view | step 2: fall back to scrolling its scroll area, as a click already does |
| `--json` fails with `EncodingError` when a frame's x is infinite | step 2: non-finite frames are left out, as NaN frames already are |
| Chrome's file dialog ignores background keys | step 2, with `choose-file` |

# Order of the work

Each step is one pull request on top of the one before, checked on
the Mac as it is built (unit tests, the fixture, app, Mac and Catalyst
flows, `flows/ios` on a test simulator, `flows/android` when Android
code changed). The next step starts without waiting for a merge, and
the whole stack merges in one go when every layer is green, so CI
isn't rerun for a rebase after each merge. Where a step changes the helper, the Linux session writes
the Linux helper's half on the same pull request and checks it there.

1. **Truthful outcomes.** An action's own result is checked before its
   `effect` is judged: a read-back after a set, a ref's element still
   in its window, a window that came forward, an option that is now
   the pop-up's value. A check that fails is an error, not a quiet
   `noChange`. `steps` and flows show the three marks, not a tick for
   every delivered step.
2. **The lines cover everything.** The line parser and runner that
   `otto live` and the slim profile share learn the rest: the element
   forms, `set` on any control, `select` with an option, `read` to the
   end of a list, `see` as a line, `choose-file`, `close-tab`,
   `windows`, `window`, `tabs`, `menus`, `clipboard`, `launch` with its
   options, `quit`, `device`, `build`, `record`, `expect`, `help`.
3. **Three tools.** `otto mcp` serves `look`, `do` and `see`, always
   loaded, with descriptions inside the limits; the 24 tools and `otto
   live` go; the references and the API map are regenerated and the
   guide rewritten.
4. **The early reply for everyone.** Live's timing becomes the only
   one, reads wait for the window, `wait` alone settles, later changes
   ride on the next MCP reply; the approval card and badge go.
5. **Three verbs on the command line, lines in flows.** The other
   commands and the flow keys for steps go; the repository's flows are
   rewritten; `flow export` writes lines.
6. **Browsers and notices.** The false alarm, an honest address bar,
   the four notices, `launch` with a file or address respecting window
   claims and not raising, plain `launch` opening a window for a
   running app that has none, `tabs` showing the profile.
7. **Apple Events.** The entitlement and the usage sentence in both
   builds, consent on first use, `go` and `open` for Chrome-family
   browsers and Safari, the front given back; and the checks the
   [spikes](/research/apple-events.md) left: a notarized build, Safari,
   a denied prompt.
8. **The old name goes**: the links, the variables, the server name,
   the folder migration, the skill name, the Linux names, the tap's
   rename entry.
9. **The contract, the guides and the notes on moving from 2.x.** The
   interface contract names the lines, the element forms, the reply
   marks and the three outcomes as what is stable from 3.0.

Steps 2 and 3 need step 1 only for the marks; step 4 needs it for what
an early reply can honestly say. Steps 6 and 7 can come in either
order after step 3.

# What could go wrong

- **One tool that acts.** A host that asks its user about each tool
  can't tell a `read` line from a `quit` line inside `do`. `look` and
  `see` are marked read-only; for the rest Otto's own controls
  (pairing, the policy file, Stop) are the guard, as they were.
- **A grammar instead of a schema.** No model wrote a malformed line in
  the tests, but the tests were small. A failed line answers with the
  form it wanted.
- **Hosts differ.** The always-loaded mark and the 4,096-character cut
  are Claude Code's. The descriptions are written to be short for
  every host, not tuned to one.
- **Flows in CI** were written against replies that waited. Their
  checks are reads, which wait in 3.0 too, but step 4 is where any
  reliance on the old timing will show.

[^tested]: The three-tool design as tested
