# Staying in control

Otto gives agents your Mac's apps. These are the controls you have over that,
and what they don't cover.

## Who can use it

- **Permissions stay with the helper.** Accessibility and Screen Recording are granted to
  the **Otto** menu bar app, not to your terminal or your agents. Everything goes
  through it.
- **One approval per agent.** Each new agent asks once, in the menu bar. Agents are
  recognized by their code signature (name, signing team and identifier), found from the
  process that called; **Allow** covers every session of that agent, **This session only**
  just the one asking. See and revoke paired agents under **Agents** in Otto's window (gear menu ›
  **Open Otto**; on Linux, **Otto** in your app menu); a revoked agent asks again the next time it acts.
- **Callers outside an agent**, such as a command you type in Terminal, are named after the
  terminal ("Terminal (typed by you)") and paired the same way.
- **CI's auto-approval** (`OTTO_AUTO_APPROVE=1`) only works when the helper is
  started as a child of the calling shell with `OTTO_LAUNCH=child`, where it has
  only the permissions that shell already had ([flows in CI](flows.md#in-ci)).

## Seeing what agents do

- **The menu bar panel** shows which agent is working in which app and what it did
  recently. A window an agent works in gets an orange outline that follows it; where it
  clicks, a ripple shows.
- **The journal** logs every request per session in
  `~/Library/Logs/otto/journal` (gear menu › **Show Journal**, or
  `otto journal`). Text agents type is never recorded, only its length. Sessions
  are kept for 30 days.
- **Settings** (gear menu › **Settings…**) turn off the window outline (or just the
  outline on windows agents only read) and the "is driving" panel with its click ripple.
  They change what you see, not what agents can do, and ⌃⌥⌘. still stops them. **Clear**
  empties the panel's recent activity list; the journal keeps its own record.

## Stopping agents

Pause one agent session from the panel, or stop them all with the big button or
**⌃⌥⌘.** from any app. Stopped agents stay stopped, even across restarts of the helper,
until you resume them from the panel; an agent that's told it was stopped should ask you.
A stopped session can't get around it by starting a new process.

`otto stop` stops them all from a terminal, and `otto resume` lets them
act again; agents can stop, but only you can resume. On Linux, `otto permissions
grant` binds **Ctrl+Alt+Super+.** through the desktop's shortcuts portal on GNOME and KDE,
which ask you once. On Sway and other desktops without the portal, bind `otto
stop` to a key yourself (`bindsym Ctrl+Alt+Mod4+period exec otto stop` in Sway's
config).

## Real mouse and keyboard

Most actions go through accessibility or to a window in the background and leave your
cursor alone. When an agent needs the real mouse or keyboard:

- it waits until you've stopped typing and moving the mouse, and only one agent drives at
  a time;
- on Linux, it stops when you open [the bar you ask Otto in](ask.md#the-bar-on-linux), and can go on
  once that is closed;
- it stops if you move the mouse or type mid-gesture;
- your cursor is put back afterwards, and so is the app you had in front;
- it refuses to type while Secure Input is on (a password field has focus somewhere).

Several agents can work at once: a window, simulator or Android device a session acts in
stays its own for 30 s after its last step, and the others take turns with the mouse and
keyboard.

To keep agents from clicking windows behind yours, turn off **Clicks and scrolls in the
background** in Settings. Every click and scroll then uses the real mouse, with the guard
rails above, and its result carries a `backgroundOff` notice so the agent knows why.

Settings are saved in the helper's preferences (the dev build keeps its own) and last
across restarts. Only you change them, in Otto's window; no command or tool does, and
`otto doctor` shows them.

## The clipboard

`paste` borrows the clipboard: it keeps what you'd copied, puts the agent's text on it
(marked so clipboard managers skip it), pastes, and puts yours back, unless you copied
something meanwhile. `clipboard` lets an agent read what's on it, but never text a password
manager marked as concealed, and the journal records only that it was read. macOS asks you
the first time Otto reads the clipboard; `doctor` shows whether it may.

## Browser tabs

`go` and `open` put an address in the browser's own address bar and load it, in the
background: your app stays in front and your keys stay with it. If you're working in the
browser, they wait for a pause, and they don't replace a tab you have switched to meanwhile.
On Linux `go` in Chrome is the exception: it brings the window forward and types with the
real keyboard, so an agent you keep to the background can't use it.
`javascript:` and `data:` addresses are refused, so these lines never run code in a page, and
so are addresses with a password in them. The journal keeps an address without its query and
fragment, which can hold tokens; that goes for `launch` as well.

## The policy file

Block apps, or make them read-only, in `~/.config/otto/policy.yaml` (gear menu ›
**Edit Policy…**):

```yaml
blocked:
  - com.apple.Passwords
read_only:
  - Mail
  - Messages
```

Agents can't see blocked apps at all (they're missing from `look` and `windows`), and can
read but not act on read-only ones. `background_only: true` keeps every agent off the real
mouse and keyboard and stops them bringing apps to the front: they work through
accessibility and background clicks, scrolls and keys, and steps that would need more fail.
One agent can be held to it with `otto mcp --background-only` (see
[unattended runs](unattended.md)). A flow can add its own policy for the length of its
run.

## Asking you first

**Ask me before** has Otto ask you before a step, whoever wants it: an agent, your AI or you, in the
bar. It is off until you turn it on, under **Rules** in Otto's window.

| Setting | What it asks about |
|---|---|
| **Nothing** | nothing |
| **What I choose** | the kinds you tick: sending, deleting, paying, signing in |
| **Every step** | everything but looking and scrolling |

The question comes on a card at the top of the screen, and only your click answers it. When you say
no, or nothing for a minute, the step isn't done and the agent is told why. Keys never answer it, so
you can go on typing while it comes up. On Linux the card is shown by `otto-tower`, which comes with
Otto's packages; without it, a step you want to be asked about is refused.

Kinds are known by what a button or menu item is called, in English (“Send”, “Delete”, “Buy now”,
“Sign in”), and by a few keys: Return in chat apps, ⌘⌫ in Finder, Delete in Linux's file managers. A button with another name, or
with only a picture, isn't recognised. Use **Every step** when that matters.

## Dry run

A dry run says what each step would do, and does nothing. Add `--dry-run` for one command:

```bash
otto do --dry-run -a Notes 'press "New Note"' 'type hello'
```

`OTTO_DRY_RUN=1` does it for a whole agent or script, and **Only say what would be done**, beside
**Ask me before**, for everyone. The window stays as it is, so a step that needs what an earlier one
would have opened says it can't find it.

## Passwords in pictures

Pictures have their password fields blacked out, and a picture of a password manager is all black. Otto finds the fields through accessibility, so one in an app that doesn't say its field
is for a password still shows, as does a password that the app itself shows as plain text. Films
leave out password managers only; simulators and Android devices are pictured as they are. Turn it
off with **Hide passwords in pictures**, beside **Ask me before**.

On Linux a film shows that part of the screen, so it ends when a password manager comes in front of
the window. On GNOME and KDE a moment of it, about a tenth of a second, can still get in. To keep agents out of an app altogether, block it in the
policy file.

## What this doesn't protect against

- **It's not a security boundary.** The guard rails protect you from agents' mistakes, not
  from software determined to get around them: anything running as you can edit the
  policy file, and an agent with a shell can do whatever your user can.
- **What agents read, they can send on.** Screenshots and trees of your apps go into the
  agent's context, and from there to its model provider. Block or close apps with data
  you don't want read.
- **System dialogs are yours.** The harness reports a system dialog in front (a permission
  prompt, a password request) and doesn't answer it for you; agents are told not to.

## On GNOME and KDE

The answers to the screenshot question belong to every app that isn't a Flatpak or a
Snap, not to Otto alone: once you allow screenshots, those apps can take them
without asking too, and `permissions reset` makes them ask again. The remote desktop answer
is tied to a token only the harness keeps, in `~/.local/state/otto`, readable by
you alone. On GNOME the extension answers only on your own session bus; on KDE the harness
reads windows through short KWin scripts, which report back over that same bus.

## Private interfaces and the network

Otto makes one network connection of its own, on the Mac: when you open its window, and once a day at
most, it asks GitHub for the list of Otto's releases, to tell you about a newer one. Nothing about
you or your Mac is in that request. Turn it off with **Look for a newer version** in the settings.
Another is yours to turn on: when you pick a model for [the talk bar](ask.md), your request, what you said and what was done since Otto was started (the newest 300 entries), the names of your open apps, the text of the window in front and of what the AI
asks to read, and a picture of that window when it asks for one or there is little to read, go to the
address you gave, or to Claude Code, Codex or OpenCode on your computer, which send them to the company behind the model you use there. On Linux there is a third: when you
press **Download** under **Speaking**, Otto fetches a speech engine and model from GitHub, and checks
them against the checksums it has before it opens them. Your voice never leaves your
computer, only the text of a request does when it goes to a model you picked, and the microphone is on only while you hold the keys, or, with **Always listening**, from one press
of them to the next. Then all you say goes to that model. Agents can't
use the bar, turn on the microphone or change its settings. (On GNOME, `permissions grant` asks GNOME
Shell to install the extension, and GNOME downloads it from extensions.gnome.org.) Background clicks and scrolls use private
macOS functions (SkyLight's event posting); if a future macOS removes them, those actions
fall back to the real mouse and nothing else changes. You can make that choice yourself
with the background setting above.

Found a vulnerability? Report it privately as [SECURITY.md](../SECURITY.md) describes.
