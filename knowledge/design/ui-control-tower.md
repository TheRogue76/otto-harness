---
type: Design
title: "Helper UI: Control Tower"
description: The chosen menu bar design (direction B, refined in October 2026) in light and dark, what each surface shows, the settings page, and the rules behind sessions, stopping, pairing, settings and the on-screen window marker.
tags: [design, ui, menu-bar, pairing, overlay, safety, settings]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T20:57:43Z }
sources:
  - id: canvas
    resource: a private design canvas
    title: macOS Harness UI directions (design canvas, private)
    author: claude-code/claude-opus-5-5
  - id: choice
    resource: The owner's decision, 2026-10-06
    title: Owner's pick of direction B, light and dark
    author: human:parsa.nasirimehr
  - id: refresh
    resource: a private design canvas, October 2026
    title: macOS Harness UI refresh (design canvas, private)
    author: claude-code/claude-opus-5-5
  - id: refreshChoice
    resource: The owner's decision, 2026-10-10
    title: Owner's pick of direction 1, Control Tower refined
    author: human:parsa.nasirimehr
  - id: settingsIssue
    resource: https://github.com/TheRogue76/macos-harness/issues/27
    title: "Control Tower settings (#27)"
    author: human:parsa.nasirimehr
---

# Decision

Three directions were drawn: A Quiet Native, B Control Tower and C Co-pilot
Island.[^canvas] The owner chose **B**, in both light and dark.[^choice] The
helper follows the system appearance.

The design was refreshed in October 2026 to fix three faults: the
gear wasn't centered, the window outline didn't line up with the window, and
it was drawn over whatever the user was looking at when the agent's window
was behind it or on another Space. A second canvas drew four directions
(Control Tower refined, Beacon, Ledger, Modules);[^refresh] the owner picked
**Control Tower, refined**.[^refreshChoice]

One rule across everything: **orange means an agent is in control**. Blue
stays the system's "you".

The settings page ([#27](https://github.com/TheRogue76/macos-harness/issues/27))[^settingsIssue]
was drawn in the same language in October 2026 and hasn't had a design
review with the owner yet.

# Surfaces

| Surface | What it shows |
|---|---|
| Menu bar icon | Template glyph (window with a cursor). An orange dot appears when agents are active or stopped, a pairing request waits, or a permission is missing |
| Panel (click the icon) | Header: the app mark, the name, an `Idle` / `● N driving` / `Stopped` pill and a 28 pt gear button (settings, set up permissions, edit policy, show journal, restart, quit). Session cards: window thumbnail (orange ring while the agent acted in the last 10 s), `agent in app`, last step, `now · step N · mm:ss` or `38 s ago · …`, Stop or Resume. Rows for stopped agents that are idle. A readiness line (`Screen Recording and Accessibility are on` and the paired count); chips that open setup only while a permission is missing. The last 5 activities under a divider. Summaries leave element refs out. `Stop all agents ⌃⌥⌘.`, or `Resume all agents` while stopped. Every page is as tall as its content, up to the room between the icon and the bottom of the screen; past that it scrolls |
| The app's window | A list of pages at the side with `Stop all agents` below it. **Home**: whether the permissions are on, the session cards, three numbers (paired agents, steps today from the journal's files, rules) that open their pages, a card while a dry run is on, and the offer to set up talking until it is. **Agents**: the session cards and the paired agents with Revoke. **Talk**: the bar, speaking, the keys and the AI (see [talking to Otto](/design/talk.md)). **Rules**: ask me before, dry run, hidden passwords, and the policy's apps. **Journal**: the last steps, and the files. **Settings**: start at login, input, what shows on screen. Native small switches in the system accent: they're the user's own controls, so blue, not orange |
| Pairing card (inside the panel, opens by itself) | Monogram, name and the session's folder, "Signed by <organization> · team <ID>" (or a warning when unsigned), what an allowed agent can do, a "Started from" chain ending in the command, then Deny / This session only / Allow |
| Setup window | Progress ring, a card per permission with a picture of its switch, "Open System Settings", a restart note while Screen Recording is off, and Done once both are on. Opens at launch when a permission is missing |
| Window marker | A 2 pt orange ring just outside the edge of the window an agent read, captured or acted in, with the window's own corner radius and a soft glow, and a tab on its top edge (`Codex · pressed button “Save” · step 14`; inside the title bar, clear of its buttons, when there's no room above). Fades after ~1.6 s; never on our own windows; can be switched off in Settings, for reads alone or altogether |
| Ripple and HUD | A ripple where an agent clicks or presses, left out when another window covers that point, and a "<agent> is driving" panel with Pause and Stop, both for M2 and M3 actions; one switch in Settings turns both off |
| App icon | The Control Tower mark, rendered by `scripts/render-icon.swift` |

# The window on the Mac

- **The settings are in one place.** The panel had a settings page; it is
  gone, and `Settings…` in the gear menu opens the window at its own.
- **The app is in the Dock only while the window is open.** It stays a menu
  bar app: the activation policy goes to regular when the window opens and
  back to accessory when it closes.
- **It opens when a person opens the app**, from the Finder, the Dock or
  Spotlight. The command line starts it with `open -g` and the argument
  `--in-background`, and then no window shows, nor at login. macOS makes an
  app without a Dock icon active too late to tell the two apart by that.
  Opening it while it runs arrives as “opened again” either way, without
  arguments; there, what counts is whether the app is active 300 ms later.
- **Agents' real keys are held back for the talk bar only**, which has the
  keyboard without its app being in front. The window gives the keyboard up
  when the agent's app comes forward.

- **Agents can't click Otto's own windows.** A real click goes to whatever is
  on top, so before one Otto looks for a window of its own there that takes
  clicks (`OwnWindows`) and refuses. Its rings and ripples let clicks through
  and don't count, but accessibility is still asked what is under them: the window
  list alone leaves out what isn't at the usual level, such as a system dialog,
  and a click would land on it. Under its own drawings Otto asks on the main
  thread, for the reason below. This is what makes a yes on the question card the user's.
- **Its own elements are read on the main thread.** Accessibility calls on an
  element of the calling process run the interface's code right there, on the
  calling thread. Off the main thread SwiftUI can throw there with its lock
  held; the exception is swallowed, the lock stays taken and the app hangs
  for good. It happened within a few looks at the window while it drew.
- **It says when a newer version is out**, on its home page. It asks GitHub's
  list of releases when the window opens, once a day at most, and can be
  turned off. A pre-release is offered only to someone who has one.

# Rules

- **Sessions.** One agent process's run of activity; it ends after 120 s of
  quiet. Two sessions of the same agent get separate cards, named by their
  folders (see [several agents](/design/several-agents.md)).
  A card gets an orange edge while the agent acted in the last 10 s.
  `hello` and `doctor` aren't activity.
- **Stop.** Per agent from its card, or everyone with Stop all or ⌃⌥⌘. (a
  Carbon hotkey, so it needs no Input Monitoring). Stopped agents' gated
  calls fail with error 1004 and a message telling them to ask the user.
  `hello` and `doctor` still answer and report `stopped`. **Only the user
  resumes**; no command can. Stops are saved in the helper's defaults, so a
  helper restart doesn't clear them.
- **This session only.** The approval lasts while the agent process that
  asked keeps running (its pid, from the process chain), then lapses, and
  covers only that process.
- **Our own UI is never highlighted**, which avoids feedback loops when an
  agent inspects the helper.
- **Settings.** Kept in the helper's defaults (`backgroundRoute`,
  `showWindowOutline`, `showActivityOnScreen` for reads, which predates the
  page, and `showDrivingPanel`), all on until the user turns them off, so
  the dev and release helpers each have their own. `doctor` reports them.
  **Only the user changes them**: there's no command or tool for it, so an
  agent can't hide its outline or the driving panel (one with a shell could
  still write the defaults, as it could edit the policy file).
- **Background route off.** Clicks and scrolls, and `press` on an
  element without an AX action, go straight to the real mouse as `click real`
  would, with its guard rails, and say so in a `backgroundOff` notice. The
  notice only appears where the route would have been tried (a window on
  the current Space, with the private calls present). Keys aren't affected.
- **What's drawn is only drawn.** Turning off the outline or the driving
  panel and ripple changes nothing an agent can do; the stop hotkey and the
  panel's Stop still work. With the ripple off, real input doesn't pause
  the 180 ms it otherwise waits so the ripple shows first.
- **Clear and Revoke.** Clear empties the panel's recent list only; active
  sessions and the journal stay. Revoke removes a stored pairing and that
  agent's "This session only" approvals, so its next gated call asks again.
- **The panel opens on the dashboard** whenever it's shown again after
  closing, even if it closed on the settings.
- **The marker belongs to its window.** It sits at the normal window level,
  ordered directly above the agent's window, so whatever is in front of that
  window covers the ring and tab too. Every 100 ms it rereads the window
  from the window server: it follows moves and resizes, reorders itself if
  the window comes forward, cuts out what covers the window, and hides while
  the window is minimized, hidden or on another Space. The corner radius is
  measured once per window from a capture of its corner (16 pt until then).

# Linux

The owner's decision: the macOS experience as closely as Linux allows. The
helper stays headless and serves the tray icon itself over D-Bus
(`TrayIcon`: StatusNotifierItem for the icon, DBusMenu for its menu); the
windows (the panel, the app's window, pairing card and setup) come from a separate
GTK 4 and libadwaita app the helper starts, so a UI crash can't take the
helper down and servers and CI need no GTK.

- **Tray icon.** The macOS glyph drawn as an SVG, symbolic so the panel
  recolours it, and the same orange dot (#FF450F) under the same rules:
  agents active or stopped, a pairing request waiting, or a permission
  missing. Until the panel exists, clicking it opens a menu: the state
  (`Idle`, `● N driving`, `Stopped`), each session with its last step,
  idle stopped agents, Resume all agents, Stop all agents with its
  shortcut, Set up permissions… while one is missing, Show journal, and
  Quit. KDE, Sway's bars and Ubuntu's GNOME (its AppIndicator extension)
  show it; plain GNOME needs that extension. Once the panel app is
  installed next to the helper, a click opens the panel and the menu moves
  to a right-click.
- **Top-bar icon on GNOME.** Ubuntu's AppIndicator extension opens a
  tray icon's menu on a single click and calls `Activate` only on a double
  click, so a tray icon there can't open the panel the way the Mac's
  menu bar icon does. The harness's own Shell extension (version 3) draws
  the icon in the top bar instead (`ShowIcon(title, attention)`, the
  glyph with an orange dot), removes it when the helper's bus name goes,
  and emits `IconClicked(x, y)` with the icon's bottom middle, where the
  panel is placed. It works on any GNOME, with or without AppIndicator
  support. KDE and Sway keep the StatusNotifierItem, where a left click
  calls `Activate`.
- **The icon follows what shows it.** The helper outlives a login, GNOME
  Shell, Plasma and Sway's bars, so it watches the owners of two bus names,
  the extension's and `org.kde.StatusNotifierWatcher`, and shows the icon
  anew at each arrival (`IconPlan` decides, `IconKeeper` carries out). The
  same owner counts as a new arrival when it let go of the name in between:
  GNOME Shell keeps its connection while the extension is turned off and
  on, and the icon is gone all the same. The extension comes before the
  tray, and the old icon goes before the new one is shown, so there is
  never a second one. Hosts get 300 ms to settle, and one that doesn't
  answer is tried four more times over 7.5 s. Each tray icon has a bus name
  of its own (`…-<pid>-<n>`), since the last one's may not be free yet.
  Restarting `plasmashell` alone needs nothing: `kded6` keeps the watcher.
- **A new login may be another session.** The helper's variables are from
  its start, and a new session can have another display, always has another
  `SWAYSOCK`, and on GNOME another `XAUTHORITY`. When the display or Sway no
  longer answers or that file is gone, `SessionEnvironment` takes those
  variables from systemd's user manager into the helper's own environment,
  which the compositor connections and the windows' processes read each
  time. It looks before the icon is shown or opens something, and every
  30 s. A session that still answers is never left, so a helper in a nested
  desktop stays there. Sway users have to import `SWAYSOCK` into systemd,
  as for the first start. When systemd names a display that isn't there either,
  [the display is looked for](/design/talk-linux.md). The windows' processes end with their display; a
  click starts a new panel, and the bar starts again by itself.
- **Start at login.** A switch in Settings on both platforms: an XDG
  autostart entry that runs the helper on Linux
  (`~/.config/autostart/io.github.therogue76.Otto.desktop`), and
  `SMAppService.mainApp` on the Mac. Off by default; packages may turn it
  on.
- **Setup window.** As the Mac's: a progress ring (`3/6`), "N more and
  you're set", and a card per permission (what it lets agents do, then ✓ On,
  ✓ Nothing to allow here, or an orange button for the desktop's own
  dialog: Install the extension…, Allow screenshots…, Allow control…, Allow
  recording…, Add the shortcut…), then Done once nothing is missing. The
  helper opens it when it starts with something missing, from the
  notification's Set up, and from the panel's Set up…; the running panel
  app opens it when the state says `showSetup`, or a new one starts with
  only it. It shows once its first state is in, so the desktop centres it
  at full size, and the cards scroll past 400 pt so it fits small screens.
- **Panel.** `otto-tower`, a GTK 4 and libadwaita app in Swift,
  laid out as the Mac's: the mark, the name, the `Idle` / `● N driving` /
  `Stopped` pill and a gear; pairing cards (Deny, This session only,
  Allow); a card per session with an orange edge while it acted in the
  last 10 s, its last step, `now · step N · mm:ss` and Stop or Resume;
  stopped agents with Resume; the readiness line (`Ready · N paired
  agents`, or what's missing with Set up…); the last five activities; and
  the orange Stop all agents with the bound shortcut, or Resume all
  agents. `Open Otto` opens the app's window and the gear opens it at
  Settings; the panel has no settings of its own and closes itself then, since a session
  without a keyboard never tells it that the focus went. It closes when it loses focus or
  on Escape, and a second click brings the open one forward.
- **The app's window.** The same pages, order and words as the Mac's, in a
  process of `otto-tower` of its own (app ID `io.github.therogue76.Otto`, the
  desktop entry's, so the desktop shows Otto's name and icon). So it outlives
  the panel, which ends when it loses the focus, and closing it leaves the
  helper running. It reads one state (`tower.window`) every second while open.
  A state asked for before the user's last change is dropped, or a switch
  would jump back. It opens from the panel, from the tray icon's menu, and
  with `otto-helper --window`, which the desktop's app menu runs and which asks
  the helper that already runs (`tower.open`). That is refused to agents, as
  opening the bar is.
- **What differs from the Mac's window.** Settings has only what Linux honours:
  start at login, the outline, the outline for reads, and the driving panel.
  It also has Quit, since the top-bar icon on GNOME has no menu. There is no
  notice of a newer version; packages update themselves. Switches and buttons
  are libadwaita's, in the user's accent colour.
- **App menus list Otto** through the desktop entry the packages and
  `install.sh` install. Its `Exec` is `otto-helper --window`. KWin compares only
  the program with the one that asks for a picture, so the argument doesn't
  matter to it. Choosing Otto again brings the open window forward. GNOME does
  that itself, since the window has the entry's ID; on KDE and Sway the helper
  does. `StartupNotify` is off, since the window is another process's and
  nothing would end the busy pointer. Otto isn't in `Development`, which would
  put it in a second submenu on KDE.
- **Where no helper runs yet**, `--window` finds systemd's socket listening and
  asks through it. systemd then starts `otto.service`, which opens the window,
  and the first process ends. Without systemd the process becomes the helper.
  Of several helpers started at once one gets the socket: they look for another
  and bind under a lock on the socket's folder. Without it two could both run
  after a double click. As at every start of the helper, the setup window opens
  too while something is missing.
- **The entry for a user without a package stays hidden.** `grant` writes it, so
  that the portal knows the app ID, and its `Exec` is a command for a terminal.
  The user's data folder comes before the system's, so it would hide a package's
  entry of the same name. The helper removes it at its start when another one is
  installed and it is, but for the path in `Exec`, exactly what Otto writes. One
  that somebody changed stays.
- **Replacing the entry keeps the shortcuts**, on GNOME 50 and Plasma 6.6: both
  desktops keep them under the app ID. The keys worked right after the swap,
  after a restart of the helper, of the portal and of both, and no dialog came.
- **GNOME's Autostart switch** for Otto, in Settings under Apps, writes the same
  file as Otto's Start at login, with the entry's `Exec`. So the window opens at
  every login when it is turned on there, and doesn't with Otto's own switch.
- **Placing the panel.** Wayland doesn't let an app place its own window,
  so the helper does, as on the Mac the panel hangs under the icon: the
  tray's `Activate(x, y)` says where the icon was clicked, the helper waits
  for the panel's window and has the compositor move it just below that
  point (above it for a bottom panel), inside the work area: GNOME through
  the Shell extension's `PlaceNear` (version 2, which only moves windows
  whose app ID starts with `io.github.therogue76.Otto`), KDE
  through a KWin script, Sway by floating it and moving it through IPC.
  The panel stays transparent until the helper says it's placed (or two
  seconds pass), so it never shows in the middle first. GNOME lists the
  panel's window before it's mapped, at 0×0, and centres it when it maps,
  undoing any earlier move, so the helper waits until the window has a
  size, places it, and places it again 200 ms later. Where the tray
  host gives no point, it goes to the top right.
- **Window marker.** As the Mac's: after an action (and after reads and
  screenshots when Settings say so) the helper outlines the window it
  acted in, with the tab `Claude Code · pressed button “Increment” ·
  step 2`, fading after about 1.6 s. On GNOME the Shell extension draws it
  (`Outline(id, caption)`, version 4, refused for the harness's own
  windows) as St actors just above the window's actor in the window group,
  so windows in front cover it, and they follow its moves and resizes. The
  helper remembers which compositor window each `place` landed in, so it
  outlines that one. St draws a `box-shadow` as a filled shape, which
  tinted the whole window orange, so the glow is a second, fainter and
  wider ring. On KDE and Sway, whose compositors can't draw it, the panel
  app draws it in a window of its own: `otto-tower` started as the
  marker app (app ID `…Otto.Marker`, accessibility off), clear but
  for the same ring, glow and tab, with an empty input region so clicks go
  through. It gets each marker from `tower.mark`, a long poll that only the
  marker process the helper started may call. The helper lists the target
  window, hands the marker app the caption (it maps, all but clear), waits
  for its window, has the compositor put it round the target's outer frame
  (title bar included), then says to show it. KDE raises it above the target
  and then every window that was above the target again, so those cover
  it, and gives focus back if the marker took it. Sway floats it with no
  border and `no_focus`, so it's above tiled windows. While it shows, the
  helper reads the window again every 100 ms and puts the marker round it
  again when it moved or changed size, as the Mac's marker does (a KWin
  script kept loaded to follow it instead made other scripts go unanswered). After the fade
  the window hides until the next marker.
- **Ripple.** As the Mac's, under the same setting as the driving panel: a
  ring that grows from a third of its 74 pt and fades round a 30 pt dot,
  over 0.8 s, where an agent clicked (real input) or pressed (the
  element's centre, when the compositor says where the window is). GNOME's
  extension draws it (`Ripple(id, x, y)`, version 5) just above the window,
  like the marker, so windows in front cover it; on KDE and Sway the marker
  window draws it, with or without the ring. Unlike the Mac's, real input
  doesn't wait for it to show first.
- **Driving panel.** As the Mac's: "<agent> is driving", how long the
  session has run, the session's folder, app, steps and kind, who's in line
  for the mouse and keyboard, Pause (stops this agent) and Stop with the
  bound shortcut (stops everyone), bottom right, hidden 8 s after the
  agent's last action. It's a second window of the marker app (titled
  "Driving panel"), on every desktop, under the same setting as the ripple.
  The helper starts the marker app with itself, hands the panel over through
  `tower.mark`, puts it in the corner once it maps and again 200 ms later
  (KWin places a new window itself just after mapping it), then shows it.
  The marker process may call `tower.act` for `stop` and `stopAll` only.
  Neither of its windows may keep focus, or keys an agent types would go to
  them: Sway's `no_focus` rule covers that; on KDE a KWin script loaded once
  and kept, and on GNOME the Shell extension (version 5), give focus straight
  back to the window that had it. Clicks on the buttons still work. KDE keeps
  the panel above other windows, and so does GNOME through the extension's
  `KeepAbove` (version 7), which only takes the harness's own windows. The Mac's
  "is waiting" line for an agent waiting for the mouse and keyboard isn't
  shown yet.
- **Pointing something out.** `point` draws the Mac's ring and note in one more
  window of the marker app (titled "Pointing"), clear but for them, with an
  empty input region, so real clicks of the user's and of agents go through.
  - The steps go through `tower.mark` and are answered with `tower.pointed`:
    the app lays the note out and says how large it is, the helper sizes the
    clear window and puts it in place, and only then is it shown. `do` replies
    once the app has painted it, in about 0.3 s, or 0.5 to 0.8 s for the first.
  - It is refused, with what to do instead, when the element's middle is behind
    another window or a menu the app has open, or the window is minimized or on
    another workspace, and when the ring didn't come up. Otto's own windows
    count as covering, unlike on the Mac, except those clicks go through.
  - **Full screen and open menus.** KDE and Sway show nothing above a full
    screen window, and menus above everything, so `point` is refused in both.
    On KDE the window still counts as shown there, so only the refusal keeps
    the reply true. GNOME shows the ring above both.
  - The helper looks every 150 ms and takes the ring away when the window moved,
    changed size, closed, was minimized or covered at that place, when the
    element moved, and when agents are stopped. A newer ring replaces it; steps
    of an older one are dropped.
  - **When the window gets the focus it goes.** On GNOME, minimizing the window
    in front hands the focus to the ring, and the extension's focus guard
    activates the window before, which restores it. So the first minimizing only
    takes the ring away and the next one works. The extension would have to
    leave a minimized window alone to change that.
  - The first ring blinks the focus on GNOME as its window maps; no letter typed
    meanwhile was lost in several hundred.
  - Agents' pictures of a window don't show it. Films do, since they record the
    screen, as they do the marker.
  - GNOME's extension doesn't say which workspace a window is on, so there a
    window on another workspace isn't refused.
- **Only the panel acts for the user.** The helper accepts `tower.state`
  and `tower.act` only from a panel process it started itself (the
  connection's peer pid, which it recorded when starting it, running the
  panel's executable) carrying the random token it gave that panel, so an
  agent can't stop, resume, pair or revoke through them. The token alone
  wouldn't do: any process of the same user can read another's
  environment from `/proc/<pid>/environ`. Making the panel non-dumpable
  would hide it, but it also hides the panel's `/proc` entries from the
  helper (so the executable check fails) and from xdg-desktop-portal (so
  libadwaita gets no colour scheme and draws light), so it isn't done; the
  pid check is what holds. The panel's
  reads aren't activity and aren't journalled.

# Colours

The organization design system's neutral greys plus its orange, as dynamic
light/dark tokens in `UI/Theme.swift`. Filled orange buttons use `#D93100`
so white text keeps a 4.5:1 contrast.

# Debug commands

Hidden `spike` commands for reviewing the UI without touching real state:
`panel`, `window <page>`, `settings` (the window's settings page),
`talk-setup <step>`, `setup [missing]`,
`pairing-demo` (a made-up agent; the answer is discarded), `paired-demo`
(pairs that made-up agent until it's revoked in Settings, so the list and
Revoke can be checked without touching real pairings; no real caller has
its key, since a caller's key starts with a known agent's, a terminal's, an
app bundle's or an unknown process's name), `overlay-demo <app or window ID>`, `appearance light|dark|system` (the
helper only) and `stop-all`.

`screen <x> <y> <w> <h> [name] [app…]` saves a capture of part of the screen
showing only the helper's own windows and those of the apps named, so a
check never captures what else the user has open; `corners <app>` reports
each window's measured corner radius. Both are for checking the UI against
the design. `session-demo` adds a made-up second session of the calling
agent to the panel until it goes quiet, and `turn-demo` has made-up sessions
hold and wait for the mouse and keyboard.

# Not done yet

- The HUD's Pause button and showing the HUD automatically while an agent
  acts (M2/M3).

[^canvas]: macOS Harness UI directions (design canvas, private)
[^choice]: Owner's pick of direction B, light and dark
[^refresh]: macOS Harness UI refresh (design canvas, private)
[^refreshChoice]: Owner's pick of direction 1, Control Tower refined
[^settingsIssue]: Control Tower settings (#27)
