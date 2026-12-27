---
type: Design
title: Talking to Otto on Linux
description: How the Mac's talk bar, speech, question card and window come to Linux, and in what order.
tags: [design, linux, voice, talk]
status: draft
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-27T06:55:00Z }
stale_after: 2027-06-27T00:00:00Z
sources:
  - id: portal
    resource: https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html
    title: The GlobalShortcuts portal
  - id: kdehold
    resource: https://bugs.kde.org/show_bug.cgi?id=484525
    title: KDE bug on shortcuts that are held down
  - id: sherpa
    resource: https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4
    title: sherpa-onnx 2.0.4, with the size and checksum of each archive
  - id: hotwords
    resource: https://k2-fsa.github.io/sherpa/onnx/hotwords/index.html
    title: Names to listen for in sherpa-onnx
  - id: fast
    resource: https://huggingface.co/nvidia/stt_en_fastconformer_hybrid_large_streaming_multi
    title: NVIDIA's streaming FastConformer for English
  - id: nemotron
    resource: https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b
    title: NVIDIA's Nemotron speech model for English
  - id: zip
    resource: https://huggingface.co/desh2608/icefall-asr-librispeech-pruned-transducer-stateless7-streaming-small
    title: The small streaming Zipformer
  - id: kroko
    resource: https://huggingface.co/Banafo/Kroko-ASR
    title: Kroko's models
  - id: vosk
    resource: https://github.com/alphacep/vosk-api
    title: Vosk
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
  - id: claude
    resource: https://code.claude.com/docs/en/setup
    title: How Claude Code is installed
---

The behaviour is the Mac's, as [talking to Otto](/design/talk.md) has it: one
way of working, parts done while they are said, and the thinker for the rest.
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
  in use. OpenCode takes a moment to list its models, so its button says so.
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
| Where the user finds Otto's keys | Nowhere: Settings lists only apps that menus show, and Otto's desktop entry is hidden | System Settings, under Shortcuts |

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
- **The way out on GNOME is to be asked again**, by turning the bar off and on,
  or with `otto permissions grant` for the stop shortcut, since GNOME's own
  words, that keys can be changed in Settings, aren't true for a hidden app.
  Being asked again starts with letting go of the keys, so an agent that runs
  `grant` is refused while the stop shortcut has any.
- **At the start both shortcuts are bound twice over** before the stop shortcut
  is bound alone, since that makes the desktop forget the bar's keys.
- **A stop shortcut that may not work counts as missing**, so that `doctor`, the
  icon and the panel say so. The buttons that stop agents name its keys only
  when nothing is wrong with them.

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

Linux has nothing of its own. It has to run on the computer, give words while
they are said, and say them within a second.

**The first to try is sherpa-onnx** with NVIDIA's small streaming model for
English. Not settled until it is timed: the last column says what stands
against the others today.

| Engine and model | To download | Licence of the model | Words wrong[^wer] | Against it |
|---|---|---|---|---|
| sherpa-onnx 2.0.4, FastConformer, 80 ms | 10 + 98 MB | CC BY 4.0[^fast] | 6.4% | |
| the same, 480 ms | 10 + 101 MB | CC BY 4.0[^fast] | 5.7% | Words come later |
| the same, Nemotron 0.6B, 160 ms | 10 + 442 MB | NVIDIA Open Model[^nemotron] | 7.7%, on harder recordings | Its size; no speed for a processor is published |
| the same, Zipformer 20M | 10 + 122 MB | Apache 2.0[^zip] | 9.8% | Capitals only, no checksum |
| the same, Kroko | 10 + 55 MB | Unclear: CC BY-SA, or one that is paid for[^kroko] | not published | Its licence |
| Vosk, small model | 7 + 40 MB | Apache 2.0[^vosk] | 9.9%, on easier recordings | The last library for Linux is of 2022; no checksums |
| whisper.cpp | | | | No words while speaking, only by running it over and over |

sherpa-onnx is Apache 2.0, has builds for both processors, and its archives
have checksums.[^sherpa] It can be given names to listen for, only with the
slower of its two ways of decoding (`modified_beam_search`).[^hotwords]

- **The engine runs in a process of its own**, started by the bar. A fault in it
  ends that process and not the bar, and its memory goes when it ends. It gets
  sound on its input and writes the words heard so far, a line each time.
- **The microphone is `pw-record`, or `parec` where that is missing.** They come
  with PipeWire and PulseAudio, so nothing more is linked, and they follow the
  desktop's choice of microphone. It is on only while the keys are held, and is
  started beside the bar, not before it. Sound that comes while the model
  loads is kept.
- **No sound is not silence.** With no sound the engine isn't waited for, and
  the bar says which microphone gave none.
- **Nothing is downloaded until the user says so**, under a line that says what,
  from where and how large. Each file's checksum is in Otto and is checked before
  the file is opened. They are kept in Otto's data folder, and turning speaking
  off offers to remove them.
- **Otto's packages stay as small as they are**, and without speaking nothing of
  this is on the computer.

# Order

1. The bar for typing, with the shortcut, the front app and the thinkers.
2. The question card, dry run and hidden passwords: the rules hold for
   everyone or for no one. Built.
3. The window: home, agents, talk, rules, journal and settings.
4. Speech, and the setup that begins with it.
5. Pointing something out, through what draws the window markers.

[^portal]: The GlobalShortcuts portal
[^kdehold]: KDE bug on shortcuts that are held down
[^sherpa]: sherpa-onnx 2.0.4
[^hotwords]: Names to listen for in sherpa-onnx
[^fast]: NVIDIA's streaming FastConformer
[^nemotron]: NVIDIA's Nemotron speech model
[^zip]: The small streaming Zipformer
[^kroko]: Kroko's models
[^wer]: As each publisher gives it, on recordings that differ: LibriSpeech test-other for FastConformer and Zipformer, the average of several sets for Nemotron, LibriSpeech test-clean for Vosk.
[^vosk]: Vosk
[^held]: The shortcut, pressed and held
[^loop]: The main actor in GLib's loop
[^binds]: Two shortcuts of one app
[^bar]: The bar, tried and timed
[^window]: The providers, tried
[^claude]: How Claude Code is installed
[^card]: The question card, tried
[^keys]: Whose keys they are
[^robbed]: Where the letters went
