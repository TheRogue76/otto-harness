---
type: Design
title: Journal and policy
description: The per-session JSON Lines journal of every agent request (typed text redacted) and the policy file that blocks apps or makes them read-only, and asking the user before chosen kinds of step.
tags: [design, m4, journal, policy, privacy, safety]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T06:00:00Z }
sources:
  - id: roadmap
    resource: /plan/roadmap.md
    title: Roadmap, M4 decisions
---

# Policy

`~/.config/otto/policy.yaml`, shared by the dev and release
builds. It ships absent, which means no restrictions.[^roadmap]

```yaml
blocked:          # agents can't see or touch these
  - com.apple.Passwords
read_only:        # look, find, read, see, menus, wait and expect work; actions don't
  - Mail
  - Messages
background_only: true   # no real mouse or keyboard, no bringing apps forward
```

- Entries are app names or bundle IDs, case-insensitive. An app in both
  lists is blocked.
- **Blocked** apps refuse every request that names them (including
  `launch`) and disappear from `look` and `windows`.
- **Read-only** apps refuse every line that acts in them, `menu`, `window`
  and `quit` among them, and reading a list by scrolling it; `launch` is allowed
  so an agent can open an app to read it.
- **Background only** (`background_only: true`, or a connection's
  `restrict` with `backgroundOnly`, which `mcp --background-only` and
  `OTTO_BACKGROUND_ONLY=1` send on every connection they open)
  keeps agents off the real mouse and keyboard and off the front app, for
  agents that run while the user works
  ([#49](https://github.com/TheRogue76/macos-harness/issues/49)). Requests
  that ask for it outright (`launch activate`, `window activate`, `real`)
  are refused before they start; anything that
  would fall back to real input is refused where real input begins, so a
  hover, a drag or a click the background route can't send fails instead;
  `menu` chooses without activating the app (a `backgroundOnly`
  notice). `doctor` shows it in the policy line.
- Refusals use error code 1005 and say which rule applied. (A window
  another agent session is working in refuses actions with 1006; see
  [several agents](/design/several-agents.md).)
- The helper re-reads the file when it changes. A file it can't use
  (invalid YAML, a list that isn't a list, an unknown key such as
  `readonly`) refuses every agent request until it's fixed. A typo must
  never silently open an app. `doctor` shows the file's state and fails.
- The menu bar's gear menu has **Edit Policy…**, which creates the file
  from a commented template and opens it.

A connection can add restrictions of its own with the `restrict` request
(flows do this for their `policy:`). They're added to the file's rules for
that connection only, and nothing can remove a rule the file sets.

The policy guards against agents' mistakes, not against software that's
determined to get around it: anything running as the user can edit the file.

# Asking first

**Ask me before** in the settings: nothing (the default), chosen kinds
of step (`send`, `delete`, `pay`, `signIn`), or every step. `AskRules` and
`AskedStep` in the core decide; `AskCenter` in the Mac's helper asks, and
`Questions` in Linux's, with a card of its own
([talking to Otto on Linux](/design/talk-linux.md)).

- **It is for everyone alike**: agents, the model behind the talk bar and the
  user's own requests.
- **It is asked where the element is known**, after it is found and before
  anything is done to it: in `ActionService.locate`, in the pointer after a
  click on an open menu's item has become a press (or it would ask twice), and
  before a menu takes its turn, so a question never holds the mouse and
  keyboard. Android goes the same way.
- **A kind is known by how a control's name starts**, in English, the longest
  match winning, so “Send money” is paying. Chat apps send on Return, which
  the names can't tell, so those apps are listed. A picture with no name
  can't be known; it isn't guessed at.
- **Only a click on the card says yes.** The card belongs to the helper, which
  refuses to act on itself and to click where one of its own windows is, so an
  agent can't answer through Otto.
- **No, or no answer in 60 s, is error 1012**, which tells the agent not to do
  the same another way. In the talk bar a no ends the whole request and the
  model isn't asked for another way. The stop hotkey says no to all.
- **After a yes the Mac looks again** when the answer took over 0.2 s, and the
  step has to be the same one: the element, its name and the app.
- **Clicks in the first 500 ms don't count**, since the card can come up under a
  click that was meant for something else.
- **It isn't a lock.** It guards against mistakes, like the policy file; other
  software running as the user can change the setting.
- **On Linux** chat, mail and file apps are known by the names of their desktop
  entries, windows and programs (`KnownLinuxApps`), and a chord is written one way
  first, whatever way the caller wrote it: Ctrl+Return sends in a mail app, and
  Delete deletes in a file manager. A key typed where the focus can't be told
  counts as typed into a password when the window shows a password field.
- `otto spike ask-demo chosen` asks for 20 s and answers every question no
  after 3 s. It can only be stricter than the user's rules, never answer yes.

# Dry run

- **A dry run stops each action where it would ask the user first**: the
  element is found, and nothing has been done to it. So it says what the real
  one would press, and a line that would fail to find its element fails.
- It is a setting (off), `--dry-run` on `do`, `OTTO_DRY_RUN=1`, or `dryRun` on
  the connection's `restrict`. Like the other restrictions, a connection can
  turn it on and never off.
- Its reply is a success with a `dryRun` notice for what gives a changed
  window, so the lines after it go on. `launch`, `quit` and `device` fail
  instead: what comes after them can't be told.
- Reading a list to its end still scrolls it on the Mac. On Linux and on Android
  devices driven from there nothing scrolls: it fails, saying what it would do.
- **On Linux it ends before the desktop would ask the user something**, such as
  whether Otto may capture the screen, and before a menu is opened only to list
  it. Starting a film fails like `launch`.

# Passwords in pictures

- **On from the start.** It takes nothing from anybody: a field shows dots
  anyway, and it stops no action.
- The fields are found by reading the window's elements once more after the
  picture, as the search for an element does. What a scroll area has scrolled
  out of view is left alone.
- **On Linux the fields are read before the picture and after it**, and what is
  blacked out covers both places and the way between them, with 2 points to spare.
  Whatever can't be told, such as a field with no place or a window that got another
  size meanwhile, makes the whole picture black.
- **On Sway a picture shows what is in front of the window too**, so windows there that
  belong to a password manager or show a password field are blacked out as a whole.
- **A film on Linux shows part of the screen, not a window.** It isn't started
  while a password manager is in front, and ends when one comes there, which is
  looked for every 0.1 s. On Sway the frames are taken one by one, and one with a
  manager in it is never written. On GNOME and KDE they come from the desktop, so
  the last 0.1 s or so can show it.
- Password managers are known by a list of bundle IDs, and on Linux by the names of
  their entries, windows and programs (`Secrets`). The policy
  is what keeps agents out of an app; this is only about pictures, and `look`
  still lists such an app.

# Journal

Every request the helper handles for an agent, except `hello`, `doctor`
and spikes, is one JSON line in
`~/Library/Logs/otto/journal/<session>.jsonl` (`journal-dev` for
the dev build). A session is one agent process's run of requests, so two
runs of the same agent are separate sessions; two minutes of quiet starts
a new one. Session IDs look like `20261006-231902-claude-code`.

Each entry records the time, agent, method, app and window, the action,
how the agent named the element (ref or selector) and what it resolved to
(ref, role, label, identifier), how the action ran (`AX`, `background
keys`, `real input`), the number of changes, notice kinds, any error and
the duration. It also keeps the request's parameters (click points, drag
destinations, scroll amounts), which `flow export` turns back into lines
(see [flows](/design/flows.md)). The method and the action are the names of the
helper's own requests, not of the lines: `act` with `set-value` for a `set`,
`pointer` for a `click`, `snapshot` for a `look`, `collect` for a `read` that
scrolls.

The time is the moment the helper took the request, written to the
millisecond, and the duration runs from there to the response, which
an action gives before its window has settled (see [when an action
answers](/design/actions.md)). So the changes and notices in an
entry are those of that reply. What the action came to after it gets an entry
of its own when that adds something: `afterwards` holds the effect it had in
the end, or `failed`, and `notices` the kinds that came later. `flow export`
and a session's count of entries leave those out. A read's duration includes
the time it waited for the window to settle after the action before it, and
`waited` says how much that was. So the gap an agent left between two
requests is the next entry's time less this one's time and duration. In files
from before 2.4.0 the time is when the entry was written, after the response,
to the second.

**Typed and set text is never written**, only its length
(`redactedLength`), per the owner's decision.[^roadmap] Of an action's `value`
and `option` only a key combination is kept, so a chosen option and a file's
path are left out as well. An error's message can quote what was given, so for
a request that gave a text the message isn't kept either, whatever it says,
and its code is; only the errors about the agent or the window (a stop, the
policy, a claim, a missing permission) keep theirs. Neither are
change details or the `performed` text, which can quote it, nor the
values of `launch` arguments and environment variables (only their count
and names). Key combinations, menu paths and search text are kept.

An address given to `go`, `open` or `launch` is recorded without its query and
its fragment, which can hold tokens, and without a name and password:
`https://example.com/a?…` and `https://example.com/a#…`, where `…` stands for
what was cut. Addresses in the error message of such a request, which can
quote what a page says, are cut the same way. `flow export` writes `go` and
`open` with the address that is left and a comment where something is missing,
and `go … in "<tab>"` with the title the tab had.

Files are readable only by the user (folder 0700, files 0600). Sessions
older than 30 days are deleted when the helper starts.

`otto journal` lists sessions; `otto journal <id>` (or
`last`) shows one; both take `--json`. **Show Journal** in the gear menu
opens the folder. M5's `flow export` builds on these files.

[^roadmap]: Roadmap, M4 decisions
