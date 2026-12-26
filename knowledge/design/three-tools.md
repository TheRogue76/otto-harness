---
type: Design
title: "Three tools: the MCP server from 3.0"
description: "Step 3 of 3.0: `otto mcp` serves `look`, `do` and `see` in place of the 24 tools, and `otto live` is gone: the tools' parameters and limits, calls with no app, how an error says what the user has to do, how the helper's messages are put in the words of the lines and what checks that, what went, and what was left for later."
tags: [design, 3.0, mcp, lines, wording, errors]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T04:30:00Z }
---

# The server

`otto mcp` serves [the three tools of 3.0](/design/api-3.md) and nothing
else. `MCPServer` speaks JSON-RPC, `MCPTools` runs a call, `LineSession`
runs its [lines](/design/lines.md) on a connection of its own for one app
and window, and `Lines` is the parser, the help and the wording.

- **Always loaded.** Each tool carries `"_meta":
  {"anthropic/alwaysLoad": true}`. `look` and `see` are marked read only
  and `do` isn't.
- **Sizes.** A test keeps every description and the instructions under
  4,096 characters, where Claude Code cuts them. As built, `do`'s
  description is about 3,400 characters, the instructions about 700, and
  the whole of `tools/list` about 5,600.
- **Parameters.** `look` takes `app`, `window`, `find` and `inside`; `do`
  takes `app`, `window` and `lines`; `see` takes `app`, `window` and `on`.
  `find`, `inside` and `on` are sent as the lines `find`, `look <el>` and
  `see <el>`, and a text that isn't written as a listing prints an element
  is put in quotes first. `app` and `window` may come as numbers, since a
  model reads a pid or an ID off a reply; an ID keeps all 32 bits, which Linux
  uses. `lines` may be a list. A parameter that a tool doesn't have, or one of
  another kind, is refused with the ones it has, since a host's schema check
  can't be counted on and an ignored `element` gives the wrong answer.
- **A window named by its title** is looked up on every call. When the title is
  another window's now, the session starts again there; before, it went on in
  the first one, or failed for good once that had closed.
- **An app named by its path** is known to the helper only by its process, its
  bundle ID or its name. After a `launch` the lines go to the process it
  started, and otherwise to the bundle ID the path has.
- **`do` without an app** runs the lines that work in none: `clipboard`,
  `build`, `build status`, `record stop`, `device list` and `help`. A call that holds any
  other line is refused whole, so that half of it isn't done. They run on a
  session of their own and not on the last call's, so that `build` doesn't
  build for a simulator an earlier call happened to name.
- **`help` alone needs no helper**, so it answers before Otto is set up,
  and `scripts/gen_reference.py` can read the lines from it in CI.
- `--no-pictures` leaves `see` out of the tools, the lines, the help and the
  advice in the helper's messages (`Lines.offersPictures`, set for the length
  of a call).

# When something goes wrong in a call

- **What was answered is kept.** A session that can't start partway through a
  call fails the line it was for, after the replies before it. Otherwise a
  model would do again what had been done.
- **A connection lost in the app of the last call** is told as a `~` line in the
  next app's answer, which it is no failure of.
- **Every request has a time limit**, `MCPTools.patience` unless it has its own
  (booting, installing, launching, waiting), so that an adb or simctl that hangs
  doesn't hang the server. The limit is longer than the two minutes a user has
  to answer a prompt. The session is ended, since its connection is still busy.
- **A cancelled call** (`notifications/cancelled`) stops before its next line, or
  in the middle of a `wait` for seconds, and gets no answer, as the protocol
  wants. Input is read on a thread of its own for that. A line already sent to
  the helper isn't taken back.

# When Otto isn't ready

`doctor` is no longer a tool, so the first call's error has to say what is
wrong and what the user must do. `Lines.failure(of:)` adds it to the
helper's message by the error's code, and to a client error by its case:

| What is wrong | What follows the message |
|---|---|
| The helper is missing, doesn't start or can't be reached | Ask the user to run `otto doctor` |
| A permission isn't granted (1002) | Ask the user to run `otto doctor` and grant what it says is missing; where the message names another command, as on Linux, that only the user can allow it, and `otto doctor` for the rest |
| The caller isn't paired (1001) | `otto doctor` says what they have allowed |
| The user stopped agents (1004) | Only they can resume, and how |

The advice is kept whole when a message is cut to 400 characters. A tool's
error starts with `!` like a failed line's.

# The helper's messages in lines

The helper writes its messages for the command line, naming its commands and
options, and the command line keeps those until step 5. So the client puts a
message in the lines' words (`Lines+Wording.swift`), and the helper wasn't
touched:

- **A list of patterns**, tried in order, each a phrase of the helper's and
  what lines say in its place. `` `otto sim boot "X"` `` becomes "the line
  device boot on app sim:X", "take a snapshot" becomes "look", "with
  `real=true`" becomes `click real`, `key real` or `type real "<text>"` by
  where it stands, and an option no line has is left out with its sentence.
- **What a message quotes is lifted out first** and put back unchanged, so a
  window whose title says "take a screenshot" is still named as it is.
- **What was wrong with a line isn't translated**, since the client wrote it
  in lines to begin with.
- The notices that come up most still have a wording of their own by kind.

`LinesWordingTests` reads the string literals out of the helper's sources,
puts each through the translation and fails when a command, option, tool or
parameter of 2.x is left. So a message added to the helper with an old name
in it fails the client's tests, and the fix is a pattern. The files whose
texts never reach a line are listed there.

Some messages tell the reader what "MCP" takes, such as "`real=true` over
MCP". That is no longer true, and only the command line still shows it. Step
5 rewrites them with the commands they name.

# Lines added here

`wait ocr <text>`, `type real "<text>"` and `menu real extras > <name>` do
what only the 24 tools could. `type real` needs the quotes, since `type real
thing` is a text to type. `menu real` before anything but `extras` is part of
a title: only an extra can be clicked. `wait ocr` answers with a point, as
`find ocr` does, or with what it read last. `wait gone ocr` is refused, as a
text called "ocr …" would be gone at once.

# What went

- The 24 tools with their schemas, argument parsing and result texts,
  `steps` as a tool, and `--slim`.
- `otto live`, with `--describe`, `--inline-pictures`, `--picture-size` and
  pictures in files, and the reading of lines from standard input. The
  approval card, the live badge and `live.start` went in step 4, which made
  the helper's early replies [the only timing](/design/actions.md).
- The names: `LiveLines` is `Lines`, `LiveSession` `LineSession`,
  `LivePictureRecord` `PictureRecord` and `SlimMCPTools` `MCPTools`.
- `docs/live.md` is now `docs/any-model.md`, and its example a small host
  over MCP.
