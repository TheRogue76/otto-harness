# Getting started

## Install

Otto needs macOS 15 or later, on Apple silicon or Intel. On Linux, see
[Linux](linux.md#install).

```bash
brew trust therogue76/tap
brew install --cask therogue76/tap/otto-harness
```

Recent Homebrew refuses casks from a tap you haven't trusted; `brew trust` says you trust
this one.

Keep the `--cask`: the tap also has a Linux formula called `otto-harness`, which Homebrew
picks without it.

To upgrade later, refresh the tap first; without `brew update`, Homebrew can say the
latest version is already installed when it isn't:

```bash
brew update && brew upgrade --cask otto-harness
```

### Coming from macOS Harness 1.x

Otto is macOS Harness renamed. `brew update && brew trust therogue76/tap && brew upgrade
--cask macos-harness` moves you
to the `otto-harness` cask (and `macos-harness@rc` to `otto-harness@rc`). Upgrading keeps
what you set up:

- The app is **Otto** now, and the same app to macOS, so its permissions, pairings and
  Start at login carry over.
- The command is `otto`. `macos-harness` stays as another name for it through 2.x, so
  scripts and connected agents keep working.
- The policy, the journal and the logs move from `~/.config/macos-harness` and
  `~/Library/Logs/macos-harness` to `~/.config/otto` and `~/Library/Logs/otto` the first
  time Otto starts.
- `MACOS_HARNESS_*` variables are still read; the `OTTO_*` one wins when both are set.
- Run `otto setup` once for each agent you connected (`otto setup claude`, and so on):
  it replaces the `macos-harness` MCP server with `otto`, or pi's skill, and says so.
  The MCP tools are then named `mcp__otto__*`, so change permission allowlists or
  instructions that name `mcp__macos-harness__*`.

## Permissions

```bash
otto doctor
```

The **Otto** menu bar app opens a setup window. Turn on **Accessibility** and
**Screen Recording** for it in System Settings, then choose **Restart Helper** from its
menu. Run `doctor` again until everything is green.

The menu bar app holds these permissions, so you never give them to your terminal or your
agent. Agents talk to it through the `otto` command, which ships inside the app
and starts it when needed.

`otto permissions` lists what the helper has; `otto permissions grant`
asks for what's missing, opening System Settings at the right page, and `otto
permissions reset` takes it all back so you can start over.

### On Linux

On Linux the helper needs no special rights from the system; the desktop decides what it
may do. Run:

```bash
otto permissions grant
```

It says before each step what the desktop will ask:

- **Sway and other wlroots compositors** let the harness see windows, take screenshots
  and use the mouse and keyboard without asking, so there's nothing to grant.
- **KDE Plasma** shows the harness its windows without asking, and asks once each to
  allow screenshots and remote control of the mouse and keyboard; let it remember
  the answer.
- **GNOME** asks three things once each: to install the Otto extension from
  extensions.gnome.org (it tells the harness where windows are and brings them forward,
  and can't read or type anything), to allow screenshots, and to allow remote interaction
  for the mouse and keyboard (turn on **Allow Remote Interaction**). GNOME remembers each
  answer.

The **Otto** icon in your panel's tray opens the same Control Tower panel as on
the Mac: what agents are doing, Stop all, pairing requests and settings. GNOME shows tray
icons with the AppIndicator extension, which Ubuntu turns on; elsewhere, install it.

`grant` also binds the stop shortcut, **Ctrl+Alt+Super+.**, on GNOME and KDE (on Sway,
bind `otto stop` yourself); `otto resume` lets agents act again after it.

If an agent needs one you haven't granted, a notification offers **Set up**, which runs the
same steps. `doctor` lists each one, and `otto permissions reset` takes them all
back: it uninstalls the extension and makes GNOME forget its answers.

## Connect your agent

```bash
otto setup claude
```

`setup` shows what it will change and asks first. Use `codex`, `cursor`, `gemini` or
`opencode` for those agents, or `pi` to install the skill for pi; `otto setup`
alone shows what's connected. All but pi get an MCP server; pi and other shell-based
agents use the command line directly. For Cursor and opencode, which have no command to add a
server, `setup` edits their config file (`~/.cursor/mcp.json`,
`~/.config/opencode/opencode.json`), keeps a copy of the old one beside it, and won't
touch a file with comments.

Any other MCP host can run the server itself: the command is `otto mcp`
(stdio), and it has three tools, `look`, `do` and `see`; see
[Connect any model](any-model.md). An agent that can run shell commands can use `otto look`,
`otto do` and `otto see`, which take and answer the same.

## Pairing

The first time each agent uses Otto, the menu bar asks you to allow it. Agents
are recognized by their code signature, so updates don't ask again. **Allow** covers every
session of that agent; **This session only** covers just the one asking, and the agent's
next session asks again with its folder on the card. An unanswered prompt is refused after
2 minutes. See and revoke paired agents any time in the panel's settings (gear menu ›
**Settings…**).

## A first look

Three commands work in apps, and an MCP server's three tools are the same ones:

```bash
otto look                            # the running apps
otto look -a Calculator              # what is in the window, each element with a ref (k12)
otto do -a Calculator 'press "7"' 'press "×"' 'press "6"' 'press "="' look
otto see -a Calculator -o calc.png   # a picture of the window
```

`otto do` runs lines, one an argument, or one a line of its standard input. Each gets one line
back:

- `= …` it ran, and what changed in the window;
- `! …` it failed, and why; the lines after it aren't run;
- `~ …` something that changed after the reply of the line before.

An element is named the way `look` prints it: by its label in double quotes (`"Save"`), with
its role when two share a label (`button "Save"`), by its identifier (`#save`), or by its ref
(`k12`). `exactly "Save"` is that label and no longer one, such as "Save All".

An action answers as soon as its own outcome is known. Whatever reads the window next (`look`,
`find`, `read`, `see`, `expect`) first waits for it to settle, also in a command of its own, so
`otto do … 'press "Next"'` and then `otto look …` shows the page after the press.

`-w` names a window by its ID or part of its title, and `--json` gives a result for each line.
The code is 0 when every line ran, 1 when one failed and 64 when one couldn't be read.

## What agents can do

| To | Lines of `do` |
|---|---|
| Look | `look`, `find <text>`, `read <el>` (a list or table to its end), `read page`, `see`, `menus`, `windows`, `tabs` (with the window's profile when the browser names it), `clipboard` |
| Act on an element | `press`, `select <el> [<option>]`, `set <el> <value>`, `focus`, `type`, `key`, `paste`, `choose-file`, `scroll-to` |
| Choose from a menu | `menu File > Save`; `menu extras > <name>` for an icon on the right of the menu bar |
| Use the pointer | `click` (`twice`, `right`, `real`), `hover`, `drag … to …`, `scroll`, `swipe`, `long-press` |
| Wait and check | `wait <text>`, `wait gone <text>`, `wait` alone until the window is still, `expect <el> <state or "text">` |
| Manage windows and tabs | `window activate`, `move`, `resize`, `minimize`, `close` and more; `tab`, `close-tab`, `reload` |
| Start and end an app | `launch [<file or address>]`, `quit` |
| Build, film, use devices | `build`, `record`, `device` ([simulators](ios-simulators.md), [Android](android.md)) |

`otto do 'help'` lists every line and `otto do 'help press'` explains one; both are in the
[reference of the lines](reference/lines.md). The other commands set Otto up and control it:
`doctor`, `setup`, `permissions`, `stop`, `resume`, `journal`, `mcp`, and `flow` for
[repeatable checks](flows.md) ([command line reference](reference/cli.md)).

## How agents act

Agents work through accessibility first, so your cursor stays put. Clicks and scrolls on
things accessibility can't press go to the window in the background where the app accepts
them. Drags, hovers, clicks the app ignores in the background, and real typing use the
real mouse and keyboard, behind guard rails: they wait until you're idle, stop if you touch
the mouse or keyboard, and put your cursor and front app back
([staying in control](security-model.md)).

## Apps without a full tree

Electron, Chrome and other Chromium-based apps hide most of their accessibility tree until
asked; Otto switches it on the first time an agent reads one, and says so. For text no tree has
(canvases, images), `find ocr <text>` and `click ocr "<text>"` use on-device text recognition,
and a point such as `click 120,45` is a pixel of the last picture of the window. Details:
[Chromium apps, text recognition and grids](../knowledge/design/chromium-and-canvas.md).

## Your own Mac app

```bash
cd ~/Code/MyApp
otto do 'build run'      # build the scheme, replace the running copy, say its pid and windows
otto look -a <pid>       # then look at it and work in it as usual
```

`build` finds the `.xcworkspace` or `.xcodeproj` in the folder (or `project=`, `workspace=`, and
the scheme's name after `build`) and asks xcodebuild where the scheme can run. A scheme without
an iOS Simulator builds for this Mac; one with both builds for the simulator unless you add
`mac`, which builds it natively or as Mac Catalyst, whichever the scheme supports.

With `run`, a copy of the app that's already running (the same bundle ID, no other app) is asked
to quit first; one that asks to save stops the run instead of losing your work. The new build
then opens in the background, like `launch`. The command, and a step of a flow, waits for the
build and the app's first window; over MCP the line answers at once and `build status <id>` says
how it goes. Details:
[building and running your own Mac app](../knowledge/design/mac-app-builds.md).
