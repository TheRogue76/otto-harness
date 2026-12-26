---
type: Design
title: "The command line: three verbs"
description: "Step 5 of 3.0: `otto look`, `otto do` and `otto see` run the code of the MCP server's three tools once and answer in its words; exit codes, `--json`, where a picture and its measure are kept, how `build` and long lists differ from the server's, what the commands of 2.x became, and the helper's messages written in the words of the lines."
tags: [design, 3.0, cli, lines, json, wording]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T06:10:00Z }
---

# The commands

`look`, `do` and `see` take what the [three tools](/design/three-tools.md)
take, as options: `-a`, `-w`, `--find`, `--inside`, `--on`. The lines of `do`
are its arguments, one each, or without any the lines of standard input.
`CommandLineVerbs` builds the arguments of a tool call and gives them to
`MCPTools`, so the parser, the rules, the refusals and the replies are the
server's own. Beside them stay only the commands that set Otto up or control
it and operate no app: `doctor`, `setup`, `permissions`, `stop`, `resume`,
`journal`, `flow` and `mcp`, and the hidden `spike`.

`ask`, after 3.0, takes a plain request and runs the lines for it through
the same code ([talking to Otto](/design/talk.md)).

A command there isn't gets one message, whatever it was called: there are
three verbs for apps, and `otto do 'help'` lists the lines. No list of the
commands of 2.x is kept.

What differs from the server, all in `LineSession.Options`:

- **It ends after each command.** So `build` waits for the build to end, since
  nothing would be there to ask with `build status`, and a list is scrolled for
  up to 180 seconds, where the server stops at 45 because hosts give up on a
  call. A change that lands after the last reply is dropped; one that lands
  between two lines of a call is given.
- **A picture is a file.** The reply of `see` ends with `saved to <path>`: the
  one `-o` names, or a temporary one that goes after an hour. On macOS the
  temporary folder is the user's own; on Linux everyone shares `/tmp`, so the
  pictures, films and `pictures.json` are in `/tmp/otto-<user number>`, which
  only the user can open (`TemporaryScreenshots`). One that belongs to someone
  else, or is a link, is refused and never read, since any user can make a
  folder of that name first.
- **A point outlives the command that took the picture.** The measure of each
  window's last picture is kept in `pictures.json` beside the temporary
  pictures (`PictureRecord`), for as long as those stay, so `otto see` and then
  `otto do 'click 120,45'` mean the same pixel. It holds window and process IDs
  and app names, and no title. A picture is its taker's: the helper says which
  session a caller belongs to (`caller.session` in `hello`), and a point means
  a pixel of the last picture that session took. The folder is locked while the
  file is changed, since commands run at once.
- **A point is refused once its window has another size**, on the server as well:
  what was at that pixel is somewhere else.
- **An option that is given and empty is refused**, and so is a parameter of a
  tool and an `app:` or `window:` in a flow. `-w "$id"` with nothing in `$id`
  would otherwise act in whatever window is focused.
- **A line without quotes** (`otto do press Save`) arrives as two lines. When
  that fails because a line can't be read, a note on standard error says that
  each argument is one line.

# Exit codes and JSON

The code is 0 when every line ran, 1 when the first that failed was carried
out and failed, and 64 when it couldn't be read, as with an option that
doesn't exist.

`--json` prints an array with one result for each line: `line`, `status`
(`ran`, `failed`, `notRun`), `reply` or `error` (`code`, `message`), `result`,
`path` for a picture, and `later`, the changes that landed after the reply.
`result` is the helper's own result of the line's last request, with the
fields it has had since 1.0, but for these: a list read by scrolling gives all
its `items` with `columns`, `role`, `started` and `stopped`; `expect` the
`matches` it looked at; `look` in a window its other windows as `otherWindows`; `build` the outcome and the launch; and `look` with no
app `apps` and `windows`. The picture's own bytes are left out. A call that is
refused whole gives one result with no `line`.

# The helper's messages

With one language everywhere, the helper writes its messages in the words of
the lines. Until step 5 it wrote them for the command line of 2.x and the
client translated about 90 phrases. What the client still does
(`Lines+Wording.swift`): the notices that come up most have a shorter wording
by kind, a message about a ref that has ended is said shortly, and for a
caller that can't be given pictures the advice to look at one is left out.

`LinesWordingTests` reads the string literals out of the helper's sources and
fails on any that names a command, option, tool or parameter of 2.x. The files
whose texts are for the user and not the caller are listed there.

# What the commands of 2.x became

| 2.x | 3.0 |
|---|---|
| `apps`, `snapshot` | `look` |
| `screenshot` | `see` |
| `steps` | `do` with several lines |
| `collect` | the line `read`, and `read every <el>` |
| `increment`, `decrement` | the line `set` |
| `menu`, `menu-select` | the lines `menus`, `menu` |
| `sim`, `android` | the line `device`, on the device named as the app |
| `record frames` | the line `record frames <file>`, which needs no app |
| the other verbs | the line of that name |

Gone on purpose, with nothing in their place: a snapshot's `--since`,
`--query`, `--max-nodes`, `--max-depth` and `--links`; `--limit`;
`find` with no text to list what was recognized; a picture's `--labels`,
`--grid`, `--max-size`, `--no-points`; `collect`'s `--key`; `apps --all`;
`--into` and an element for `type`, `paste` and `key` (`focus` it first);
`paste --real`; `menu --depth`, `menu-select --no-activate`; a drag's
`--duration`; `quit --timeout`; `build --verbose` (the log's path is in a
failure's reply).
