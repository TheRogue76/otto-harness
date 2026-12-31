---
type: Design
title: Talking to Otto on Linux
description: How the Mac's talk bar, speech, question card and window come to Linux, and in what order.
tags: [design, linux, voice, talk]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-31T18:55:58Z }
stale_after: 2027-06-27T00:00:00Z
sources:
  - id: portal
    resource: https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html
    title: The GlobalShortcuts portal
  - id: kdehold
    resource: https://bugs.kde.org/show_bug.cgi?id=484525
    title: KDE bug on shortcuts that are held down
  - id: gone
    resource: "Both shortcuts pressed with virtual keys before and after the portal, the desktop's part of it, and GNOME Shell or KWin were ended, in private desktops with GNOME Shell 50.1 and KWin 6.6.7, and after a new Sway session, debug build, 27 December 2026"
    title: The shortcuts, after a restart of what holds them
    author: claude-code/claude-opus-5-6
  - id: login
    resource: "GNOME Shell and the portal's programs ended and started again 8 s later with the same helper, in private desktops with GNOME Shell 50.1 where GNOME's part of the portal couldn't start in between; the calls to the portal read from the bus, debug build, 27 December 2026"
    title: The shortcuts, after a logout and a login
    author: claude-code/claude-opus-5-6
  - id: held
    resource: "A shortcut bound through the portal and held for 0.1 and 1.5 s with virtual keys, in private desktops with GNOME Shell 50.1 (portal version 1) and KWin 6.6.7 (portal version 2), 27 December 2026"
    title: The shortcut, pressed and held
    author: claude-code/claude-opus-5-6
  - id: loop
    resource: "A test program with Swift 6.4.1 that serves the main queue from GLib's loop, linked to the shared and to the static Swift libraries, 27 December 2026"
    title: The main actor in GLib's loop
    author: claude-code/claude-opus-5-6
  - id: binds
    resource: "Binding one and two shortcuts in one and two portal sessions, before and after a restart, in private desktops with GNOME Shell 50.1 and KWin 6.6.7, 27 December 2026"
    title: Two shortcuts of one app
    author: claude-code/claude-opus-5-6
  - id: bar
    resource: "The bar used with real keys in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 27 December 2026"
    title: The bar, tried and timed
    author: claude-code/claude-opus-5-6
  - id: robbed
    resource: "3,000 letters typed by an agent (400 slow ones on Sway) while the bar opened, 12 to 14 times on each desktop, and 150 letters typed in the bar while markers, the driving panel and new windows of an agent's came up, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, 27 December 2026"
    title: Where the letters went
    author: claude-code/claude-opus-5-6
  - id: keys
    resource: "Shortcuts of two apps with the same keys, and with keys taken away or changed in the desktop's dialog and settings, before and after a restart, in private desktops with GNOME Shell 50.1, GNOME Settings 50.3 and Plasma 6.6.7, 27 December 2026"
    title: Whose keys they are
    author: claude-code/claude-opus-5-6
  - id: window
    resource: "Every provider's fields used with real clicks and keys against a server on 127.0.0.1 and stand-ins for the tools, with gnome-keyring unlocked, locked and missing, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 27 December 2026"
    title: The providers, tried
    author: claude-code/claude-opus-5-6
  - id: card
    resource: "The question card with real clicks and keys, and clicks and keys of an agent's, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 27 December 2026"
    title: The question card, tried
    author: claude-code/claude-opus-5-6
  - id: speech
    resource: "Speaking to the bar and to the setup's practice page through a virtual microphone fed with recordings, and the files fetched from a server on 127.0.0.1, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 27 December 2026"
    title: Speaking, tried and timed
    author: claude-code/claude-opus-5-6
  - id: headset
    resource: "Speaking to the bar and to the practice page through a stand-in for a headset, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1 and PipeWire 1.6.2: the source WirePlumber shows, silent until its own microphone is added 0 to 2 s after something records, and sound 0 to 2 s after that; also one with zeros between words, one that comes on and stays silent, and one that never comes on. Debug build, 27 December 2026. No Bluetooth was involved"
    title: The stand-in for a headset
    author: claude-code/claude-opus-5-6
  - id: autoswitch
    resource: https://gitlab.freedesktop.org/pipewire/wireplumber/-/blob/0.5.13/src/scripts/device/autoswitch-bluetooth-profile.lua
    title: WirePlumber 0.5.13, how a headset's microphone is turned on
  - id: always
    resource: "Requests spoken one after another into a virtual microphone fed with recordings, letters typed in another app with a virtual keyboard meanwhile, a stand-in for the AI, and 15 minutes with a request now and then, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 27 December 2026"
    title: Always listening, tried
    author: claude-code/claude-opus-5-6
  - id: loops
    resource: "A stand-in for the AI that takes a step every 0.6 s, by accessibility and by real keys in turn, with the shortcut held or requests played into a virtual microphone meanwhile, 7 s of made noise and Escape pressed four times, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, 31 December 2026"
    title: Speaking and Escape while the AI works, tried
    author: claude-code/claude-opus-5-6
  - id: talks
    resource: "25 s of joined recordings of one computer voice without a pause, heard by the engine from a virtual microphone, and scripted words, while a stand-in for the AI takes a step every 0.6 s, in private desktops with Sway, KWin 6.6.7 and GNOME Shell 50.1, debug build, 31 December 2026"
    title: Long talk and presses while the AI works, tried
    author: claude-code/claude-opus-5-6
  - id: phrases
    resource: "Recordings of computer voices, 31 commands and 54 other requests in up to 6 voices, clean, quiet, as from a headset, noisy, after a wait and cut short, 52 made noises, and 45 s of requests joined, all through the built speech process with 4 threads on one desktop processor of 2024 with 8 cores, debug build, 28 December 2026"
    title: Whole phrases, measured
    author: claude-code/claude-opus-5-6
  - id: gate
    resource: "40 spoken requests with quiet between them, as they are and with white, pink and humming noise and the clicks of a keyboard mixed in, through the level check alone, 27 December 2026"
    title: The level check, measured
    author: claude-code/claude-opus-5-6
  - id: claude
    resource: https://code.claude.com/docs/en/setup
    title: How Claude Code is installed
---

The behaviour is the Mac's, as [talking to Otto](/design/talk.md) has it: one
way of working, one history, and the thinker for all Otto doesn't know.
`TalkModel`, `TalkSession`, `SpokenPart` and the thinkers are in
`HarnessClient`, which builds on Linux already. What is missing is what the
Mac takes from the system.

# Where it runs

- **The bar is a window of `otto-tower`**, started by the helper as the panel
  and the markers are, and kept running while talking is turned on. The
  helper stays without GTK.
- **`TalkModel` runs there as it is.** It belongs to the main actor, which
  GTK's loop doesn't serve by itself. The loop watches the main queue's file
  descriptor (`_dispatch_get_main_queue_handle_4CF`) and drains it
  (`_dispatch_main_queue_callback_4CF`), as CoreFoundation's own loop does;
  2,000 hops to the main actor took 7 ms, with the static libraries too.[^loop]
  The descriptor's counter has to be read before each drain. Otherwise it stays
  readable, the loop spins, and GTK never gets to draw: the bar's window
  didn't show at all.
- **Its requests are the user's.** The Mac's bar is in the helper, so its own
  connection counts as the person's. On Linux a connection becomes the
  person's by asking for it (`tower.bar.join`), and only when it comes from the
  process the helper started for the bar.
- **Each secret lets in one connection.** The token in the bar's environment is
  used up by its first connection, since others of the same user can read an
  environment. Over that connection the bar gets a ticket for each further one:
  the one that waits for what to do, and those of `TalkSession`. A bar that is
  started again gets a new token, and the tickets of the old one end with it.
  Who is asking is checked before the secret is looked at, so a wrong process
  can't use one up.
- **The bar gives the focus back before the lines run.** Wayland has no panel
  that takes keys without focus. So the helper notes the window in front
  before the bar opens and activates it again before the first line; the bar
  stays in sight without the focus while it works, and gets it again only when
  there is something to put right or to pick. If the user has gone to another
  window by then, it isn't taken from them.
- **The bar stays when the user goes to another window**, as the Mac's panel
  does; the shortcut brings it back, over the window they are in then. When the
  window that was in front is gone, the bar keeps the focus while the request
  runs, and agents' real input is let through all the same, since the request
  may need it to bring a window forward.
- **The bar takes the focus back from a window that came up by itself.** The
  frame and the panel Otto marks an agent's work with never keep it. A new
  window does lose it to the bar when an agent began a step in the last 10 s,
  since the user would go on typing in it; once for each window, so that one the
  user goes to is theirs. A window that was there before counts as the user's
  choice, so an agent that has an app raise its own old window takes the
  focus.[^robbed]
- **What was full screen goes back to it.** Sway takes a window out of full
  screen when the bar gets the focus over it. It is made full screen again as
  the focus goes back, so the bar can't be seen while the request runs, and
  comes back when there is something to put right.
- **The apps come from the helper**, which knows the desktop entries and what
  runs. An app's ID is its desktop entry's, and the lines have to find a
  running app by it: “switch to Text Editor” started a second copy, since
  accessibility calls that app gnome-text-editor. The policy asks about every
  name an app has, so a rule on one of them holds whichever is used.
- **The AI is any of the Mac's providers, or none**, stored as the Mac stores
  it. The user picks it on the page Talk of [the app's
  window](/design/ui-control-tower.md).
- **Claude Code is looked for in `PATH` and then where installers put it**:
  its own, npm's prefixes, the version managers for Node, bun, Homebrew, Nix and
  the packages.[^claude] A helper that the desktop starts doesn't have the
  shell's `PATH`, and no shell is started to ask for it. The npm package holds a
  program and not a script any more, but older ones and OpenCode's may need
  Node, so the folder it is in is added when no other has it.
- **It needs the compositor's help** (the Shell extension on GNOME). Without
  it neither the app in front nor the focus can be had, so the bar can't be
  turned on, and its setting says why.

# No agent can ask as the person

- **Otto's windows are the user's on Linux too.** Only `window` and `collect`
  refused them: an agent could read the setup window by the name `otto-tower`
  and press what is in it. Every line that acts refuses them now, as `OwnUI`
  does on the Mac; reading them is still allowed.
- **No real input while the bar has the keyboard.** The helper closes the
  [gate](/design/actions.md) for the bar's process and waits until nothing of an
  agent's is on its way before the bar can get the focus: when it opens, and when
  it comes back with something to put right. It opens the gate once the focus is
  back. The bar's process outlives its window, so the gate's own opening when the
  process ends covers only a bar that dies; every 2 s the helper also looks
  whether the bar still has the focus. When the user clicks in the bar
  themselves, the focus is there before the gate is closed, so the field takes
  nothing until the helper has said that it is. An agent is told how much was
  typed, or why nothing was done, and to try again.[^robbed]
- **No real click where a window of Otto's is on top**, whichever window the
  click is meant for. The marker doesn't count, since clicks go through it.
- **Letters land where they should.** None of an agent's text got in the bar in
  any opening, and the agent was told the right number each time it was cut
  short. Of 150 letters typed in the bar at 40 a second, none was lost and at
  most one went to a window an agent opened before the bar had the focus back, on
  each of the three desktops. That one letter is the limit: no desktop lets the
  helper say beforehand that a new window may not take the focus.[^robbed]
- What Otto can't prevent is a program with input of its own, such as one that
  uses Sway's virtual keyboard. That needs no Otto.

# A key for a provider

- **Kept in the Secret Service and nowhere else** (GNOME Keyring, KWallet or
  another), under the address it was typed for. Without one the field is
  disabled, and the page offers the tools and a server that needs no key.
- **The window hands a key over and never gets one back.** What it reads of the
  helper lists the addresses that have a key. So the helper asks an address for
  its models, with the key that was typed or the one that is kept.
- **It is stored once the address has taken it**, that is, has answered with its
  models. A key that was refused isn't stored.
- **It goes only to the address it was typed for.** Changing the address clears
  the field, also through the quick buttons for local servers, and no redirect
  is followed. An address without https is taken only on this computer or the
  local network, as on the Mac.
- **What a server says is shown without the key**, since some repeat it in
  their error.
- **The bar gets the key over its own socket**, not in its environment, and
  the window drops its token from its environment before it starts a tool.
- **A locked keyring asks when the bar opens**, once: the user has just asked for
  something. Dismissed, the bar says so for requests that need the AI, and
  Connect on the page Talk asks again. Reading the state never asks.
- **Lists are fetched when the user presses for them**, or opens the provider
  in use, and when they pick a tool. OpenCode takes a moment to list its models,
  so its button says so. Codex takes 50 ms, and a list that only came when the
  window got the focus could slip under the pointer before the click did.
- **An agent sees that there is a key field and nothing in it.** Its text isn't
  in `look`, and GTK doesn't copy out of it. Pictures black it out unless the
  user turned that off, and then show dots; on GNOME there are none of Otto's
  own windows, since the extension doesn't give them. Afterwards the
  key was in no file, log, journal, environment or command line.[^window]

# The question card

[Asking first](/design/journal-and-policy.md) works as on the Mac, and asks at
the same places. The card is a window of the marker app, which runs all the
time and which accessibility can't see.

- **Only a click says yes.** The answers are no buttons to GTK, nothing in the card
  can have the focus, and clicks count for nothing in its first 0.5 s, since the
  user may be about to click what was there. The focus goes back to the window that
  had it, as for the markers. Letters, Return and Space typed while the card came up
  all went to the app, on each of the three desktops.[^card]
- **No agent can answer it.** Real and background clicks, long presses and drags at
  its place are refused, since the card is a window of Otto's own, and so are the
  helper's methods for it to any process but the one it started for the markers,
  even with that one's token.[^card] A real click of an agent's that was found to be
  clear is only sent within 0.25 s of that, half the time the card is deaf, so none
  can land on a card that came up in between.
- **It is shown clear until it is in place**, then looked for among the compositor's
  windows. If it isn't there, or goes away, or its app ends, the step is refused with
  the reason; the next question starts the app again. Without `otto-tower` nothing the
  rules name is done.
- **It takes clicks only where it can be seen.** An input region counts from the next
  frame, so one is asked for; without it the card took no clicks at all on GNOME.
- **One question at a time**, 60 s from when it can be seen. Stopping agents says no to
  all of them. The bar closing, or needing the user, says no to those of the user's own
  request.
- **It comes below the bar**, 12 points under it, on the monitor of the window in
  front. A window in full screen is taken out of it for the question and put back.
- **A yes that took more than 0.3 s has the step done from the start again**: its element
  is found anew and has to be the same step, or it is refused as changed. Neither the
  turn for real input nor the user's focus is held while the card waits.
- **The settings are on the page Rules** of the app's window: what is asked about, the dry
  run and hidden passwords. Only the panel and the window can change them, and agents
  can't press anything in either. Both say so while a dry run is on.
- What Otto can't prevent: on Sway a floating window the user raises can cover the
  card, which then goes unanswered, and a program with a virtual pointer of its own
  can click it, as it can click everything.

# The shortcut

The GlobalShortcuts portal, which the stop shortcut uses, says when a shortcut
is pressed and when it is let go,[^portal] so holding it to speak works as on
the Mac. The user picks the keys in the desktop's own dialog; Ctrl+Alt+Space is
what Otto suggests, since Ctrl+Space completes code in many editors.

- **One session binds all of Otto's shortcuts**, made anew when one is added or
  dropped. GNOME keeps only what the last session bound, so binding one alone
  loses the other, and asks again for it. KDE asks when a shortcut is new to the
  app and not otherwise, also after a restart; but a session that is closed
  takes its keys from a later one that has them too. So the old one is closed
  first and the last one bound after it. Neither desktop asked again after a
  restart of the helper.[^binds]
- **A shortcut that is left out is forgotten**, with its keys, also when none is
  left to bind. So letting go of one and binding it again brings the desktop's
  dialog back, where other keys can be picked.[^keys]
- **GNOME says “pressed” again and again while the keys are held**, about 0.5 s
  after the first and then every 30 ms. All but the first count for nothing
  until the shortcut is let go.[^held]
- **GNOME never says “let go” when Ctrl or Alt goes up before the last key**; it
  only stops saying “pressed”. The bar went on listening and the next hold was
  taken for typing. From version 10 of the extension Otto looks at the modifiers
  every 50 ms while the shortcut is held and ends the hold once they are up.
- **KDE says each once**, and the time between them was right to 1 ms. The bug
  with shortcuts that are held[^kdehold] didn't show, with KWin 6.6.7.[^held]
- **Sway has no such portal**; there it is a binding in its configuration that
  runs `otto ask` without a request, which opens the bar. It is refused to
  agents. The panel has a button for it too, on every desktop.

What Otto says of a shortcut's keys is what the desktop has, never what was
suggested. A shortcut can be bound and have no keys, and can have keys that go to
another app:[^keys]

| | GNOME Shell 50.1 | KDE Plasma 6.6.7 |
|---|---|---|
| Keys, as the portal tells them | “Press `<Control><Alt>space`”, in the user's language | “Ctrl+Alt+Space” |
| A shortcut without keys | Left out of the list | In the list, with an empty description |
| The dialog when another app has the keys | Offers them and says nothing, unless they are typed in there | Shows a warning sign beside them |
| Accepted all the same | Both apps keep them stored, the first one gets the presses, and the portal tells both that they have them | The first answer says that Otto has them; from the next session on it has none |
| Keys changed in the settings | `ShortcutsChanged`, at once | The same |
| Where the user finds Otto's keys | Settings, under Apps, Otto, Global Shortcuts, when Otto is installed from a package or with `install.sh`; nowhere with the hidden entry `grant` writes, since Settings lists only apps that menus show | System Settings, under Shortcuts |

- **The answer of the last session counts**, not that of the one that asked,
  which is what makes KDE's right. An entry changed with `dconf` alone is told by
  nobody, so Otto shows it once the helper starts again.
- **On GNOME Otto looks up who else has the keys**, in the settings where GNOME
  stores every app's shortcuts. Entries of apps that were removed stay there and
  hold nothing, so only installed apps count. Whether the app runs, and so has
  the keys now, can't be told: the portal doesn't say whose sessions there are.
  So the words are that the bar *may* not open.
- **It is read with the permissions**, every 30 s and for `doctor`, and at most
  every 10 s while the panel is open. The panel shows what was read last, and
  opening the bar waits for none of it.
- **The way out on GNOME that always works is to be asked again**, by turning
  the bar off and on, or with `otto permissions grant` for the stop shortcut.
  Keys can be changed in Settings too, but only for an app that menus show. A
  change there was told at once: the new keys worked, the old ones didn't, Otto
  showed the new ones, and so it stayed after a restart of the helper.
  Being asked again starts with letting go of the keys, so an agent that runs
  `grant` is refused while the stop shortcut has any.
- **At the start both shortcuts are tried five times over** before the stop
  shortcut is bound alone, since that makes the desktop forget the bar's keys, and
  then only when the desktop turned both down. A portal that was frozen for half
  a minute lost the bar's keys before that. After a loss it is never bound
  alone: Otto goes on trying both.
- **A stop shortcut that may not work counts as missing**, so that `doctor`, the
  icon and the panel say so. The buttons that stop agents name its keys only
  when nothing is wrong with them.

## When the desktop lets go of them

A binding lives in the portal, in the desktop's own part of it, and in what holds
the keys. When any of them starts again the binding is gone, and nobody tells the
app: its session goes on looking whole and no press arrives.[^gone]

| What starts again | GNOME | KDE |
|---|---|---|
| `xdg-desktop-portal` | Gone | Gone |
| The desktop's part of the portal | Gone | Gone |
| The shell, or KWin | Gone: its part of the portal ends with it | Gone |

- **Otto watches the names on the bus**: the portal, the desktop's part of it,
  and `org.gnome.Shell` or `org.kde.kglobalaccel`, which hold the keys. The last
  one is needed on KDE, whose part of the portal can be back before KWin is.
  `ShortcutStanding` decides from them when the shortcuts are lost and when to
  try, apart from D-Bus, and `Session.Closed` counts too.
- **It binds again with the icon's patience**: after 300 ms, then after 0.5, 1, 2
  and 4 s more, and afresh when one of the names arrives, with the check of the
  permissions every 30 s, and when `doctor` asks. Neither desktop asked the user
  again. If one does and the user says no, Otto doesn't ask again until it
  restarts.
- **The portal gets 5 s to come back by itself**, since a call from Otto starts
  it.
- **Without a desktop nothing of Otto's calls the portal.** `DesktopPresence` is
  the one rule: a desktop is there when its display takes a connection (after a
  crash the socket's file stays and refuses) and, on GNOME and KDE, when
  `org.gnome.Shell` or `org.kde.KWin` is on the bus. What can't be told counts as
  there. The shortcuts, the check of the permissions, `doctor` and the Talk page
  ask it first. The bar's app isn't started either: GTK calls the portal's
  `Registry` as an app starts, before it finds that there is no display. The
  helper looks each second instead, and starts the bar when a desktop is there.
- **The display's name can be wrong**, so Otto doesn't depend on it. A desktop
  that runs in a window announces its own display to systemd and D-Bus and
  leaves the name there when it ends; a helper started later has it, and so has
  systemd's environment, where `SessionEnvironment` looks for a better one. When
  neither names a display that answers, `DisplaySearch` looks at the sockets
  `wayland-<number>` in the runtime folder. The one that the owner of
  `org.gnome.Shell` or `org.kde.KWin` listens on is the user's, or the one of its
  parent process, since KWin's wrapper opens the socket for KWin. Only where
  neither name is on the bus is the single display that answers taken. Otherwise
  Otto doesn't guess, and `doctor` names what it was given and what answers. A
  display that answers is never replaced, also when it is the wrong one. A wrong
  `XDG_CURRENT_DESKTOP` is put right with it, and a `SWAYSOCK` that is dead goes.
- **A portal started between two sessions keeps the next one without
  shortcuts**, for every app. systemd refuses GNOME's part then
  (`Requisite=graphical-session.target`) but not the portal, which notes once, as it
  starts, which parts answer. GNOME's part, when it can start and finds no Shell,
  serves settings only for as long as it runs. The bar, started again 0.3 s after
  a logout, did the first: neither shortcut worked in the next session in three
  tries of three.[^login] When some other program started such a portal, `doctor`
  names the way out, `systemctl --user restart xdg-desktop-portal`. Otto doesn't
  end it: other apps use it too.
- **GNOME's part of the portal keeps the sessions of a portal that is gone**, with
  their keys. A new session is then bound, listed with its keys, and gets no
  press, also once the old one is closed. So Otto closes its old session there
  itself, before it binds the new one.
- **The next helper closes those of the last one.** When the portal and the
  helper end together, nobody closes the session, and the shortcuts would stay
  dead, also after more restarts of the helper, while `doctor` says ✓. So the
  handles are in a file in the state folder from before a session binds until it
  has ended for certain (`ShortcutSessions`). Only handles of the form the portal
  gives Otto's own count, so the file can't have Otto close anything else. The
  release and dev builds share the folder, not the file: its name begins with the
  app ID. KDE needs none of this; its part gives a new session the keys.
- **A desktop that doesn't answer in 5 s isn't one without shortcuts.** `doctor`
  then says that it isn't answering yet, and Otto goes on trying. The Talk page
  has the same words, which weren't seen in use: a window of GTK's waits for
  the portal itself as it opens.
- **A key that is held as they go closes the bar**, which stops listening and
  drops what it heard, since the user may not have finished. On GNOME, which
  repeats “pressed”, the bar opens again if the keys are still down once the
  shortcuts are back, and stops listening when they come up.
- **Until they are back nothing names the keys**: `doctor` counts the stop shortcut
  as missing and says that the desktop let go of it, the window's Talk page says
  so of the bar's, and the buttons that stop agents, which work all the while,
  show no keys.
- **Only one binding is made at the start.** When something asked about the stop
  shortcut while the helper was starting, as `doctor` does when it starts it, two
  connections were made, and Otto listened to the one without the keys.
- **On Sway a new session has the keys at once**, from its configuration. A press
  makes the helper move on to that session then and there, not only at its next
  look, up to 30 s later.

# How fast it is

From the shortcut's command to a bar that has the keyboard, and what the step
that brings another window to the front took in “switch to Calculator”.[^bar]

| Desktop | First time | After that | While an agent types | To the front |
|---|---|---|---|---|
| Sway | 360 ms | 30 ms | 80 ms | 380 ms |
| KWin 6.6.7 | 350 ms | 35 ms | 85 ms | 480 ms |
| GNOME Shell 50.1 | 360 ms | 30 ms | 80 ms | 400 ms |

The first time is GTK making its first window. A bar whose process was killed
while it was open is started again at once, and its next opening took about
200 ms. While an agent types, the gate gives the compositor 50 ms to hand over
the last keys.

**A request of the user's waits for 0.2 s without input, not 1.5 s,** before it
takes the focus to another window. Their last key was the Return that asked for
it, so the wait is only for that to be over; an agent's step still waits for the
user to pause. With the long wait the same step took 1.7 s.

# Speech

Linux has nothing of its own, so **Otto uses sherpa-onnx 2.0.4 with Parakeet
Ultra**, as [on the Mac](/design/talk.md#the-speech-model-on-the-mac), which runs
on the computer. It replaced NVIDIA's Nemotron, which gave words as sound came
but got fewer right; there is no second engine to switch to. The others that were
timed are in [speech engines on Linux](/research/speech-engines-on-linux.md).

- **It hears a phrase as a whole**, so `PhraseEngine` keeps the sound of the phrase
  and runs the model over all of it for every 0.2 s of new sound, and once more at
  the end unless nothing has come since. Sound that piled up is taken in one go,
  so a slow computer runs it less often.
- **It gets only sound with a voice in it**, since it makes up words for silence and
  noise: from 0.5 s before a voice to 0.3 s after it. Longer breaks are left out,
  and nothing runs in them. `VoiceFinder` tells a voice as `SoundGate` does, 8 dB
  above the room in 3 of 10 pieces, but may look 1 s ahead. So a room it doesn't
  know yet is judged by the next quiet moment and not by a guess, which finds
  speech at 3% volume and lets steady noise of any loudness pass by. It takes a room
  to be -72 dB at the quietest. The gate takes -58, so it lets through only what is
  above -50 dB, which nearly half of the short requests at 3% volume aren't.
- **What that costs and gains**: of 1,634 requests understood without it, in 12 sets
  from quiet to noisy, 1,631 are with it; 46 changed for the worse and 43 for the
  better, one was taken for no speech. None of 52 made noises, among them hum,
  hiss, clicks of keys and noise that begins or swells, gave a word.[^phrases]
- **Long speech is settled piece by piece**, since the model gets slower and worse
  with length: after 15 s at the next pause, and after 25 s at the quietest place of
  the last 5 s. 45 s of 22 requests in a row came out whole, with the last words
  0.2 s after the sound.[^phrases]

- **The engine runs in a process of its own**, which is `otto-tower` started by
  the bar. A fault in it ends that process and not the bar. It gets sound and
  names on its input and writes the words heard so far, a line each time. It
  loads the model at once, in 0.7 s, keeps the sound that comes meanwhile, and ends
  after 3 minutes unused, since it holds up to 1.2 GB.
- **The library is loaded with `dlopen` there and nowhere else**, onnxruntime
  first and by its path, so nothing is linked at build time. `CSpeech` declares
  the structures of exactly version 2.0.4, and refuses any other before it
  hands one over: they have changed between versions.
- **What it may hear** are seven beginnings of Otto's own commands, the app in
  front, the running ones, what can be pressed in the window in front, and the
  other apps, 50 at most. The commands are only ones that do no harm when they
  are heard by mistake, since
  [some are](/research/speech-engines-on-linux.md) and parts are done while they
  are said. The labels can
  be private: the helper reads them only when the user speaks and only in apps
  the rules let agents see, they go to that process alone, and its output and
  errors go nowhere, since the engine prints names it can't spell. Listening
  doesn't wait for them; they count from the next run on.
- **Names are written for the engine first** (`NameSpelling`). It takes none at all
  when one has a letter it can't spell, so such a name is left out; `/` separates
  names; and a word that begins with `:` ends the process, so such signs go. Their
  weight is 2.2: at 3, twice as many names came up that nobody had said.
- **A name that finds nothing is waited for** as on the Mac, so “click on” waits
  for “Shirin”; with its label in the window, “Sheeran” presses it too.
- **Speaking is off until the user turns it on**, and is only offered on the two
  processors there is an engine for.

## The microphone

`pw-record`, or `parec` where that is missing, so nothing more is linked. It is
on only while the keys are held, and is started beside the bar, not before it.
Measured with PipeWire 1.6.2:[^speech]

- **It writes in pieces of 4,096 bytes, 128 ms of sound,** unless it is run
  through `stdbuf -o0`; then the first sound comes after 8 ms. `parec` needs
  28 ms and nothing of the kind.
- **Without a microphone it records what the computer plays**, and so it does
  when the picked one is unplugged. `node.dont-fallback` and
  `node.dont-reconnect` make it end instead. With no input at all,
  WirePlumber's default source is an output, so inputs are told by their class.
- `setpriv --pdeathsig TERM` ends it with the bar, whatever becomes of that.
- **No sound is not silence.** With no sound the engine isn't waited for, and
  the bar says which microphone gave none. It says the same when there was
  nothing but zeros and no words came.

## A Bluetooth headset

While a headset plays music its microphone is off. WirePlumber shows a source
for it all the same, which gives zeros (`bluez5.loopback`). Once something
records from that, it waits 0.5 s, turns the microphone on, and turns it off
again 2 s after the recording ends;[^autoswitch] the connection takes a second
or so more. What is said before is lost, and
[a lost beginning is what makes words wrong](/research/speech-engines-on-linux.md).

- **The bar says when to speak.** `TalkModel.sound` says whether the microphone
  gives sound yet, beside the phase, so an open question can wait for it too:
  “Getting your headset ready…” until then, and “Speak now” after. What is
  recorded meanwhile goes to the engine all the same.
- **Only that source is waited for**, told by its property when the inputs are
  read, before anything records. Every other microphone counts as on from the
  start, so nothing flashes up, and nothing got slower.
- **It is on with the first sample that isn't zero.** Some headsets may give
  zeros while nobody speaks, so Otto also asks
  `pw-dump` every 0.25 s whether the headset's own microphone runs, a source of
  the class `Audio/Source/Internal` with the same `device.id`, and takes the
  silence for the headset's own once that has run for 1.5 s. Running alone is
  not enough, since the connection may still be on its way.
- **After 6 s without it** the bar gives up and names the headset.
- **Keys let go before it was on** are neither an empty request nor silence: the
  bar says that it was too early, and an open question stays open. That the
  keys have to be held is said on Linux only, in `SpeechTexts.tooEarly`.
- **Any other microphone that gives nothing for 0.75 s** is said to be being
  turned on.
- **The headset's own microphone isn't listed** where a microphone is picked.
  While it is on it would be there as a second one, and gone right after.
- **Not told apart**: a headset behind a filter of the user's, such as one that
  removes noise, and one read through `parec`. Those are listened to as before.
- **The microphone isn't kept on, and no setting of the desktop's is changed.**
  Both would make it faster, and worsen what the headset plays meanwhile.

With the stand-in on 1.5 s after it was asked for, a user who spoke when the bar
said “Listening…” was heard in 0 of 8 requests before, and one who speaks at
“Speak now” in 8 of 8.[^headset] The bar said so 0.05 to 0.1 s after the first
sound.

## Holding the keys

The bar comes first, then the microphone; after 0.25 s the press counts as
speaking, and the sound from the start counts too. An agent's keys never turn
the microphone on: the helper knows which it sent in the last half second.

- **Sway says nothing of the release** when another key was pressed meanwhile,
  so while it has the keyboard the bar watches whether Control or Alt is down,
  and after 2 minutes it stops listening in any case. It needs two lines in
  Sway's settings, for the press and for the release.
- **GNOME keeps Ctrl+Alt+Esc for itself**, so Esc doesn't close the bar while
  the keys are held there.
- **On the practice page of the setup** the keys go to the page, which waits for
  them at the helper as the bar does. Before the desktop has given Otto the
  shortcut, the window takes them itself, as long as it has the keyboard.

## Speaking while the AI works

Holding the keys while a request is being done has the bar listen where it is.
It isn't opened again, so the user's window keeps the keyboard and real input
isn't kept out. The bar tells the helper when a request begins and when nothing is
being done any more (`working`, `rests`), and the helper decides by that.

- **Steps go on during 25 s of speech without a pause**, on Sway, KWin and
  GNOME: about one every 0.6 s with a stand-in for the AI that takes that long for
  each, with the keys held from the start, held on top of a request, and while the bar always
  listens. The AI got the sentences with its next message.[^talks]
- **Only a step with real keys or the mouse waits for the keys to come up**, on
  KWin and GNOME, where the held modifiers would get into it, and the bar says
  so. On Sway it doesn't have to.[^talks]
- **The first press still gives the bar the keyboard**, for typing. The user's window gets
  it back when the first sentence begins to be done, also with the keys still down.
- **A short press gives the bar the keyboard**, so that Escape or the next press can
  stop what is being done. Until then real keys are kept out and other steps go on.
- **The bar goes, or takes the keyboard to have something put right, only once
  the user has finished speaking**, their last words included.
- **Within 0.5 s of a real key of the AI's a press does nothing** while it
  works. An agent must not turn on the microphone by pressing the shortcut, and the
  check counts every key an agent sends, not only the shortcut's. The user has
  to press again. Not solved.
- **After a long talk the AI gets all of it once more**, marked as heard better, when the
  engine writes an earlier word otherwise in the end, which it did in all
  nine talks of 25 s. They were short sentences joined, so ordinary talk may differ.[^talks]

## Always listening

What it does is in [talking to Otto](/design/talk.md#always-listening). A press
starts and ends it, and `AlwaysListener` in the bar's process owns the pause.

- **How loud it is decides, against the room** (`SoundGate`). The room is the
  quietest moment of the last 5 s, and speech is 8 dB above it, in at least 3
  of the last 10 pieces of 20 ms. 0.8 s without that is a pause. With a room
  that is never quiet, 1.8 s without a change in the words is.
- **The engine works only between those.** It gets the 0.5 s from before the first
  loud moment too. In silence it used no processor time in 30 s, the bar 0.7%
  of a core and the recorder 0.1%.[^always] The check itself takes 0.04 s for
  10 minutes of sound in a release build. The engine's process doesn't end
  after 3 minutes while the bar listens. What this gate lets through, the engine
  looks at again with a finer measure.
- **40 of 40 requests were told apart** in quiet, with white noise 20 and 12 dB
  below the voice and with pink noise 12 and 7 dB below it. With white noise at
  7 dB it missed 2. Clicks of a keyboard in a silent room began 17 needless
  pieces, which the engine hears nothing in.[^gate]
- **What is missed in noise the engine misses**, not the check: with a fan 12 dB
  below the voice 8 of 10 requests were done, and both others were “save”, for
  which the engine gives nothing when it is handed the same sound alone.[^always]
- **Ten requests in a row**, with 1 to 6 s between them, were done once each and in
  order on Sway and GNOME. On KDE it was 9: the engine heard “select all” as
  something else, which it also did with the keys held, 3 times of 3. How much
  sound it gets from before the speech, 0.05 to 0.4 s, makes no difference:
  about one short command in seven is misheard, most by its first
  consonant.[^always]
- **Escape is taken from the desktop while Otto listens, and no other key.** The
  Mac watches it; no Wayland desktop lets an app do that, so the app in front
  doesn't get that press. GNOME's extension grabs it, a script of KWin's
  registers it, and Sway gets a binding for its mode `default`. All three are given back when
  listening ends, and also when the helper is killed while it listens, which was
  tried on each. While Otto itself presses Escape for a request, the key is let
  through.
- **Escape stays taken after it has stopped the work**, so the next press stops
  the listening, and only the one after that reaches the app.[^loops] The helper
  also drops what waits for the user to let go of keys, or that step would
  still run.
- **The bar never gets the keyboard**: 540 letters typed without a break while it
  opened, did three requests, showed a card and closed, and 1,332 while it was
  opened and closed 12 times, all reached the app, on each desktop.[^always]
  KWin gives a new window the keyboard for some milliseconds, and KWin and GNOME
  give it the bar when the app in front closes; the script and the extension
  give it to the user's next window.
- **An extension of GNOME's before version 9 does neither**, which is what runs
  after an update until the next login. The shortcut stops the listening then,
  and is what the bar names. `otto doctor` and the page Talk ask to log out and
  in. With version 8 windows are still listed, moved, minimized and pictured.
- **A microphone that goes away ends it.** Another one isn't taken in its place,
  since the user may not know that it hears them.
- **The practice page of the setup is held either way**, and says so: always
  listening is for real apps.
- **15 minutes of it**, with a request every half minute, did 30 of 30 and left
  memory, open files and processes as they were. The engine needed 63 s of
  processor time for all of it.[^always]

- **What the user says to type goes through the keyboard where a field takes no
  text through accessibility**, as those of web pages in Chrome do. An agent is
  refused there and told of `type real`, since it may work in the background; the
  user is in that window and has asked for it.
- **What needs the mouse or keyboard waits while the shortcut is held** on GNOME
  and KDE, and scrolls find another way; see
  [Actions](/design/actions.md#keys-the-user-holds-on-linux). The bar's words for
  it come from the helper (`awaitsKeys` in what the bar is told), not from the
  shared model.

## The card for longer answers

It is in the bar's window, under the pill, so what keeps agents off the bar keeps
them off the card. It never takes the keyboard by itself, since an answer may come
while the user types elsewhere: the shortcut opens the bar above it with the
keyboard, and Tab goes on to the card. A click on it gives the keyboard back to
the app. An agent can't click or point at what the card covers, and is told so.

## Getting the files

The helper fetches two archives from the project's releases on GitHub, 480 MB,
and unpacks 680 MB to `otto/speech` in the user's data folder.

- **The page and the setup say first** what is fetched, from where, how large it
  is, what it uses and whose work it is. CC BY 4.0 asks for the credit and has
  nothing to agree to.
- **Files of an earlier model aren't used.** The mark beside them says which
  archives they are from. Speaking stays on, the shortcut opens the bar for typing
  and says what is missing or still coming, and the page has the button for it.
  Nothing is fetched by itself. The old files go once the new ones are whole, or
  when the user removes them.
- **The project replaces archives under the same name.** An answer of another size is
  refused before it is fetched, and that or another checksum says to try a newer
  Otto, since trying again wouldn't help.
- **Addresses, sizes and checksums are in the helper.** Nothing opens a file
  before its size and SHA-256 are right, and every address has to be https,
  those it is sent on to as well. A download goes on where it broke off;
  cancelling removes what came.
- **Only named files leave an archive**, under Otto's own names, so no name in
  it can lead elsewhere, and a link in the place of one is refused. `bzip2` and
  `sha256sum` do the work; unpacking takes about 25 s.
- **Whole or not at all**: they are unpacked beside their place and moved there,
  with a mark of which archives they are from. Removing takes away the three
  folders Otto makes, never through a link, and turns speaking off.
- **Links are buttons**, since a label with a link in it can
  [end the app](/research/implementation-notes.md) in GTK 4.22.

## How fast and how well

Through the whole chain, from a virtual microphone to what the bar makes of it,
with the engine loaded, measured with the model before Parakeet Ultra:[^speech]

| | Middle | Range |
|---|---|---|
| From the keys to the bar | 15 ms | 5 to 25 ms |
| From the first sound to the first words | 1.0 s | 0.85 to 1.5 s |
| From letting go to the last words and what comes of them | 0.19 s | 0.13 to 0.3 s |

The three desktops don't differ. Of 96 requests, a third each clean, fast and
with noise, 81 were understood; 8 of the 15 others named an app that wasn't on
the computer, so the engine wasn't told its name. “Open calculator and type seven times eight”
begins to open the calculator a second before the keys are let go.

The speech process alone, fed at the speed of speech, now gives the first words 0.6 to
1 s after the sound begins and the last ones 40 to 70 ms after it ends.[^phrases]

# Order

1. The bar for typing, with the shortcut, the front app and the thinkers.
2. The question card, dry run and hidden passwords: the rules hold for
   everyone or for no one. Built.
3. The window: home, agents, talk, rules, journal and settings.
4. Speech, and the setup that begins with it. Built.
5. Pointing something out, through what draws the window markers: a ring and
   a note, in one more window of that app
   ([Control Tower](/design/ui-control-tower.md#linux)). Built. The bar's AI
   needs no word of its own for it, since `point` is in the help it is given.

[^portal]: The GlobalShortcuts portal
[^kdehold]: KDE bug on shortcuts that are held down
[^gone]: The shortcuts, after a restart of what holds them
[^held]: The shortcut, pressed and held
[^loop]: The main actor in GLib's loop
[^binds]: Two shortcuts of one app
[^bar]: The bar, tried and timed
[^window]: The providers, tried
[^speech]: Speaking, tried and timed
[^headset]: The stand-in for a headset
[^autoswitch]: WirePlumber 0.5.13, how a headset's microphone is turned on
[^always]: Always listening, tried
[^loops]: Speaking and Escape while the AI works, tried
[^talks]: Long talk and presses while the AI works, tried
[^gate]: The level check, measured
[^phrases]: Whole phrases, measured
[^claude]: How Claude Code is installed
[^card]: The question card, tried
[^keys]: Whose keys they are
[^robbed]: Where the letters went
