---
type: Analysis
title: "Three shapes of the API, head to head"
description: "The 2.4.0 MCP API (24 tools) against two designs drawn from scratch, 17 JSON tools and 3 tools that take one text line per command, on 14 checked tasks through headless Claude: 314 runs with Sonnet and Haiku, with definitions loaded up front and held back behind tool search; all three pass, the two new ones need a fifth fewer trips to the model, and the three-tool one reads a fifth of the tokens and is small enough to stay always loaded."
tags: [api, mcp, measurement, slim, tokens, round-trips, claude-code, tool-search]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: rig
    resource: "`~/otto-live-rig/api-shapes/v3` on the owner's MacBook Pro (M3 Pro, macOS 27.2): `designs.md` (the two designs as written before building), `backend.py`, `server_full.py`, `server_slim.py`, `proxy.py`, `guard.py`, `tasks.py`, `run.py`, `sums.py`, the metrics files `full.jsonl`, `deferred.jsonl`, `haiku.jsonl`, `look.jsonl`, and `runs/` with a transcript and a proxy log per run. Run on 25 and 26 December 2026 with the dev helper at 2.4.0 and Claude Code 2.1.354 headless, on battery (91% falling to 70%)"
    title: The head-to-head rig and its 314 runs
    author: claude-code/claude-fable-5-2
  - id: claude-code-mcp
    resource: https://code.claude.com/docs/en/mcp.md
    title: "Claude Code's MCP guide: tool search, description limits and always-loaded tools, as read on 26 December 2026"
    author: Anthropic
---

# What was asked

With 2.4.0 Otto had three ways for a model to drive it over MCP or a
pipe: the full profile of 24 tools, and the experimental `otto live`
lines and slim profile. The owner's rule for 3.0: compare them on
merit, keep the better one, and don't keep an experiment or an old
default for its own sake. He asked for the full API and the slim one to
be drawn up as they would be if designed new, and run against the old
one on the same tasks.

# The three contenders

- **Old**: `otto mcp` as 2.4.0 serves it. 24 tools taking JSON.
- **Full**: 17 tools taking JSON. One tool per kind of thing, the pairs
  merged (`snapshot` and `find` into `look`, `read` and `collect`,
  `menu` and `menu_select`, `simulator` and `android`, `build` and
  `build_status`, `apps` and `windows`).
- **Slim**: 3 tools, `look`, `do` and `see`. Everything else is a text
  line inside `do`, one command a line, each answered with one line.

Both new designs share what isn't shape: one way to name an element (a
ref copied from a listing, or its label), one word for what an action
carries, three outcomes for every action (done, no effect, sent), and
verbs the old API lacks: `select` with the option to choose, `set` on
any control, `choose-file`. Their tool tables and the line grammar are
at the end of this note.

Neither new design exists in Otto. Each ran as a small MCP server in
Python that turns its calls into `otto-dev` commands. Both servers use
one backend and one renderer, so for the same verb on the same state a
model gets the same words from either, and the only differences are the
ones the shape forces.[^rig]

# How it was run

- **Tasks**: 14, each with a setup, an instruction in plain words that
  names no tool, ref or identifier, and a check of the end state made
  with `otto-dev` after the run. Seven in native apps (the test app's
  basics, its pop-up, slider and sheet, a menu command, a drag, a long
  table, Calculator, a Finder rename in a test folder) and seven on web
  pages in a throwaway Chrome (a form, a canvas, a file upload, a
  three-page sign-up whose second page depends on the first, a product
  list to filter, a to-do list, a report that appears after two
  seconds). Half are web pages because two thirds of
  [real calls](/research/real-sessions-in-the-journal.md) go to a
  browser.
- **Host**: Claude Code 2.1.354 headless, with only Otto's server and
  no built-in tools, the same short system prompt for every API, 25
  turns at most. Claude Sonnet for the main rounds, Haiku for one.
- **Measured the same way**: all three servers sat behind one logging
  proxy, which also refused any call outside the task's own app.
- **What is counted first**: trips to the model, meaning assistant
  messages that call tools. The journal says a trip costs about six
  seconds in real use while Otto's own work is a seventh of a session.
- **Not equal**: the stand-ins start an `otto-dev` process per verb, 39
  ms each over an open connection as measured; the old API keeps one
  connection. Tool times below are raw.
- The Mac was on battery throughout, so the times are indicative.
  Trips, calls and tokens don't depend on it.

# Results

## Sonnet, every definition loaded up front

42 runs for each API, three of every task. All 126 passed.

| Per task | Old | Full | Slim |
|---|---|---|---|
| Trips to the model | 4.14 | 3.24 | 3.40 |
| Tool calls | 4.67 | 3.52 | 3.62 |
| Tokens in the first prompt | 14,774 | 6,555 | 2,660 |
| Prompt tokens read over the task | 86,205 | 33,119 | 16,673 |
| Tokens written | 614 | 494 | 393 |
| Cost at API prices | $0.034 | $0.020 | $0.016 |
| Time | 12.6 s | 12.5 s | 11.6 s |
| of which the model | 6.8 s | 5.9 s | 5.2 s |
| of which tools | 4.9 s | 5.6 s | 5.3 s |

No call or line was malformed in any shape. Every failed call (6, 9
and 11) was a refusal: a `scroll-to` Otto can't do in the test app,
Finder's name field that can't be edited in place, a ref that had gone
stale, and twice the rig's own guard, for a window outside the task.

Trips by task, mean of three runs:

| Task | Old | Full | Slim |
|---|---|---|---|
| basics | 2.0 | 2.7 | 3.0 |
| pop-up, slider, sheet | 7.7 | 3.3 | 4.0 |
| menu | 2.7 | 2.3 | 2.0 |
| drag | 6.0 | 5.3 | 7.3 |
| table | 2.3 | 2.7 | 4.0 |
| Calculator | 3.0 | 2.3 | 2.3 |
| Finder rename | 4.7 | 5.3 | 4.0 |
| web form | 5.3 | 2.0 | 2.3 |
| canvas | 2.0 | 2.0 | 2.0 |
| upload | 7.3 | 3.0 | 2.0 |
| sign-up, three pages | 4.0 | 4.7 | 5.7 |
| products | 3.0 | 3.0 | 3.0 |
| to-do | 4.0 | 3.0 | 3.0 |
| report | 4.0 | 3.7 | 3.0 |

The old API's extra trips are in three tasks: the pop-up and slider,
the web form's pop-up, and the upload's file dialog. Those are verbs
the new designs have and the old one doesn't, not the number of tools.
Without them the old API is level with the others. Slim's extra trips
in the table task come from `find` giving a cell without its row, which
sent the model to scroll.

Sonnet batched in every shape. The old API's `steps` was used in 19 of
42 runs, full's in 23 of 42, and an acting call brought its own look
back 40, 34 and 47 times. That is unlike real sessions, where four
acting turns in five carry one action.

## Sonnet, definitions held back, as Claude Code does by default

Claude Code defers every MCP tool's definition by default: the model
starts with the tool names and the server's instructions and loads
definitions through a search tool. A server can mark a tool as always
loaded.[^claude-code-mcp] 28 runs for each column, two of every task;
all 112 passed.

| Per task | Old | Full | Slim | Slim, marked always loaded |
|---|---|---|---|---|
| Trips to the model | 5.29 | 4.07 | 4.32 | 3.46 |
| Search calls | 1 | 1 | 1 | 0 |
| Tokens in the first prompt | 3,256 | 1,931 | 1,787 | 2,660 |
| Prompt tokens read over the task | 52,866 | 24,011 | 21,332 | 17,006 |
| Cost at API prices | $0.047 | $0.029 | $0.023 | $0.016 |
| Time | 14.9 s | 13.1 s | 13.6 s | 11.6 s |

Holding definitions back costs one trip at the start of a run, the
search. Sonnet named the tools it wanted from the list, `steps`
included in most runs, so deferral doesn't explain why real agents act
one step at a time. Three tools at 2,660 tokens are few enough to keep
loaded; 24 tools at 14,774 tokens are not.

## Haiku, every definition loaded up front

14 runs for each API, one of every task.

| | Old | Full | Slim |
|---|---|---|---|
| Passed | 13 | 14 | 14 |
| Trips to the model per task | 5.29 | 4.86 | 4.07 |
| Prompt tokens read over the task | 106,874 | 47,878 | 21,783 |
| Acting calls that brought their own look | 1 | 6 | 1 |
| Looks straight after an acting call | 18 | 16 | 26 |

The smaller model had no trouble writing lines. Its one failure was its
own misreading: the old API's table gave the rank as 519 and it
answered 219. Twice, with slim, it named an element in `look` or `see`
by copying the role and the quoted label from a listing line (`webArea
"To do"`) where a ref or the bare label was wanted, and nothing
matched; a server could take that form too. Unlike Sonnet it rarely
asked for the look in the acting call, and came back for it.

## The look carried in every acting reply

A switch in the shared backend ends the reply to any acting call with
the window's listing as it is afterwards. Sonnet, 14 runs for each new
design, against the first run of each task without the switch.

| | Full | Full, with the look | Slim | Slim, with the look |
|---|---|---|---|---|
| Trips to the model per task | 3.07 | 3.07 | 3.43 | 3.21 |
| Characters of replies per task | 3,515 | 5,370 | 3,430 | 4,585 |
| Cost at API prices | $0.020 | $0.023 | $0.017 | $0.018 |

Nothing gained for Sonnet, which already adds a look to the call when
it wants one, and replies a third to a half longer. It was not run with
Haiku, which is the model it might help.

# Sizes

| | Old | Full | Slim |
|---|---|---|---|
| Tools | 24 | 17 | 3 |
| Definitions, characters | 35,886 | 15,090 | 4,403 |
| Instructions, characters | 4,873 | 304 | 285 |
| "List this window", the test app, characters | 1,328 | 770 | 770 |
| The same for the form page in Chrome | 1,538 | 1,086 | 1,086 |

# What Claude Code does to a server's text

From its MCP guide,[^claude-code-mcp] with the first and third seen in
the runs:

- Server instructions, and the description of a tool that loads up
  front, are cut at 4,096 characters. Otto's instructions in 2.4.0 are
  4,873, so their end, mostly the Android part, is never read there.
  Slim's `do` description with the whole grammar is 2,588 characters.
- A description loaded through tool search is cut at 16,384 characters.
- `"_meta": {"anthropic/alwaysLoad": true}` on a tool in `tools/list`
  loads it up front whatever the setting; the person configuring the
  server can still override it.

# Where the stand-ins depart from the designs

- `choose-file` sends real keys, because Chrome's file dialog ignored
  background ones, so Chrome comes to the front for about 8 s.
- `set` on the test app's switch, slider and pop-up, and on a web
  checkbox, is turned into a press, steps or a choice by the backend,
  for both shapes: 2.4.0 refuses to set the first three and accepts the
  fourth without changing it.
- `tabs` open fails while two Chromes run; `go` doesn't exist yet.
- Devices, builds and recording are definitions only and answer "not
  available".
- No `~` lines appear and `settle` rarely adds anything, since every
  action runs through the CLI's default, which already waits.
- Slim has no line for `increment`, `decrement` or `focus`, so it
  doesn't cover all of 2.4.0 as written.
- A listing's first line names the app's other windows, since slim has
  no other way to list them.

# Faults in 2.4.0 the runs turned up

- `scroll-to` can't scroll the test app's scroll view, which costs two
  to four trips in the drag and table tasks in every shape.
- "The field is still being edited; tab or return commits it" follows
  every `set`, and cost a trip where the change had already landed.
- `find` gives a table cell without its row.
- `otto-dev … --json` failed once on the long table with
  `EncodingError.invalidValue: inf` for a frame's x.
- Chrome's file dialog ignores background keys.
- "No effect" also answers focusing a field that already has the focus,
  which reads as a failure.

# What it doesn't show

- The tasks are small and stated in full beforehand. Real sessions
  explore, and act one step at a time.
- One host and two models from one family. The earlier
  [otto live](/design/live.md) measurements with a local model are the
  only others.
- The new designs were stand-ins on 2.4.0's engine and timing, so
  nothing here measures an earlier reply.
- Haiku and the look-in-the-reply round are one run a task.

# The designs as tested

Full, 17 tools:

| Tool | Parameters |
|---|---|
| `apps` | `app?` |
| `look` | `app, window?, find?, role?, id?, inside?, since?, links?, limit?` |
| `read` | `app, window?, on?, role?, id?, page?, visible?, list?, until?, max?, more?` |
| `see` | `app, window?, on?, size?, labels?, grid?` |
| `wait` | `app, window?, for?, role?, id?, gone?, timeout?, ocr?` |
| `act` | `app, window?, do, on?, role?, id?, value?, count?, real?, settle?` |
| `pointer` | `app, window?, do, on?, role?, id?, x?, y?, to?, to_x?, to_y?, to_app?, to_window?, direction?, amount?, modifiers?, hold?, real?, settle?` |
| `menu` | `app, path?, choose?, extras?, real?, settle?` |
| `window` | `app, window?, do, x?, y?, width?, height?` |
| `tabs` | `app, window?, do?, tab?, url?` |
| `launch` | `app, open?, args?, env?, activate?, appearance?, language?, locale?, new_instance?, idle_when_covered?` |
| `quit` | `app, force?` |
| `steps` | `app, window?, steps, observe?` |
| `device` | `device?, do, …` |
| `build` | `do, project?, workspace?, scheme?, configuration?, device?, mac?, run?, id?` |
| `record` | `do, app?, window?, out?, max_seconds?, id?` |
| `status` | none |

Slim, 3 tools: `look(app?, window?, find?, inside?)`,
`do(app?, window?, lines)`, `see(app, window?, on?)`. The lines:

```
look [<el>]                       list the window, or what is inside one element
find <text>                       elements whose label holds the text, in view or not
read <el> | read page             the whole text of an element, or of the web page
collect <role> [until <text>] [max <n>]   every item of a long list, scrolling it
wait <text> | wait gone <text>    until the text shows, or goes
settle                            wait for the window to stop changing; list every change
press <el>                        press a button, link, tab or other control
set <el> <text>                   replace a field's text or a control's value
select <el> [<option>]            select a row or item; with an option, choose it in a pop-up
type <text>                       type at the keyboard focus
key <keys>                        a key or shortcut: return, tab, escape, cmd+s
paste <text>                      through the clipboard, which is put back
choose-file <path>                answer the open file dialog
click [twice|right|real] <el or x,y>
hover <el>    drag <el> to <el>    scroll <el> <up|down|left|right> [amount]    scroll-to <el>
long-press <el>    swipe <el> <up|down|left|right>     on simulators and Android
menu <path>                       choose a menu command, as: menu File > Save
menus [<path>]                    list the menu bar, or one menu
window activate | move <x>,<y> | resize <w>,<h> | minimize | restore | fullscreen | close
tabs    tab <el>    close-tab <el>    reload    open <url>    go <url>
launch [<file or url> …]    quit
device list | boot | shutdown | install <path> | uninstall <id> | start <id> | stop <id> | open <url>
device button <name> | permission <grant|revoke|reset> <service> [<id>] | location <lat>,<lon>
device appearance <light|dark> | rotate <how> | status-bar <key=value …> | push <id> <json> | pasteboard <get|set <text>>
build [<scheme>] [run]    build status <id>
record start [<file>]    record stop
expect <el> <state or "text">     fail unless the element is so; for scripted runs
```

`<el>` is the element's label in double quotes, or its ref copied from a
listing. A reply line that starts with `=` says what changed, `!` why
the line failed, `~` a change that landed after the reply.

[^rig]: The head-to-head rig and its 314 runs
[^claude-code-mcp]: Claude Code's MCP guide: tool search, description limits and always-loaded tools, as read on 26 December 2026
