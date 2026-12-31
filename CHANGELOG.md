# Changelog

## 3.1.0

**Otto works for you now, not only for your agents.** Hold ⌃Space on the Mac or Ctrl+Alt+Space on Linux, say what you want, and
it's done in the app in front. What your agents use works as in 3.0. Update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness
open -a Otto
```

If you have a beta, use `otto-harness@rc` in the second line. If Homebrew says the tap isn't trusted, run `brew trust
therogue76/tap` first. On Linux, install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. To talk to Otto, open it and press **Set up** beside **Talk to Otto**.

### Talk to Otto

- **A bar to talk or type to**, in any app, on the Mac and on GNOME, KDE Plasma and Sway. Your voice becomes text on your
  computer and never leaves it. That needs a download once, about 630 MB on the Mac and 480 MB on Linux, and Apple silicon on
  the Mac.
- **It works while you talk.** “Open Safari, go to YouTube, and find a cat video” starts at “open Safari”. Speak again while
  it's at work to correct it or to add something. Escape stops it.
- **Otto does simple things by itself**, such as scrolling, tabs and opening apps. The rest is worked out by the AI you pick:
  Claude Code, Codex or OpenCode as you are signed in, a company's model with your key, or a model on your computer. It starts as none.
- **It remembers what you did.** “Make that eleven” changes what was just written, and “open the second one” goes on from a search.
  The history is gone when Otto quits.
- **Always listening**, if you turn it on: press the shortcut once and say one thing after another. All you say then goes to
  your AI.
- **Ask about what you see.** Your AI can read the page or look at the window, answers on a card, and can put a ring around the
  button you're looking for.
- **`otto ask`** does a request in plain words from the terminal, with no AI: `otto ask -a Safari scroll down`.

[Asking in plain words](https://github.com/TheRogue76/otto-harness/blob/v3.1.0/docs/ask.md) is the guide, and [How talking to
Otto works](https://github.com/TheRogue76/otto-harness/blob/v3.1.0/docs/how-talking-works.md) shows what a request goes through.

### You decide what it may do

- **A window for Otto**, with its agents, rules, journal and settings. On Linux it's in your app menu too.
- **Ask me before**: have Otto ask you before a step that sends, deletes, pays or signs in, or before every step. Off until
  you turn it on.
- **Dry run**: `otto do --dry-run`, or a switch under **Rules**, says what would be done and does nothing.
- **Passwords are blacked out in pictures.**
- **Agents can't operate Otto's own windows.**

### For agents

- **`point "Export" "It's this button"`** shows the user where something is.
- **`scroll down` needs no element**, and `tab next` and `tab previous` go through a browser's tabs.
- **Long scrolls take under a second.** 100,000 points took 9.

### Better on Linux

- **Otto works in Qt apps whose windows it didn't see**, such as Telegram, also as a snap, and in the Chrome you already have open.
- **Scrolls go as far as they say**, in GTK, Qt, Chrome, Electron and Firefox.
- **`type` works in web pages, and `go` in Chrome on GNOME and KDE.**
- **The shortcuts and the tray icon come back by themselves** when the desktop restarts them.

### Good to know

- Otto understands English only.
- It asks nothing before it acts unless you turn on **Ask me before**.
- While it's always listening, it may act on something you say to somebody else that sounds like a request, such as “let's go
  back”.
- Codex needs version 0.179.0 or newer, and hasn't been tried with a real account yet. Tell us how it goes.
- On Linux, if you press the keys within half a second of your AI typing something, the bar opens without listening. Press
  them again.

## 3.1.0-beta.4

The last beta before 3.1.0, if nothing serious turns up. Update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
open -a Otto
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. What 3.1 brings is in [the notes of the first
beta](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-beta.1).

- **On Linux, Otto works in Qt apps installed as a snap**, such as Telegram. A snap keeps them from telling Otto of their window, so
  everything there ended with “has no windows open”. Scrolling, typing, keys, clicks at a point and pictures work now; what is
  in the window can only be listed when Otto started the app.
- **On Linux, “at the end already” is only said at the end.** Pages with bars that stay in place could get it in their middle.
- **On Linux, a scroll right after another isn't lost in Chrome** while you hold the keys.
- **The tester's checks are gone from the Mac's window**, and with them the recordings they could keep. Thank you to everybody who sent
  one.

## 3.1.0-beta.3

**Otto keeps up when you talk without stopping.** The second beta waited for the end of a sentence, and people who talk fluently
hardly end one. Update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
open -a Otto
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. What 3.1 brings is in [the notes of the first
beta](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-beta.1).

- **What you say is done part by part**, at a comma as well as at the end of a sentence. “Open Safari, go to YouTube, and find a
  cat video” starts at “open Safari”. A text you dictate is still written as a whole.
- **Saying the same thing again does it again.** Your AI could take a second “scroll down” for the one that was done already, and
  do nothing.
- **A request stays with the app in front of you.** When a simple one such as “scroll up” couldn't be done there, your AI got it
  and could go back to the app you used before. Now Otto tells you why it can't be done.
- **Codex can be your AI**, signed in as you are, under **OpenAI** on the page **Talk**. It needs Codex 0.179.0 or newer, the
  first that can be kept from using its own tools. It hasn't been tried with a real account yet, so tell us how it goes.
- **On Linux, Otto works in Telegram and other Qt apps whose windows it didn't see.** Everything there ended with “has no windows
  open”.
- **On the Mac, holding the keys catches your first words sooner.**

## 3.1.0-beta.2

**Otto keeps going while you talk.** The first beta stopped for every word and waited until you were quiet, which made it feel
dead. Update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
open -a Otto
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. What 3.1 brings is in [the notes of the first
beta](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-beta.1).

- **Each sentence is done as soon as you have said it**, while you go on speaking, both when you hold the keys and while it's
  always listening. You no longer have to pause.
- **Nothing you say stops the work.** Your AI hears it with its next answer: a correction, something more to do, or nothing that
  concerns it. A correction can come after the step it was about; your AI then puts it right if it can. For steps you can't take
  back, such as sending and deleting, turn on **Ask me before** under **Rules**.
- **An answer stays in the bar long enough to read**, also when Otto is at the next thing already.
- **On the Mac, going to an address in Safari works while its page is busy**, as with a video. Otto could take the tab for another
  one and load nothing.
- **“Open Safari” works with Otto's own window in front again.** Everything your AI was to do then ended with “No app is in
  front to do it in”, as it did right after opening Otto.

## 3.1.0-beta.1

**Otto works for you now, not only for your agents.** Hold ⌃Space on the Mac or Ctrl+Alt+Space on Linux, say what you want,
and it's done in the app in front. This is the first beta of 3.1: all that 3.1 brings is in it, and what is left is finding
out where it goes wrong.

**If you have an alpha**, update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
open -a Otto
```

If Homebrew says the tap isn't trusted, run `brew trust therogue76/tap` first. On Linux, install the package
below over the one you have, or run `install.sh` from the tarball again, then `systemctl --user restart
otto.service`. If you come from alpha 10 or older, speaking needs a new download: open Otto, go to **Talk** and press
**Download**.

**If you're on 3.0**, remove it first on the Mac with `brew uninstall --cask otto-harness`; your settings and permissions
stay. Then:

```bash
brew trust therogue76/tap
brew install --cask therogue76/tap/otto-harness@rc
```

Open Otto and press **Set up** beside **Talk to Otto**. Everything 3.0 does for agents works as before.

### What 3.1 brings

- **A bar to talk or type to**, in any app, on the Mac and on GNOME, KDE Plasma and Sway. Your voice becomes text on your
  computer and never leaves it. Speaking on the Mac needs Apple silicon.
- **Otto does simple things by itself**, such as scrolling, tabs and opening apps. The rest is worked out by the AI you pick:
  your own Claude Code or OpenCode, a company's model with your key, or a model on your computer. It starts as none.
- **Always listening**, if you turn it on: say one thing after another without holding a key.
- **`otto ask`** does a request in plain words from the terminal, with no AI.
- **A window for Otto**, with its agents, rules, journal and settings, and a short setup for talking to it.
- **Ask me before**: have Otto ask you before a step that sends, deletes, pays or signs in, or before every step. Off until
  you turn it on.
- **Dry run**, passwords blacked out in pictures, and `point`, which shows you where something is.

[Asking in plain words](https://github.com/TheRogue76/otto-harness/blob/main/docs/ask.md) is the guide, and [How talking to
Otto works](https://github.com/TheRogue76/otto-harness/blob/main/docs/how-talking-works.md) shows what a request goes through.

### New since alpha 11

- **Otto and your AI share one history now.** What you said, what was done and in which app, and what your AI told you is kept
  as long as Otto runs, and your AI gets it with every request. “Now write this” waits for the text and knows where it goes,
  “make that eleven” changes what was just written, and “what was the first thing I had you write?” has an answer. Before, it
  got your last three requests, and nothing of the apps they were in.
- **You can talk to Otto while it works.** Hold the keys again, or just speak while it's always listening. It takes no step while
  you speak, and then your AI goes by what you said: a correction, something more to do, or nothing that concerns it.
- **While it's always listening, everything you say goes to your AI**, so words that only sound like a command are judged by
  what you mean. That makes simple requests such as scrolling about a second slower there. If you picked no AI, Otto does what
  it knows, as before.
- **When you hold the keys, only scrolling begins before you let go.** “Close this tab, no wait, not this one” closed it before.
  Otto does a request by itself only when it knows all of it, and leaves writing to your AI if you picked one.
- **Escape stops the work first**, and the listening when pressed again.
- **Every request is a new conversation for your AI**, so it works the same with Claude Code, OpenCode, an API key or a model
  of your own.

### Good to know

- Otto understands English only.
- While it's always listening, it may act on something you say to somebody else that sounds like a request, such as “let's go
  back”.
- The history is gone when Otto quits.
- On Linux, if you press the keys within half a second of your AI typing something, the bar opens without listening. Press
  them again.

## 3.1.0-alpha.11

The eleventh early version of 3.1. **Otto hears much better now, and needs a new download for it**: after
updating, open Otto, go to **Talk** and press **Download**. If you have an earlier alpha, update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
open -a Otto
```

If Homebrew says the tap isn't trusted, run `brew trust therogue76/tap` first. On Linux, install the package
below over the one you have, or run `install.sh` from the tarball again, then `systemctl --user restart
otto.service`. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), and see what a request goes
through in [How talking to Otto
works](https://github.com/TheRogue76/otto-harness/blob/main/docs/how-talking-works.md).

- **Otto hears much better, on the Mac and on Linux.** Parakeet Ultra, a speech model that runs on your computer,
  replaces macOS's own recognition and the model Otto used on Linux. It gets more right, shows the first words after
  about half a second, and is told the names of your apps. It is fetched once, about 630 MB on the Mac and 480 MB on
  Linux, when you press **Download** under **Talk** or in the setup, and **Remove** takes it off again. On the Mac,
  speaking needs Apple silicon now, and no longer macOS 26.
- **On Linux, speaking waits for that download**, also when you spoke to Otto before. Until then the shortcut opens the
  bar for typing and says what is missing. The old speech files are removed once the new ones are there and checked, or
  before with **Remove the old files**. There is no license to agree to any more.
- **On Linux you can speak for longer.** What you say is written down in parts of about 15 seconds, so it stays quick
  and right however long you go on, and silence and steady noise don't become words.
- **“Write this in that app” writes it.** Text for an app was sometimes answered by your AI instead of typed, above
  all when you paused in the middle. What you go on to say after a pause is added to it.
- **“Open the Claude desktop app”** finds the app, whatever you call it around its name.
- **Tester's checks can include what Otto heard**, what it did and what it said, when you tick it.
- The guides say to open Otto once before you run its command. Before that macOS stops it, and the terminal only says
  `killed`.

## 3.1.0-alpha.10

The tenth early version of 3.1, built on what testers told us. **If you have an earlier alpha**, update on the
Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again,
then `systemctl --user restart otto.service`. **On GNOME, log out and in once after that.** New to Otto's
talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), on Linux with [the
fourth's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.4), and for speaking there
with [the seventh's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.7).

Each way a request can go, and what your AI is given, is drawn in [How talking to Otto
works](https://github.com/TheRogue76/otto-harness/blob/main/docs/how-talking-works.md).

- **Otto can listen all the time.** Turn on **Always listening** under **Talk**, press the shortcut once, and say
  one request after another, each done as you say it. A pause ends a request. What you say while Otto is busy is
  done next, and “stop” ends what it's doing. Press the shortcut again or Escape to stop listening. The bar stays
  on screen meanwhile. Everything that isn't a simple request goes to your AI. Holding the keys stays the default.
  On Linux, Escape stops the listening and doesn't reach your app; on GNOME that works once you have logged out
  and in after the update.
- **Longer answers are easier to read**: a card with a headline, a short list and **Copy**, which stays until you
  close it. When the answer is about something on screen, Otto points at it.
- **With a Bluetooth headset, Otto says when you can speak.** Its microphone is off while it plays sound and
  needs a moment to come on. The bar showed “Listening…” at once, so the first words were lost. Now it shows
  “Getting your headset ready…” and then “Speak now”, and says so when you let go too early. Tried with a real
  headset on Linux; not yet on the Mac.
- **Your AI reads the whole page when you ask about one.** It only got the first 600 characters, so it could
  say a page had no comments when they were further down. It now gets up to 30,000.
- **What Otto does while you still hold the shortcut is no longer mixed up with its keys.** With Control held, a
  scroll zoomed the page or did nothing, and a click counted as a right click. On GNOME and KDE scrolls go on
  while you hold the keys, and what needs the mouse or keyboard, such as a new tab, waits: the bar says “Let go of
  the keys to go on.” On GNOME this is at its best once you have logged out and in after the update.
- **On the Mac, “scroll down” moves the page or the chat**, also where a box with its own scrolling, such as one of
  code, lies in the middle of the window. It used to take the scroll.
- **On Linux a scroll does what it says.** “Scroll up” in a chat often moved nothing, since a box inside it took it,
  and was still reported as done. Otto now picks a free spot in the main part of the window, tries another one when
  nothing moved, and tells you when it is at the top or end already. In apps that still use X11 on GNOME, 300 points were 252.
- **On GNOME, letting go of Ctrl or Alt first ends the listening too.** The bar used to go on.
- **On Linux Otto no longer clicks beside the screen.** A click at a point outside it landed at the screen's edge, on
  something else. Now it is refused, with what helps.
- **On Linux “type hello” works in web pages.** Their fields take no text the way other apps' do, so Otto refused.
  What you ask for yourself is now typed with the keyboard there.
- **On Linux Otto can work in the Chrome you already have open.** Until now a browser that Otto hadn't started
  itself showed it only a window with nothing in it, so “open a cat video” got as far as the page and no further.
  Now Otto asks it for the names of what it shows, which takes under a tenth of a second on an ordinary page, and
  presses links and reads pages in it like anywhere else. Your browser isn't restarted, nor are its settings
  changed. Apps made with Electron, such as VS Code, work the same way.
- **On Linux `go <url>` works in Chrome on GNOME and KDE.** It said the address bar didn't take the keyboard.
- **Otto says when it waited for your permission.** The first click on GNOME or KDE has the desktop ask you
  whether Otto may use the mouse and keyboard. When nobody answered, your AI was told only that something
  “didn't answer in time”.
- **Your AI can look at the window.** Where an app or a page has no names Otto could read, as in a drawing or
  a browser that shares nothing, it gets a picture of that window and says where to click. A model that takes no
  pictures is told so. Passwords are hidden in it when you turned that on under **Rules**.
- **You can go on from what you asked before**: “open the second one” after a search, or a question about the
  last answer. Your AI is told the last three requests, for ten minutes, with what was done and what it said.
  “Some more”, “scroll more” and “further” after a scroll need no AI.
- **Your AI knows which app is in front by name**, and is told that you may call an app by another one's name.
  Asked for something “in Chrome” that was open in another browser, it used to start Chrome.
- **On Linux, Otto is in your app menu**, and choosing it opens its window, or brings the open one forward. That
  works too when Otto isn't running yet. It needs an installed Otto: a package, or `install.sh`. Your shortcuts
  and their keys stay as they are.
- **On GNOME, you can change Otto's keys in Settings** now, under **Apps › Otto › Global Shortcuts**.
- On Linux, an agent that uses `launch` to open Otto's window, or chooses it in GNOME's or KDE's menu, is refused.
- Starting Otto twice at the same moment no longer leaves two of it running.
- On Linux, a microphone that gives only silence is named, in place of “Nothing was heard.”
- On Linux, Otto hears some of its own commands better, such as “scroll up” and “next tab”, above all when
  their beginning is cut off.
- On Linux, a headset is listed only once under **Talk** while its microphone is on.

## 3.1.0-alpha.9

The ninth early version of 3.1, with one fix for Linux. **If you use alpha 8 there, please update: Otto
could find no desktop at all.** Nothing changes on the Mac.

Install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. What alpha 8 brought is in [its
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.8).

**With a Bluetooth headset, on Linux and the Mac**, wait about 3 seconds after you press the keys before
you speak. Its microphone needs that long to come on, while Otto says “Listening…” at once. The next
version is to wait for it.

- **Otto finds your display by itself.** Another desktop that ran in a window can leave the name of its
  display behind after it has closed, and Otto then said there was no Wayland session while you were in
  one: no bar, no shortcuts, and no apps to reach. When the display it was given isn't there, it now looks
  for the one of the GNOME or KDE that runs, and elsewhere for the only one there is. If it can't tell
  which display is yours, `otto doctor` says so and names them.

## 3.1.0-alpha.8

The eighth early version of 3.1, with fixes for Linux. **If you use an earlier alpha there, please
update: the shortcut that stops every agent could stop working without a word.** Nothing changes on the
Mac.

Install the package below over the one you have, or run `install.sh` from the tarball again, then
`systemctl --user restart otto.service`. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), on Linux with [the
fourth's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.4), and for speaking there
with [the seventh's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.7).

**If `otto doctor` says there's no Wayland session while you're in one:** another desktop that ran in a
window may have left the name of its display behind, and this version then finds no desktop. Log out and
in, or run this with the name of your own display, which is mostly `wayland-0`:

```bash
dbus-update-activation-environment --systemd WAYLAND_DISPLAY=wayland-0
systemctl --user restart otto.service
```

The next version finds the display by itself.

Not tried yet: a real logout, only ones in test desktops. If the shortcuts are gone after you log in, `otto
doctor` says so, and names the command that brings them back.

- **On Linux, Otto's icon comes back by itself** when you log out and in, when GNOME Shell, Plasma or Sway's
  bar restarts, and when you turn Otto's GNOME extension off and on. It used to be gone until Otto restarted.
  A panel that starts after Otto gets the icon too.
- **On GNOME and KDE, Ctrl+Alt+Space and the stop shortcut work again by themselves** a few seconds after
  the desktop, or the part of it that hands out shortcuts, restarts. They used to do nothing until Otto
  restarted, while `otto doctor` said the stop shortcut worked. While they are gone, `otto doctor` and the
  window say so now, and **Stop all agents** in the panel and the window works all the while. They also work
  after you log out and in on GNOME; Otto could keep every app's shortcuts from working there. On GNOME,
  they could also be dead from the start when Otto was started by `otto doctor`, or stay dead after Otto
  and that part ended together.
- On Sway, the key for the bar works at once when you log out and in. It could take half a minute.
- The Linux packages recommend the one with `pw-record`, which speaking to Otto needs.
- **On Linux, a scroll goes as far as it says**, in GTK, Chrome, Electron, Firefox and Qt apps. “Scroll
  down” went five times too far in some apps on Sway, and too far in browsers on GNOME and KDE.

## 3.1.0-alpha.7

The seventh early version of 3.1. **On Linux, you can speak to Otto now.** **If you have an earlier alpha**, update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again,
then `systemctl --user restart otto.service`. To speak, choose **Open Otto**, then **Talk**, and press
**Download** under **Speaking**. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), and on Linux with [the
fourth's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.4).

Still wrong on Linux: after you log out and in on GNOME, Otto's icon may be gone until you run `systemctl
--user restart otto.service`, and on Sway, “scroll down” goes too far in some apps.

- **On Linux, you can speak to Otto**: hold Ctrl+Alt+Space, say what you want, and it acts while you
  speak. It's off until you turn it on, in the setup or under **Talk** in the window. Otto then downloads
  a speech engine and NVIDIA's Nemotron speech model, about 450 MB from GitHub; they take about 670 MB on
  the disk and about 1 GB of memory while Otto listens. It hears English, and your voice never leaves your
  computer. **Remove…** in the same place takes it all away again. It needs `pw-record` or `parec`. Sway needs
  [two lines in its settings](https://github.com/TheRogue76/otto-harness/blob/main/docs/ask.md#the-bar-on-linux) for it.
- When you speak to Otto, “quit” waits for the name of the app and no longer quits the one in front
  before you have said it, and “scroll down two pages” goes all the way when the scroll has begun by then.
- **On Linux, a short setup shows you the bar**: a page to practise on, your AI, the keys, and a request
  to try. Press **Set up** beside **Talk to Otto**.
- **Pressing something by voice waits until you have said the whole name.** “Press save” used to press
  **Save** at once, even when you were about to say “as”, and half a word could be enough. Now Otto acts
  at once only on the whole name of something in the window that no longer name there starts with.
  Otherwise it waits for your next word, or for you to let go.
- **“Scroll down a bit” no longer scrolls further than “scroll down”.**

## 3.1.0-alpha.6

The sixth early version of 3.1. **On Linux, Otto has its window now, with every AI provider.** **If you
have an earlier alpha**, update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again,
then `systemctl --user restart otto.service`. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), and on Linux with [the
fourth's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.4).

- **On Linux, Otto has a window like the Mac's**, with Home, Agents, Talk, Rules, Journal and Settings.
  Open it with **Open Otto** in the panel or the tray icon's menu. The panel's settings have moved there,
  and its gear opens them: **Ask Otto** is under **Talk**, and **Ask me before**, dry run and
  **Hide passwords in pictures** are under **Rules**.
- **On Linux, the bar works with every AI provider**: Claude, OpenAI, Gemini, OpenRouter, DeepSeek and a
  model on your own computer or network, through Claude Code, OpenCode or an API key. Keys are kept in
  your desktop's keyring only. Pick one under **Talk** in the window.
- **On Linux, Otto can show you where something is**, as on the Mac. An agent's line
  `point "Export" "Press this"`, or your AI when you ask where something is, scrolls to it and draws a
  ring around it with a note beside it for a few seconds. Clicks go through both. It needs GNOME with
  the Otto extension, KDE Plasma or Sway. When you couldn't see the ring, because the window is behind
  another one, minimized or, on KDE and Sway, full screen, the agent is told so instead.
- **On the Mac, a key you typed for one server is no longer sent to another** when you change the address
  of a local model before you connect.

## 3.1.0-alpha.5

The fifth early version of 3.1. **On Linux, Otto can ask you first, do dry runs and hide passwords**,
as on the Mac. **If you have an earlier alpha**, update on the Mac with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

On Linux, install the package below over the one you have, or run `install.sh` from the tarball again,
then `systemctl --user restart otto.service`. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1), and on Linux with [the
fourth's](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.4).

- **Otto can ask you first on Linux too.** Pick what it asks about under **Ask me before** in the
  settings of the panel: sending, deleting, paying and signing in, or every step. It holds for agents,
  your AI and your own requests, and only your click on the card answers. See [asking you
  first](https://github.com/TheRogue76/otto-harness/blob/main/docs/security-model.md#asking-you-first).
- **Dry runs work on Linux**: `--dry-run`, `OTTO_DRY_RUN=1`, or **Only say what would be done** in the
  panel's settings for everyone. Each step says what it would do, and does nothing.
- **Passwords are blacked out in pictures on Linux**, from the start: password fields, and all of a
  password manager, which isn't filmed either. Turn it off with **Hide passwords in pictures** in the
  panel's settings. On GNOME and KDE, a film can still show a password manager for about a tenth of a
  second before it ends.
- **On Linux, Otto says when its shortcuts can't work.** On GNOME, when another app has the same keys,
  the panel's settings name it for the bar, and `otto doctor` and the panel for the stop shortcut. Turn
  **Ask Otto** off and on, or run `otto permissions grant`, to pick other keys.
- **On Linux, Otto shows only the keys its shortcuts really have**: none when you took them away or KDE
  gave them to another app, and the new ones as soon as you change them in the desktop's settings.
- **What you ask for yourself starts sooner.** Otto waits for a pause in your typing before it brings an
  app forward or uses the keyboard, up to 1.5 s. For your own requests in the bar it's 0.2 s now.
- **On the Mac, Otto looks again after you say yes.** If the button isn't the same one by then, nothing
  is done. A click in the first half second after the question shows doesn't count, so you can't answer
  by accident. Keys that send or delete are recognised however an agent writes them.
- **Keys can be written with their signs**, as Otto shows them: `key ⇧↩`, `key ⌘⌫`.

## 3.1.0-alpha.4

The fourth early version of 3.1, and **the first where you can ask Otto on Linux**, by typing. On the
Mac nothing is new since the third alpha.

**On Linux**, use the package for your system below, such as
`otto-harness_3.1.0.alpha.4_amd64.deb`, or Homebrew:

```bash
brew trust therogue76/tap
brew install therogue76/tap/otto-harness@rc
```

On GNOME, log out and in once so that it loads Otto's extension. Then open Otto's panel from its icon,
press the gear and turn on **Ask Otto with Ctrl+Alt+Space**.

**Known problem**: when another app has those keys already, GNOME offers them to Otto without a
warning and the bar never opens. Pick others in the dialog that comes up, such as Ctrl+Alt+O. **Ask
Otto** in the panel and `otto ask` in a terminal open the bar too.

**If you have 2.x**, read [Moving to Otto
3](https://github.com/TheRogue76/otto-harness/blob/main/docs/moving-to-3.md) first.

### New

- **Ask Otto on Linux.** Turn it on in the settings of the panel under the tray icon, press
  Ctrl+Alt+Space in any app and type what you want done, such as `open Text Editor` or `press Save`.
  It works on GNOME (with the Otto extension), KDE Plasma and Sway, where you bind the keys to
  `otto ask` yourself. Requests Otto doesn't know go to your Claude Code if you pick Claude; the other
  providers and speaking come later. Agents can't use the bar, and what they type stops while you have
  it open. See [the bar, on Linux](https://github.com/TheRogue76/otto-harness/blob/main/docs/ask.md#the-bar-on-linux).
- **On Linux, apps answer to the name your menus show** and to the ID of their desktop entry, so
  `-a "Text Editor"` finds the one that is running. A policy rule holds for an app whichever of its
  names is used.
- **On KDE, the frame Otto draws round a window no longer keeps the keyboard** from the app you're in.
- **The setup window on Linux closes** when you press Close.

## 3.1.0-alpha.3

The third early version of 3.1, for everyone whose microphone gave trouble. **If you have an earlier
alpha**, update with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

Or download `Otto-3.1.0-alpha.3.zip` below and put Otto in your Applications folder in place of the
old one. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1).

**Please test your headset**: open Otto, go to **Tester's checks**, press **Test** beside each
microphone and say the sentence. Then use Otto for a while as usual, come back and press **Export…**.
Nothing is sent by itself: you get a file to pass on.

### New

- **Pick your microphone** under **Talk**, with a level that moves when it hears you.
- **The setup for talking opens after the permissions**, the first time you use Otto.
- **Tester's checks**, only in early versions: try each microphone, see what Otto heard, and save a
  report to send. What you said is left out unless you put it in.

### Fixed

- **Otto no longer stays on "Listening…" when no sound comes**, as with some headsets. It starts the
  microphone again, and says which one is silent when that doesn't help.
- **The bar shows at once**, before the microphone has started.
- **Misheard names find their button**: "Kuroush" is taken as Kourosh when that is what the window has.

## 3.1.0-alpha.2

The second early version of 3.1. **If you have the first**, update with:

```bash
brew update
brew upgrade --cask otto-harness@rc
```

Or download `Otto-3.1.0-alpha.2.zip` below and put Otto in your Applications folder in place of the
old one. New to Otto's talking? Start with [the first alpha's
notes](https://github.com/TheRogue76/otto-harness/releases/tag/v3.1.0-alpha.1).

**Known problem**: speaking often doesn't work with a Bluetooth headset, and the bar can then stay on
"Listening…". Until the next alpha, pick another microphone in System Settings › Sound.

### New

- **Pick your AI by its provider**: Claude, OpenAI, Gemini, OpenRouter, DeepSeek or a local model, each
  with its own list of models once you enter a key. Claude also works through your Claude Code, and
  OpenRouter and DeepSeek through your OpenCode, with no key in Otto.

### Fixed

- **A password field scrolled out of view no longer blacks out what is there instead** in pictures.
- **On Linux, agents can no longer operate Otto's own windows.** An agent you had allowed could press
  Allow for another agent, or Resume after you had stopped it, in Otto's panel. Such steps are now
  refused, and so are real clicks and keys that would land in one of Otto's windows. Looking at them
  still works.

## 3.1.0-alpha.1

**Otto now works for you too, not only for your agents.** Hold ⌃Space, say what you want, and it's
done while you're still talking. This is an early version to try on the Mac; everything 3.0 does for
agents works as before.

**Install it** with Homebrew. If you have Otto already, remove it first with
`brew uninstall --cask otto-harness`; your settings and permissions stay.

```bash
brew trust therogue76/tap
brew install --cask therogue76/tap/otto-harness@rc
```

Or download `Otto-3.1.0-alpha.1.zip` below and drag Otto to your Applications folder.

**Start**: open Otto, turn on the two permissions it asks for, then press **Set up** beside **Talk to
Otto**. Speaking needs macOS 26; typing works from macOS 15.

**Good to know**: it understands English only, and it asks nothing before it acts unless you turn on
**Ask me before** under **Rules**. On Linux, only `otto ask` is new.

### New

- **`otto ask`: a request in plain words, with no AI.** `otto ask open Safari`,
  `otto ask -a Safari scroll down a bit`, `otto ask -a Notes "type hello and press return"`. It
  knows short requests of common forms, shows the lines it runs for each, and does nothing for one
  it doesn't know. It is the first part of [talking to
  Otto](https://github.com/TheRogue76/otto-harness/blob/main/docs/ask.md).
- **A bar to ask in, on the Mac.** Once it is set up, ⌃Space (or other keys you pick) opens
  a small bar in any app, and what you type there is done in the app in front. It is off until you
  turn it on.
- **Or say it.** With **Hold it to speak** on (macOS 26 or later), hold ⌃Space, say the request and
  let go. Your voice becomes text on your Mac and goes nowhere else.
- **The rest is worked out by what you pick**: your own Claude Code, a company's model with your key,
  or a model on your Mac. It gets the request and the text of the window, and its steps run as they
  are written. Nothing is picked until you do.
- **Apps go by what you call them in the bar**: “open Chrome” opens Google Chrome, and when several
  match it asks which one.
- **Otto acts while you speak.** Each part of what you say is done as soon as it is there, and a
  part Otto doesn't know goes to your AI with all that was said and done before it.
- **Otto has a window on the Mac**, with its agents, rules, journal and settings, and a short setup
  for talking to it: say “scroll down” to a practice page, pick your AI, pick the keys, try one. Open
  Otto again, or use **Open Otto** in the gear menu. The settings moved there from the menu bar panel.
- **Ask me before.** The Mac's settings can have Otto ask you before a step that sends, deletes, pays
  or signs in, or before every step, whoever wants it: an agent, your AI or you. Off until you
  [turn it on](https://github.com/TheRogue76/otto-harness/blob/main/docs/security-model.md#asking-you-first).
- **Dry run.** `otto do --dry-run`, `OTTO_DRY_RUN=1` or a switch under **Rules** makes every step say
  what it would do, and do nothing.
- **Passwords are blacked out in pictures** on the Mac: password fields, and the whole window of a
  password manager. A switch under **Rules** turns that off.
- **`point`: a line that shows you something.** `point "Export" "It's this button"` draws a ring and
  a note around an element, and presses nothing. In the bar, your AI can use it to answer “where is…”.
- **Otto's window tells you when a newer version is out.** It asks GitHub when you open it, once a day
  at most; a switch in the settings turns that off.
- **What you ask for in the bar comes to the front**, and with “in the background” it stays behind,
  coming forward only for a step that has no other way.
- **`scroll down` with no element** scrolls over the middle of the window.
- **`tab next` and `tab previous`** show the browser tab beside the one that shows, in the
  background too, where Safari ignores the keyboard shortcuts.

### Faster

- **Long scrolls take under a second.** 100,000 points took 9 seconds.

### Fixed

- **Real typing never goes into Otto's own windows.** `type real` and `key real` are refused while
  one of them has the keyboard.

## 3.0.0

One small API in place of the old one: three verbs, `look`, `do` and `see`, and one language
of lines for everything done in an app, the same over MCP, on the command line and in flows.
**It breaks what was written for 2.x**: agents' tool names, scripts and flows. Read [Moving to
Otto 3](https://github.com/TheRogue76/otto-harness/blob/v3.0.0/docs/moving-to-3.md) before you
upgrade, above all if you block apps with a policy file that is still in
`~/.config/macos-harness`. Upgrade with `brew update && brew upgrade --cask otto-harness`; if
Homebrew says the tap is untrusted, run `brew trust therogue76/tap` first. Permissions, paired
agents, settings and the journal carry over.

### New

- **Three tools instead of 24.** An agent looks at an app with `look`, runs lines in it with
  `do` and takes a picture with `see`. The definitions are about 1,750 tokens where they were
  about 10,400, so they stay loaded in any model's context, and in Claude Code no tool search
  comes first. In test runs with two Claude models, tools of this shape did the same tasks with
  a fifth of the tokens read and about a third fewer trips to the model.
- **Lines.** `press "Save"`, `set "Name" Ada`, `menu File > Export…`, `wait gone "Loading"`: one
  command a line, any number in a call, and one line back for each, which starts with `=` when
  it ran, `!` when it failed and `~` for a change that came later. A failed line stops the ones
  after it. `help press` explains one.
- **The command line and flows speak the same lines.** `otto do -a Notes 'press "New Note"' look`
  is what an agent sends over MCP, and a flow's steps are those lines as they stand. Eleven
  commands are left of 44. A [guide for any
  model](https://github.com/TheRogue76/otto-harness/blob/v3.0.0/docs/any-model.md) comes with an
  example host for local models.
- **Replies as soon as the outcome is known.** An action no longer waits for the window to
  settle; whatever reads the window next does, also in another command. `press` as a command
  takes about 280 ms on a Mac where it took 550. The options that asked for this in 2.x, and the
  approval for live mode, are gone: it is how Otto works for everyone.
- **Replies that are true.** A value that was set is read back, a window brought forward is
  looked at, and a ref whose element has left its window is refused. What didn't happen is an
  error now, where 2.x could say it had worked. What is already as asked counts as done.
- **More that one line can do.** `set` works on any control: fields, switches, sliders,
  steppers, pop-ups. `select "Size" Large` chooses an option and closes the menu again.
  `choose-file` answers an open file dialog in the background. `read` gets a long list or table
  to its end from its top. `close-tab` closes a tab. `expect` checks, `exactly "Delete"` can't
  mean "Delete All", and a call can end in a picture.
- **Going to an address.** `go example.com` loads a page in the tab that shows, `go example.com in
  "Orders"` in another, and `open example.com` in a new one: on the Mac in Safari and in Chrome
  and the browsers made from its source, on Linux in Firefox and Chrome. It happens in the
  background, without a permission of its own and without taking the front, but for `go` in Chrome
  on Linux, which uses the real keyboard and brings the window forward. The reply says which page
  loaded, where a redirect led, or that it didn't load. When another tab shows than the one the agent left, `go` loads nothing and
  names both. A page's dialog is told with its text and left open for you. Addresses with a
  password and `javascript:` ones are refused.
- **Browsers.** `tabs` names the window's profile. Otto says when another tab shows than the one
  an agent left, when other windows cover the page so that it may be stale, and when an address
  stands in the address bar without having been loaded. A `set` that would flatten formatted
  text is refused. The advice to quit Chrome because its page was hidden came up behind any file
  dialog; it is gone.
- **Working beside you.** Keys for one window of an app wait while you work in another of its
  windows, and yours gets them back at once. `launch` opens files and addresses in a window no
  other agent works in, gives an app that runs without a window a new one, waits for a copy that
  is still closing, and puts your app back in front when a browser brings itself forward.

### What breaks

- The 24 MCP tools, the commands that weren't `look`, `do`, `see`, `doctor`, `setup`,
  `permissions`, `stop`, `resume`, `journal`, `flow` and `mcp`, the old steps of flows, `otto live`
  and `otto mcp --slim`. Allowlists that name the old tools have to name `look`, `do` and `see`.
- The name before 2.0: the `macos-harness` command, the `MACOS_HARNESS_*` variables, and the
  files, servers and skills under that name are no longer read or moved. The Mac app's bundle ID
  stays, so no permission has to be granted again.
- `--json` prints a list with a result for each line, and a point in `click 120,45` is a pixel of
  the last picture.

[Moving to Otto 3](https://github.com/TheRogue76/otto-harness/blob/v3.0.0/docs/moving-to-3.md) says
what to write instead of each, what has no replacement, and what to do once after updating.

### Fixed

- A click on an item of a menu opened by a right-click chose nothing and only closed the menu.
- A press right after a `set` was refused while the app was still enabling its button.
- The same menu command twice in a row, such as Format > Font > Bold, did nothing the second
  time, and a command could be refused as disabled just after its app came forward.
- What a closed save sheet leaves behind was listed as a window on another Space.
- `set` and `focus` on a field of a web page in Safari brought Safari to the front and left it
  there.
- An app that is slow to take a pasted text no longer gets your own clipboard in its place.
- A `launch` straight after a `quit` started nothing.
- `scroll-to` reaches elements in SwiftUI forms and lists, and an element far down a long list.
- Two rows with the same text are two items when a list is read, and a list that sorts itself or
  makes its items anew as it scrolls gives none twice.
- `--json` no longer fails when an app gives a frame that isn't finite, and a number far too large
  in a request or an app no longer ends the helper.
- On an iOS simulator, setting a slider moves it in the app. Only the number that accessibility
  gives had changed.
- Passwords stay out of every reply, and the journal keeps no error message that could quote a
  text an agent gave. It and `flow export` keep web addresses without what follows `?` or `#`,
  which can hold tokens.

On Linux:

- Pictures and films that Otto keeps for a while are in a folder only you can open. They were in
  `/tmp/otto`, which every account on the computer could read, in 2.x too.
- The helper no longer crashes when the program that calls it has a command line longer than
  4,096 bytes.
- In Chrome `press` failed on everything, and showing a tab closed it.
- Real clicks, pictures of one element and labels were off by 10 to 40 points in browsers, GTK 3
  apps with a header bar, and Qt apps on GNOME.
- Under Sway, real typing could lose letters or press Return by itself in Chrome when a text had
  ten or more different characters.
- The first look at a running Firefox showed no page.
- `focus` on a field in a Firefox behind another window clicked with the real mouse and brought it
  forward.
- `minimize` right after another action stays minimized on Sway and KDE.
- Lists are read from their top, elements scrolled out of view are found, and reads wait for the
  window as they do on the Mac.
- On GNOME, the Shell extension has a new version, which places clicks and pictures more surely.
  The packages bring it; extensions.gnome.org has it once it has been reviewed. Log out and back in
  after the update. Until then everything works with the old one.

## 2.4.0

Otto live, an experimental leaner way in for fast local models, and Mac apps that keep
working at full speed while other windows cover them. Upgrade with `brew update && brew
upgrade --cask otto-harness`; if Homebrew says the tap is untrusted, run `brew trust
therogue76/tap` first.

- **Otto live (experimental).** A model that runs on your own machine spends most of a
  task reading the 24 tool definitions and waiting for each action to settle. `otto live`
  takes one command per line on one connection, answers each with one line as soon as it
  has read the window once, and sends on what changes later; `otto live --describe` prints
  the prompt for the model. `otto mcp --slim` is the same thing behind three tools
  (`look`, `do`, `see`) for a host that speaks MCP. `see` gives the model a small picture
  of the window or of one element, and a point in a later click is taken as it is in that
  picture. With a local model on a Mac the same small task took 5.7 to 7.9 s through
  `otto live` and 6.0 to 7.6 s through `--slim`, against 11.4 to 11.9 s through the full MCP
  server; the model's first prompt is 985 tokens against 10,380, read cold in 2.3 s
  against 16.5 s. Neither shows in `--help` yet and the lines may still change. The first
  time an agent uses live mode you are asked once to allow it; the panel shows its live
  sessions; pairing, the policy file, Stop and the journal apply as before. The guide,
  with an example loop for any OpenAI-style endpoint, is [docs/live.md](https://github.com/TheRogue76/otto-harness/blob/v2.4.0/docs/live.md)
  ([#210](https://github.com/TheRogue76/otto-harness/pull/210) to
  [#218](https://github.com/TheRogue76/otto-harness/pull/218)).
- **Mac apps Otto launches don't nap.** macOS slows an app whose windows are covered:
  within 45 s of launch a press in two covered apps took 680 to 850 ms where it had taken
  530 to 570, and a live reply 270 to 410 ms where it had taken 180 to 200. `launch` (and
  `build --run`, and a flow's launch step) now starts a native Mac app with App Nap off,
  as it already starts Chromium and Electron apps so that they aren't throttled, and the
  times stay where they began. It applies when Otto starts the app; one that's already
  running is left as it is, so quit it first or let Otto launch it. It lasts until the app
  quits, on battery too, and nothing is written to the app's preferences;
  `--allow-idle-when-covered` leaves it out. Apps built by Xcode in Debug are covered;
  Java, Qt, Python and Edge-webview apps, and anything not built on Cocoa, are started as
  before, and an app that quits on the extra argument is started once more without it
  ([#219](https://github.com/TheRogue76/otto-harness/pull/219)).
- **A launch with a flag and an appearance shows its window.** `launch` with an argument
  such as `--my-flag` together with `--appearance`, `--language` or `--locale` gave an app
  with no window: the app took the next argument for the flag's value and the one after
  for a file to open. Otto's own arguments now come before yours
  ([#219](https://github.com/TheRogue76/otto-harness/pull/219)).
- **`screenshot --element` gives the element at its own size.** The size limit used to
  shrink the window first, so a small element in a large window came out smaller than it
  is on screen: a 47-point button came 31 pixels wide. The limit now applies to the
  element, for Android and simulator elements too. The crop the result reports is the area
  the picture shows, and an element scrolled out of sight is refused where it used to come
  back as a strip of whatever covered it. A simulator's picture at full resolution
  (`--max-size 0`) no longer fails with "can't encode PNG"
  ([#216](https://github.com/TheRogue76/otto-harness/pull/216)).
- **What an action tells you.** An action that moves the keyboard focus somewhere its
  change list doesn't show, such as Finder's rename editor, says so: "Keyboard focus is
  now in …", with the text selected there. `select` on something inside a row selects the
  row, and no longer answers as if it had when nothing was selected. On the Mac
  `set-value` is refused on a text field that can't be edited in place, where it used to
  show the new text and change nothing; keys sent while an inline editor is open no longer
  close it. On Linux an action reports a window of the app that opened or closed, and a
  second press of the same button within a quarter of a second is no longer lost
  ([#211](https://github.com/TheRogue76/otto-harness/pull/211),
  [#212](https://github.com/TheRogue76/otto-harness/pull/212)).
- **Which element a label means.** An element whose label is exactly the text comes before
  one that only has it as a value, so `press "0"` in Calculator isn't refused as
  ambiguous; `read` no longer prefers things that can be pressed; and a row that has
  scrolled out of view is found by its exact name even when rows in view contain it
  (`Row 1` beside `Row 14`) ([#212](https://github.com/TheRogue76/otto-harness/pull/212),
  [#215](https://github.com/TheRogue76/otto-harness/pull/215)).
- **The journal's times.** An entry's `time` is when the helper took the request, to the
  millisecond; it was when the entry was written, to the second
  ([#211](https://github.com/TheRogue76/otto-harness/pull/211)).

## 2.3.0

Speed: a shorter wait after an action when you ask for one, and less reading and picture
work on the Mac. Upgrade with `brew update && brew upgrade --cask otto-harness`; if
Homebrew says the tap is untrusted, run `brew trust therogue76/tap` first.

- **`--quick`.** An action waits for the window to settle before it reports what changed.
  `--quick` (`quick=true` over MCP, `quick: true` on a flow or on one of its steps) waits
  only until the app's own change events pause, on the Mac and on Linux. A press then
  takes about half the time on the Mac, and the action steps of the fixture flows took
  21% less on Linux and 10% less on the Mac. A change that lands a moment later, such as
  a label a timer updates, isn't reported, so it's for callers that check results
  themselves, as a flow's `expect` does. Without it the wait and what it reports are as
  they were. On the Mac only element actions use it so far: pointer actions and
  `menu-select` take the option and wait as usual
  ([#206](https://github.com/TheRogue76/otto-harness/pull/206)).
- **Less work behind pictures on the Mac.** The looks an action takes at a window's
  pixels share one lookup of the window (16 ms a look instead of 33), and text
  recognition isn't run again on a picture that hasn't changed: `wait --ocr` on a still
  window used less than half the CPU. Results are the same
  ([#207](https://github.com/TheRogue76/otto-harness/pull/207)).
- **One read for an action that names an element.** On the Mac, an action given `--id`,
  `--text` or `--role` reads the window once instead of twice: 13 to 24 ms less in small
  windows, 75 to 93 ms in a Finder list of 70 files and about 220 ms on a long web page.
  What it reports is unchanged
  ([#208](https://github.com/TheRogue76/otto-harness/pull/208)).

## 2.2.0

Tables, and fixes for flows, desktops, Android and KDE. Upgrade with `brew update && brew
upgrade --cask otto-harness`; if Homebrew says the tap is untrusted, run `brew trust
therogue76/tap` first.

- **Tables.** `collect --role row` on a Mac table or outline (NSTableView, SwiftUI `Table`
  and `List`) returns each row once, its cells on one line and the columns named. `read` on
  a table gives its column headers and every row, and `read --visible` (`visible` over MCP)
  only the rows on screen. Both read rows while they're on screen, since tables don't
  always give rows out of view all their cells, and `read` scrolls the table back after.
  Snapshots leave out a long table's rows out of view, with a notice, so they no longer use
  up their time on them ([#181](https://github.com/TheRogue76/otto-harness/issues/181)).
- **Windows found by title in Electron apps.** A `wait` or `find` for a window by its title
  works again in apps with a web area, like VS Code. Flows can say `skip_if_running` to skip
  while the user's own copy of an app runs
  ([#191](https://github.com/TheRogue76/otto-harness/issues/191)).
- **Switching desktops mid-run.** Clicks and scrolls in the background still reach a window
  after it moves to another desktop, and `collect` tries a failed scroll once more
  ([#51](https://github.com/TheRogue76/otto-harness/issues/51)).
- **Android keyboard.** When the keyboard covers the element about to be tapped, it's
  hidden first, with a `keyboardHidden` notice
  ([#54](https://github.com/TheRogue76/otto-harness/issues/54)).
- **KDE.** Finding an app's window in KWin retries and copes with popups and longer titles
  ([#122](https://github.com/TheRogue76/otto-harness/issues/122)).

## 2.1.0

Reading web pages and working with browser windows, from agents' feedback. Upgrade with
`brew update && brew upgrade --cask otto-harness`; if Homebrew says the tap is untrusted,
run `brew trust therogue76/tap` first.

- **Read just the page.** `read --page` (`page: true` over MCP) reads only a browser
  window's web content, without the browser's own controls. Highlighted words, such as
  search matches, now stay inside their sentence, and `find` lists a page's matches
  in on-screen order ([#180](https://github.com/TheRogue76/otto-harness/issues/180)).
- **Browser windows.** `launch --open` with a URL in a running browser says which window
  and tab it opened in, and `launch -w` opens it in the window you name. `-w` (and MCP
  `window`) also take part of a window's title. `launch` refuses when several copies of the
  app are running, since macOS would pick which one opens the URL, and `tabs` waits for
  the tab strip to settle before reading it
  ([#182](https://github.com/TheRogue76/otto-harness/issues/182)).
- **Fields that don't show the change.** When `type` or `paste` leaves the tree
  unchanged, the field's own value decides: the result is confirmed when the field holds
  the text, and unverifiable, with a suggestion to take a screenshot, when it can't be
  read. A field outside the window `find` reads is noted
  ([#183](https://github.com/TheRogue76/otto-harness/issues/183)).
- **OCR positions.** Text found with OCR no longer shows up at @0,0 when Vision gives no
  box for part of a line, and OCR lines are shown whole
  ([#186](https://github.com/TheRogue76/otto-harness/issues/186)).

## 2.0.1

Fixes from agents' feedback on using Otto day to day. Upgrade with `brew update && brew
upgrade --cask otto-harness`; if Homebrew says the tap is untrusted, run `brew trust
therogue76/tap` first.

- **`press` no longer clicks what covers an element.** When an element has no
  accessibility action, `press` falls back to a click; it now checks what is under that
  point first and refuses, naming what covers the element, instead of clicking it
  ([#178](https://github.com/TheRogue76/otto-harness/issues/178)).
- **Keys go to the window you name.** `key`, typing without a field and `paste` with a
  window named bring that window forward in its app first, or refuse, instead of sending
  the keys to the app's other window. `window activate` also works in apps that refuse to
  raise windows through accessibility
  ([#179](https://github.com/TheRogue76/otto-harness/issues/179)).
- **Command-line rough edges.** `otto act press k12` runs `press` as the MCP tool would,
  an unknown command names the nearest one, `select` says when a row didn't become
  selected and suggests `click`, `act` with `type` takes `text` alone as the text, and
  `read` on a scrolling list points to `collect`
  ([#184](https://github.com/TheRogue76/otto-harness/issues/184)).

## 2.0.0

macOS Harness is now **Otto**, and runs on Linux too. On the Mac, `brew update && brew
upgrade --cask macos-harness` moves you to the new `otto-harness` cask; new installs use
`brew install --cask therogue76/tap/otto-harness`. On Linux, install a package from this
release or `brew install therogue76/tap/otto-harness`.

- **The new name.** The app is Otto.app (the same app to macOS, so permissions, pairings
  and Start at login carry over), the command is `otto` (`macos-harness` stays as another
  name through 2.x), the MCP server is `otto`, folders are `…/otto` and variables
  `OTTO_*` (the old ones are still read). Folders move on first start, and `otto setup`
  replaces the `macos-harness` MCP server and pi's skill, so tools are then
  `mcp__otto__*`. See [what changes](docs/getting-started.md#coming-from-macos-harness-1x).
- **Linux.** GNOME, KDE Plasma and Sway under Wayland, with the same commands and MCP
  tools: desktop apps through accessibility (AT-SPI), windows, screenshots, real input,
  menus and tray icons, text recognition, recording and the Control Tower panel, plus
  Android emulators and phones. `.deb` and `.rpm` packages, a tarball with `install.sh`,
  and a Homebrew formula, for x86_64 and arm64. See [Linux](docs/linux.md).
- **A new icon**, and Otto's glyph in the menu bar and the tray.

## 2.0.0-rc.1

macOS Harness is now **Otto**, and runs on Linux too. A release candidate:
`brew update && brew install --cask therogue76/tap/otto-harness@rc` on the Mac, the
packages on this release or `brew install therogue76/tap/otto-harness@rc` on Linux.

- **The new name.** The app is Otto.app (the same app to macOS, so permissions, pairings
  and Start at login carry over), the command is `otto` (`macos-harness` stays as another
  name through 2.x), the MCP server is `otto`, folders are `…/otto` and variables
  `OTTO_*` (the old ones are still read). Folders move on first start, and `otto setup`
  replaces the `macos-harness` MCP server and pi's skill, so tools are then
  `mcp__otto__*`. The casks are `otto-harness` and `otto-harness@rc`, and `brew upgrade`
  moves you to them. See [what changes](docs/getting-started.md#coming-from-macos-harness-1x).
- **Linux.** GNOME, KDE Plasma and Sway under Wayland: the same commands and MCP tools on
  desktop apps through accessibility (AT-SPI), windows, screenshots, real input, menus and
  tray icons, text recognition, recording and the Control Tower panel, plus Android
  emulators and phones. Packages for Ubuntu, Debian and Fedora, a tarball with
  `install.sh`, and a Homebrew formula, for x86_64 and arm64. See [Linux](docs/linux.md).
- **A new icon**, and Otto's glyph in the menu bar and the tray.

## 1.3.0

More fixes from an agent's feedback on driving Chrome: browser tabs,
screenshots you can click by, and steps that pause. Upgrade with `brew update
&& brew upgrade --cask therogue76/tap/macos-harness`.

- **`tabs`** lists a browser window's tabs as refs, marks the one showing and
  gives its page's address; `press` a tab's ref to switch to it. It's a
  command and an MCP tool ([#141](https://github.com/TheRogue76/macos-harness/issues/141)).
- **Screenshot pixels are click coordinates.** Screenshots now have one pixel
  per window point by default, so a point read off one can go straight to
  `click`; `--no-points` (`points: false`) gives full resolution. When a
  window is too big for `max_size`, a notice gives the scale, and `pointer`
  takes `scale` (`--scale`) so coordinates read off that image can be passed
  as they are ([#140](https://github.com/TheRogue76/macos-harness/issues/140)).
- **Pages, not the address bar.** `find` and `wait` with text in a browser
  window look in the page. When the text is only in the address bar, tabs or
  toolbar, a notice says so instead of counting it
  ([#139](https://github.com/TheRogue76/macos-harness/issues/139)).
- **Chrome's page tree stays on.** Chrome can switch a page's accessibility
  tree off again after it was on; the harness checks again every few seconds
  and switches it back on, with a notice
  ([#135](https://github.com/TheRogue76/macos-harness/issues/135)).
- **`key` where focus is unknown** sends the keys to the window with a
  notice instead of refusing, as `type --real` and `paste --real` have since
  1.2.0 ([#136](https://github.com/TheRogue76/macos-harness/issues/136)).
- **Background clicks wait for the drawing.** A background click is judged
  once the window has drawn its result, so fewer clicks that worked are
  reported as showing no effect
  ([#137](https://github.com/TheRogue76/macos-harness/issues/137)).
- **Steps pause with `wait: {seconds: 2}`** as well as `sleep: 2`, and
  `scroll` and `swipe` steps take `dx`/`dy` as `pointer` does
  ([#138](https://github.com/TheRogue76/macos-harness/issues/138)).
- **Linux, from source.** Typed text is checked, `screenshot --labels` draws
  its grid, screenshots can show one window alone, refs from another app or
  an earlier run are explained, and Sway, GNOME and KDE got fixes; it still
  builds from source until 2.0.

## 1.2.0

Fixes from an agent's feedback on driving Chrome and a web calendar, and
menu bar extras on a full macOS 27 menu bar. Upgrade with `brew update &&
brew upgrade --cask therogue76/tap/macos-harness`.

- **Chrome's pages show up.** Chrome 157 on macOS 27 builds a page's
  accessibility tree only when asked for it a certain way, so pages looked
  empty and the harness said the tree was on when it wasn't. It now switches
  the page tree on and checks that it appeared; `launch` starts Chromium and
  CEF apps with it on ([#103](https://github.com/TheRogue76/macos-harness/issues/103)).
- **`wait --ocr` keeps to its timeout,** and when it gives up it says what
  text it last read ([#104](https://github.com/TheRogue76/macos-harness/issues/104)).
- **`steps` takes `paste`,** and a batch that's rejected says "Nothing ran."
  so you know none of it happened ([#105](https://github.com/TheRogue76/macos-harness/issues/105)).
- **Typed text is checked.** After `type` or `paste`, the field is read back,
  and a notice names any characters that didn't arrive ([#106](https://github.com/TheRogue76/macos-harness/issues/106)).
- **Real typing where focus is unknown.** `type` and `paste` with `--real`
  and no field named now send the keys when accessibility doesn't know what
  has focus, with a notice, instead of refusing ([#107](https://github.com/TheRogue76/macos-harness/issues/107)).
- **Results wait for the drawing.** When an action changes nothing in the
  accessibility tree, the harness also waits for the window's pixels to
  settle, so a screenshot right after a click shows the popup it opened
  ([#108](https://github.com/TheRogue76/macos-harness/issues/108)).
- **Clearer messages after an app restarts.** An app given by a pid that has
  exited, or a ref from its previous run, now says which app it was and its
  new pid ([#109](https://github.com/TheRogue76/macos-harness/issues/109),
  [#110](https://github.com/TheRogue76/macos-harness/issues/110)).
- **`screenshot --labels` draws a grid** over large parts of a window with
  nothing to label, such as a canvas, so there are coordinates to click by
  ([#111](https://github.com/TheRogue76/macos-harness/issues/111)).
- **`launch --open` takes URLs.** A running browser opens one in a new tab,
  so opening a page is one call ([#112](https://github.com/TheRogue76/macos-harness/issues/112)).
- **Menu bar extras behind «.** When the menu bar is full, macOS 27 hides the
  newest extras behind a « button. `menu` and `menu-select` show them, reach
  the one you asked for, and hide them again
  ([#113](https://github.com/TheRogue76/macos-harness/issues/113)). Flows can
  require a macOS version with `min_macos`.
- **Linux, from source.** The Linux port gained window actions, text
  recognition, `collect`, settings that survive a restart, and real
  scrolling on GNOME; it still builds from source until 2.0.

## 1.1.0

New commands for setting up the helper and stopping agents, Start at login,
and fixes for iOS Simulators and Android. Upgrade with `brew update && brew
upgrade --cask therogue76/tap/macos-harness`.

- **`permissions`** shows what the helper is allowed to do. `permissions
  grant` walks you through System Settings one switch at a time, waiting for
  each, and `permissions reset` takes it all back so you can start over.
  Only you can reset, from your own terminal; agents are refused.
- **`stop` and `resume`** stop every agent from a terminal, as the menu
  bar's Stop all agents and ⌃⌥⌘. do. Only you can resume; agents asking to
  are refused.
- **Start at login,** a switch in the menu bar panel's settings, first under
  General.
- **Device Hub stops filling up with windows.** On a screen whose elements
  run past its edges (a row of cards, a long page), every simulator command
  opened another Device Hub window showing the same simulator. The harness
  now picks the window by where the simulator's elements are, opens one at a
  time and keeps using it, and if you close the one it was using, the next
  command opens one replacement rather than finding an empty screen
  ([#97](https://github.com/TheRogue76/macos-harness/pull/97)).
- **Taps land on target with two Device Hub windows.** With two windows
  showing one simulator, the harness could read the older one, whose
  elements are placed for the newer, and tap off target; it now uses the
  newer.
- **The menu bar panel fits the screen,** scrolling when it's taller than
  the room under the icon.
- **Android:** `android boot` starts the emulator directly and returns once
  it has booted, and `scroll-to` pages up to 20 times each way on long
  lists.
- **Linux, from source.** The harness also builds and runs on Linux (GNOME,
  KDE and Sway on Wayland, and Android emulators there) from source; see
  [getting started](docs/getting-started.md#on-linux). Packages come in a
  later release.

## 1.0.0

macOS Harness 1.0: everything 0.11.0 has, with an interface that won't break
within 1.x, and what four release candidates added. Upgrade with `brew update
&& brew upgrade --cask therogue76/tap/macos-harness`; if you tried a release
candidate, `brew upgrade` moves `macos-harness@rc` to 1.0.0 too.

- **A stable interface.** Command, option, tool and parameter names, JSON
  fields, the via, effect, change and notice vocabularies, and error and exit
  codes change only in a major release; renamed names keep working as hidden
  aliases. The [interface contract](https://github.com/TheRogue76/macos-harness/blob/main/knowledge/design/interface-contract.md)
  lists them.
- **Whole text and link targets.** `read` (MCP `read`) gives an element or the
  window whole, with all the text inside it in reading order and its links;
  `snapshot --links` and `find --links` show where links go, and web articles
  show as `article`.
- **`collect` reads long lists.** It scrolls a web timeline or feed, a long
  table, or an iOS or Android list without the real mouse and returns each
  item once with its text and links.
- **Agents that stay in the background.** `mcp --background-only` (or the
  policy file's `background_only`) keeps agents off the real mouse and
  keyboard and stops them bringing apps forward, for agents that run while you
  work. A [guide for unattended runs](docs/unattended.md) covers scheduled
  agents.
- **Windows on another desktop.** A window on a Space that isn't showing can
  be read, screenshotted and acted on in the background, without switching to
  it.
- **Window-style menu bar extras.** `menu --extras --real` and `menu-select
  --extras --real` open SwiftUI's window-style extras with a real click.
- **Fixes.** Background clicks no longer crash Chrome pages ("Aw, Snap!",
  error code 5); `--no-diff` clicks and scrolls stay in the background; a
  missed link click in Chrome is no longer taken as done; disabled menu items
  say why; and `setup` no longer hangs on the command it runs.
- **Pre-releases have their own cask,** `macos-harness@rc`, so `brew upgrade`
  only moves people who opted in.

The release candidates' sections below have the details.

## 1.0.0-rc.4

The fourth release candidate for 1.0: `setup` no longer hangs, and menu bar
extras that open only on a click (SwiftUI's window-style ones) can be opened,
read and pressed. Upgrade with `brew update && brew upgrade --cask
therogue76/tap/macos-harness@rc`.

- **Window-style menu bar extras open.** SwiftUI's window-style
  `MenuBarExtra`s ignore an accessibility press, so `menu --extras` reported
  nothing. `--real` (MCP `real=true`) on `menu --extras` and `menu-select
  --extras` clicks the extra with the real mouse; `menu-select` leaves its
  panel open as a window you can snapshot, screenshot and press until `key
  escape`, and a press that shows nothing suggests `--real`. Flows' `menu`
  step takes `real: true`
  ([#53](https://github.com/TheRogue76/macos-harness/issues/53)).
- **`setup` no longer hangs.** After you answered "y", `setup claude` could
  wait forever on `claude mcp add`, which macOS had stopped for touching the
  terminal from the background. The commands `setup` runs now get no terminal
  and a time limit, and say to run the command yourself if they run out of
  time ([#52](https://github.com/TheRogue76/macos-harness/issues/52)).

## 1.0.0-rc.3

The third release candidate for 1.0, shaped by an agent reading long web
timelines: whole text and link targets (`read`, `--links`), `collect` for long
lists, background-only agents for scheduled jobs, windows on other desktops,
and a guide for unattended runs. Install or upgrade it with `brew update &&
brew upgrade --cask therogue76/tap/macos-harness@rc` (or `brew install
--cask therogue76/tap/macos-harness@rc` the first time).

- **Windows on another desktop can be used without switching to it.** A
  window on a Space that isn't showing can now be read (`snapshot`, `find`,
  `read`, `collect`), screenshotted, and acted on through accessibility and
  background clicks, scrolls and keys, with an `otherSpace` notice; only steps
  that need the real mouse or keyboard still ask you to switch. It works for
  an app's main or focused window there, or one read before it moved
  ([#50](https://github.com/TheRogue76/macos-harness/issues/50)).
- **Agents can be held to the background.** `macos-harness mcp
  --background-only` (or `MACOS_HARNESS_BACKGROUND_ONLY=1`, or
  `background_only: true` in the policy file for every agent) keeps agents off
  the real mouse and keyboard and stops them bringing apps to the front:
  steps that would need that fail with error 1005, and `menu-select` chooses
  without activating. For agents that run while you work
  ([#49](https://github.com/TheRogue76/macos-harness/issues/49)).
- **`collect` reads long lists.** `collect --role article -a App` (MCP
  `collect`) scrolls a list that shows only part of itself at a time (a web
  timeline or feed, a long table, an iOS or Android list), without the real
  mouse, and returns each item once with its text and links. It stops at
  `--max`, at an item containing `--until`, at the end of the list or after
  `--max-seconds`, and `--continue` carries on without repeats; `--key` tells
  items apart by a link. Flows have a `collect` step
  ([#47](https://github.com/TheRogue76/macos-harness/issues/47)).
- **`read` gives an element whole.** Snapshots and `find` shorten long labels
  and values; `read <ref>` (MCP `read`) returns the whole label and value,
  all the text inside the element in reading order (a post's author, text and
  counts), and the links inside it as refs with where they go. Without a ref
  it reads the window
  ([#44](https://github.com/TheRogue76/macos-harness/issues/44)).
- **Links say where they go.** `snapshot --links` and `find --links` (MCP
  `links`) add `url=` to links, `read` and `--json` include it, and a web
  page's own address now shows on its `webArea` line
  ([#46](https://github.com/TheRogue76/macos-harness/issues/46)).
- **Web articles show in snapshots.** A page's `<article>` elements, the posts
  of feeds and timelines, appear as `article` even without a label, and
  `--role article` finds them.
- **`--no-diff` no longer takes your mouse.** Clicks and scrolls with
  `--no-diff` (`diff=false`) used the real mouse, moving your cursor and the
  front app, because the background route needed a diff to judge them. They
  now go to the window in the background, unchecked, and a right-click still
  lists its menu ([#38](https://github.com/TheRogue76/macos-harness/issues/38)).
- **A missed link click in Chrome is no longer taken as done.** Chrome opens
  a small status bubble with the link's address on every link click, and that
  window counted as the click's effect; thin untitled windows like it are now
  ignored, as tooltips were.
- **Chrome's context menus are found in the background.** A background
  right-click in Chrome reads the menu Chrome shows inside its window, instead
  of falling back to the real mouse when it isn't checked by a diff.
- **Disabled menu items say why.** When a menu item is disabled because the
  app isn't frontmost, `menu-select` says so and, for window commands such as
  File › Close Window, points to `window close`, which works in the background
  ([#40](https://github.com/TheRogue76/macos-harness/issues/40)).
- **A guide for unattended runs** ([docs/unattended.md](docs/unattended.md)):
  scheduled agents, approving them once, keeping the Mac unlocked, and where
  their windows should be
  ([#42](https://github.com/TheRogue76/macos-harness/issues/42)).

## 1.0.0-rc.2

The second release candidate for 1.0: 1.0.0-rc.1 with background clicks
that no longer crash Chrome pages. Install or upgrade it with `brew update &&
brew upgrade --cask therogue76/tap/macos-harness@rc` (or `brew install
--cask therogue76/tap/macos-harness@rc` the first time).

- **Background clicks no longer crash Chrome pages.** Since 0.9.0, a click
  sent to Chrome in the background could crash the tab ("Aw, Snap!", error
  code 5), most often a click that rebuilds the page. One field the clicks'
  events carried caused it; it's gone, and the clicks work as before
  ([#37](https://github.com/TheRogue76/macos-harness/issues/37)).

## 1.0.0-rc.1

The release candidate for 1.0: what 0.11.0 has, with the interface frozen as
the [interface contract](https://github.com/TheRogue76/macos-harness/blob/main/knowledge/design/interface-contract.md)
describes. Try it with `brew install --cask therogue76/tap/macos-harness@rc`
(it replaces `macos-harness`; go back with `brew uninstall --cask
macos-harness@rc && brew install --cask therogue76/tap/macos-harness`), and
report what breaks with `macos-harness doctor --report`
([#29](https://github.com/TheRogue76/macos-harness/issues/29)).

- **Pre-releases have their own cask,** `macos-harness@rc`, so `brew
  upgrade` doesn't move anyone who installed `macos-harness` onto them, and
  the next release moves RC testers back.

## 0.11.0

The last gaps before 1.0: your own Mac apps, the clipboard, more agents, and
settings you control.

- **Build and run your own Mac app.** `build --run` now builds a Mac app's
  scheme too (when it has no iOS Simulator destination, or with `--mac`),
  quits the copy that's running, launches the new build and returns its
  windows, so "change code, build, look at it, act on it" is one command. MCP
  `build` takes `mac`, and flows `build: { mac: true, launch: true }`
  ([#21](https://github.com/TheRogue76/macos-harness/issues/21)).
- **Launch in another appearance or language.** `launch --appearance
  light|dark --language fr --locale fr_FR` (MCP and flows too) applies to that
  app only. An app that's already running says so instead of silently
  ignoring them ([#22](https://github.com/TheRogue76/macos-harness/issues/22)).
- **The clipboard.** `paste` puts text in an app through the clipboard, for
  apps that ignore typing, and puts back what you'd copied. `clipboard` reads
  what's on it, but never text a password manager marked concealed. The
  journal records neither ([#23](https://github.com/TheRogue76/macos-harness/issues/23)).
- **More agents.** `setup cursor`, `setup gemini` and `setup opencode` connect
  Cursor, Gemini CLI and opencode, showing what they'll change and asking
  first ([#25](https://github.com/TheRogue76/macos-harness/issues/25)).
- **Bug reports.** `doctor --report` writes one file with the versions, the
  doctor check, recent errors and what the agent asked for lately, without
  typed text, screenshots or window titles; the bug template asks for it
  ([#26](https://github.com/TheRogue76/macos-harness/issues/26)).
- **Settings in the menu bar panel.** Turn clicks in the background off,
  hide the window outline or the driving panel and click ripple, clear
  recent activity, and see and revoke paired agents. Only you can change
  them, and `doctor` shows them
  ([#27](https://github.com/TheRogue76/macos-harness/issues/27)).
- **Covered Chromium apps keep working.** Chromium, Electron and CEF apps
  the harness launches no longer go idle when other windows cover them, so
  background clicks reach them; `--allow-idle-when-covered` opts out
  ([#34](https://github.com/TheRogue76/macos-harness/issues/34)).
- **A locked screen is named.** While the Mac is locked, commands say so
  instead of reporting that apps have no windows, and `launch` doesn't wait
  15 s for one.

## 0.10.0

The first step toward 1.0: a settled interface, fewer surprises from
background clicks, and checks on more kinds of Mac setup.

- **A stable interface.** Command, option, tool and parameter names, JSON
  fields, notice kinds, error codes and exit codes are now written down in
  the [interface contract](https://github.com/TheRogue76/macos-harness/blob/main/knowledge/design/interface-contract.md); from 1.0
  they change only in major versions, and renamed options keep working until
  then. New error codes say what went wrong: 1008 nothing matched, 1009
  several elements matched, 1010 disabled, 1011 timed out (MCP errors now
  end with the code). A timed-out MCP call is no longer sent again, which
  could repeat an action
  ([#12](https://github.com/TheRogue76/macos-harness/issues/12)).
- **MCP tools take what the commands take:** snapshot `max_depth`, quit
  `timeout`, `build` with `run=true` (install and launch after the build),
  `diff` on pointer and menu_select, and every simulator status bar
  setting. Renamed, with the old names still accepted: `record start --max`
  is `--max-seconds`, MCP `record` `path` is `out`, `build --sim` is
  `--device`.
- **Background clicks don't repeat themselves.** A click sent to a window in
  the background that shows no visible effect is no longer repeated with
  the real mouse, which did the action twice when it had worked out of
  sight. The result says it can't tell (`backgroundUnconfirmed`); repeat it
  with `--real` if it didn't take. Text fields, text views and sheets, which
  ignore background clicks, get the real mouse straight away. A blinking
  caret, a window turning active or a tooltip no longer pass for a click's
  effect, and changes to elements scrolled out of view now count
  ([#32](https://github.com/TheRogue76/macos-harness/issues/32)).
- **Background scrolls go the distance asked;** they went twice as far
  ([#31](https://github.com/TheRogue76/macos-harness/issues/31)). Background
  clicks and scrolls are now checked in Catalyst apps and VS Code too, and
  fall back cleanly if a future macOS removes the private calls they use
  ([#17](https://github.com/TheRogue76/macos-harness/issues/17)).
- **Keyboard layouts.** `key` sends shortcuts where your layout has them,
  so `cmd+z` on a German keyboard is ⌘Z, not ⌘Y
  ([#15](https://github.com/TheRogue76/macos-harness/issues/15)).
- **Displays, Spaces, full screen and Stage Manager.** Windows on a second
  display and full-screen windows work like any other. Windows across two
  displays no longer give half-blank screenshots or drags that drop onto
  the desktop. Windows on another desktop are listed as "on another Space"
  instead of reported missing, and windows in Stage Manager's strip get
  real input once they're on stage
  ([#14](https://github.com/TheRogue76/macos-harness/issues/14)).
- **Smaller fixes.** `press` no longer opens a context menu on web buttons
  ([#30](https://github.com/TheRogue76/macos-harness/issues/30)); `wait
  --ocr` waits for text in the pixels
  ([#33](https://github.com/TheRogue76/macos-harness/issues/33)); a drag on
  a machine nobody is using no longer stops with "the user moved the mouse",
  and typing during a mouse step now stops it
  ([#16](https://github.com/TheRogue76/macos-harness/issues/16)); the CLI
  deletes its temporary screenshots after an hour
  ([#18](https://github.com/TheRogue76/macos-harness/issues/18)); `sim button
  home` checks the simulator's own pixels as well as its elements before
  saying Home didn't take
  ([#35](https://github.com/TheRogue76/macos-harness/issues/35)); `launch`
  right after the same app quit no longer reports that it quit at once.
- **Guides.** The README is short now, with guides in [docs/](https://github.com/TheRogue76/macos-harness/tree/main/docs)
  and a CLI and MCP reference generated from the code
  ([#19](https://github.com/TheRogue76/macos-harness/issues/19)), plus
  CONTRIBUTING, SECURITY and issue templates
  ([#20](https://github.com/TheRogue76/macos-harness/issues/20)). Every
  change is tested on macOS 15 and 26, Apple silicon and Intel
  ([#13](https://github.com/TheRogue76/macos-harness/issues/13)).

## 0.9.0

Fewer interruptions and fewer round trips.

- **Clicks and scrolls in the background.** Clicking something that has no
  accessibility action (a canvas, a custom control, web content), and
  scrolling, now go to the window in the background first: the window
  takes them without coming forward, and your cursor, front app and
  keyboard focus stay where they are. When that changes nothing, as in
  AppKit text views, the real mouse takes over as before and the result
  says so. `--real` (`real` over MCP and in flows) goes straight to the real
  mouse. A right-click still waits until you stop typing, because the menu
  it opens holds the keyboard until it closes
  ([#8](https://github.com/TheRogue76/macos-harness/issues/8)).
- **Several steps in one call.** `macos-harness steps` and the MCP `steps`
  tool run up to 64 steps written like a flow's steps, refs included, stop
  at the first failure, and report each step plus the changes they made (or
  a snapshot). Each step goes through the same pairing, policy, claims and
  turns as a single call; shell, build, launch, quit, screenshot and device
  steps aren't allowed in a batch
  ([#9](https://github.com/TheRogue76/macos-harness/issues/9)).
- **Snapshots of only what changed.** `snapshot --since last` (`since:
  "last"` over MCP) shows only what changed since your previous snapshot of
  the window, with the same refs, and `--query` keeps only the elements that
  match; both save a lot on big windows
  ([#10](https://github.com/TheRogue76/macos-harness/issues/10)).
- **Results say whether anything happened.** Every action now says whether
  its effect was confirmed, showed no change, or can't be told from the
  window (keys, menu commands, hovers, scrolls), with a suggested next step
  when it wasn't confirmed
  ([#11](https://github.com/TheRogue76/macos-harness/issues/11)).

## 0.8.1

- **Actions on a ref work in its own window.** A ref used without
  `--window` (`press k12`, `type --into k12`, pointer commands, `wait`,
  `snapshot --root`, `screenshot --element`) now targets the window that
  holds the element instead of the app's focused window, so the window
  claim, the reported changes and the on-screen outline are about the
  window the action reached. Typing into a document behind another one
  used to outline the front one and report no changes
  ([#7](https://github.com/TheRogue76/macos-harness/issues/7)).
- **`window activate` works on windows that can't be raised.** Some
  windows, like Calculator's on macOS 27, refuse the accessibility raise
  action; `window activate` now makes them main and focused instead and
  succeeds with a notice, failing only if the window doesn't come forward
  ([#6](https://github.com/TheRogue76/macos-harness/issues/6)).
- The README shows a demo video.

## 0.8.0

Several agents at once, including several sessions of the same agent.

- **Sessions of the same agent are told apart.** Two Claude Code (or Codex,
  pi…) sessions using the harness at once get their own cards in the
  panel, named by the folder each works in, their own stop (the Stop
  button's menu stops all of an agent's sessions), their own "this
  session only" approval, recordings and real-input turns. `doctor` shows
  the session, e.g. `Claude Code · macos-harness`. A stop also covers
  processes the stopped session starts.
- **Window claims.** Acting in a window keeps it for that agent session
  for 30 s after its last step. Another session's action there waits up
  to 5 s, then fails with error 1006 saying who is working where; reading
  is always allowed. `windows` marks windows other sessions hold "in use
  by …". Claims end when the session's process ends or the user stops it.
- **Simulators and Android devices are claimed** like windows: acting on
  one, or changing it with `sim`/`android` commands, keeps it for that
  session for 30 s.
- **Taking turns with the mouse and keyboard.** Real input now holds its
  turn for the whole step, from bringing the app forward until the result
  has settled, and sessions wait in line in the order they asked (up to
  20 s, then error 1007 naming who has it). Afterwards the app that was in
  front gets the front back, unless a menu is open or the action was a
  hover or right-click. `window activate` waits its turn too.
- **Keys don't reach another session's window.** Background keys land in
  an app's focused window, so `key`, and typing that can't go through
  accessibility, are refused (error 1006) while another session is working
  in that window; typing into a named field still works.
- **One open menu at a time.** `menu-select`, opening menu bar extras and
  pressing pop-up buttons take a turn with the mouse and keyboard, and a
  menu left open (a right-click's context menu, an opened pop-up) keeps
  the turn until it closes, so another session doesn't close it.
  `menu-select` also claims the window its item acts on.
- **See who waits.** The driving panel says when a session is waiting for
  the mouse and keyboard, for whom, and who else is in line, and the menu
  bar panel shows who has them while others wait.
- **Faster replies.** The helper no longer makes agents wait while it
  updates the menu bar panel and draws the window marker; that took up to
  a few seconds per request on slow machines.
- **Context menus stay open.** A menu opened by a right-click (in any app)
  closed by itself within a few seconds, because the helper redrew its
  menu bar icon on every update; it now redraws only when the icon's dot
  changes, so an agent has time to choose an item.

## 0.7.0

A refreshed helper UI.

- **A refreshed menu bar panel.** The settings gear is centered in its
  button, sessions read "Codex in Invoices · now · step 14", a single
  readiness line replaces the permission chips while both permissions are
  on, and activity leaves element refs out.
- **The window marker stays with its window.** The orange ring now sits
  just outside the window's edge with the window's own corner radius and a
  tab on its top edge. It stays directly above that window, so a window in
  front of it covers it, follows the window as it moves, and isn't drawn at
  all while the window is minimized or on another Space (it used to float
  over everything, full-screen apps included). Ripples are left out where
  another window covers the click.

## 0.6.1

- **Finding elements on a simulator is faster and bounded.** Searching
  a list page by page now stops in a direction once a page changes
  nothing, starts upward when the list is already at its end, and gives
  up after 35 s with an error saying how far it scrolled, instead of
  paging up to 30 times and outlasting the CLI's 60 s wait.
- After the CLI gives up waiting on a request, the helper's late reply no
  longer fails the next request with "Unexpected reply from the helper".

## 0.6.0

Menu bar extras, drags between windows, and other fixes from agent
feedback on 0.5.0.

- **Menu bar extras:** `menu --extras` and `menu-select --extras` (MCP
  `extras`) list an app's status items, read their menus and choose from
  them, or open their panels and return the panel's controls as refs. On
  macOS 27 the system's extras (Wi‑Fi, Battery, Control Center, the clock…)
  belong to `MenuBarAgent`. Nothing is left open after reading.
- **Drags into another window or app:** `drag --to-app/--to-window` (MCP
  `to_app`, `to_window`; flows `to: { app, window }`). The drop point is
  checked before the button goes down, and the result reports both
  windows' changes.
- A drag stopped partway (the user moved the mouse, a stop) is cancelled
  instead of dropping where it stopped.
- Window title-bar buttons (close, minimize, zoom, full screen) are always
  in snapshots, past the node and depth limits, and `find` and selectors
  match them by name.
- Actions refuse the helper's own windows and menu bar extra; pressing
  its status item through AX crashed it.

## 0.5.0

Android emulators and phones.

- **`android:` targets:** `snapshot`, `find`, `screenshot`, `press`,
  `set-value`, `type`, `key`, `scroll-to`, `click`, `long-press`, `swipe`,
  `drag`, `scroll`, `wait` and `record` work on an Android emulator or phone
  with `-a android:<device>` (serial, emulator name or `booted`), through
  adb alone: nothing is installed on the device and the Mac's cursor never
  moves. Coordinates are the screen's pixels. Actions scroll to find
  elements that aren't on screen yet.
- **`android` commands** (MCP `android`): list, boot and shut down
  emulators, install, uninstall, launch and stop apps, open URLs, Home,
  Back and other buttons, permissions, an emulator's location, dark mode,
  rotation and a clean status bar.
- Flows gain `android:` steps; an Android fixture app builds without Gradle.
- Change lists only pair a removed and an added element by an identifier
  that's unique on both sides.
- A simulator's Home button falls back to Device Hub's menu when the press
  doesn't take.

## 0.4.0

iOS Simulators (Xcode 27 or later).

- **`sim:` targets:** `snapshot`, `find`, `screenshot`, `press`, `type`,
  `scroll` and the other commands work on an iOS Simulator with
  `-a sim:<device>` (UDID, name or `booted`), through the tree Device Hub
  (Xcode 27+) exposes. Coordinates are the device's points. Taps, text and
  scrolling go through accessibility; swipes and long presses use the mouse
  in the simulator's window. Actions scroll to find elements iOS hasn't
  listed yet.
- **`sim` commands** (MCP `simulator`): list, boot, shut down, install,
  uninstall, launch, terminate, open URLs, hardware buttons, permissions,
  push notifications, location, appearance, status bar and pasteboard.
- **`build`** (MCP `build` and `build_status`): builds an iOS app for the
  simulator with xcodebuild and, with `--run`, installs and launches it.
- **`swipe` and `long-press`** for Macs and simulators.
- Screenshots and recordings of simulators come from `simctl`; flows gain
  `sim`, `build`, `swipe` and `long-press` steps; CI runs an iOS fixture
  app on GitHub's `xcode-27` image; `doctor` reports Device Hub.
- Change lists show an element that was replaced by one with the same
  identifier as a change.
- Works with Device Hub from Xcode 27.0 and 27.1. Device Hub only sees the
  screens of simulators that were running when it started, so boot them
  with `macos-harness sim boot`; and don't quit Device Hub while a
  simulator you need is running, since that shuts it down.

## 0.3.0

Electron, Chromium and canvas apps.

- **Hidden accessibility trees switched on:** the first time an agent reads
  an Electron, Chromium or CEF app (VS Code, Slack, Chrome, Spotify…), the
  helper switches its tree on and says so. When an app ignores that (CEF
  apps such as Spotify), a notice says to relaunch it with
  `--force-renderer-accessibility`.
- **A browser of the agent's own:** `launch --new-instance` starts another
  copy of a running app, such as a Chrome with a temporary profile next to
  yours; flows name it with `as:` and target only it.
- **Text recognition:** `find --ocr` reads text from the window's pixels
  with click points, `click --ocr --text …` clicks it, and flows can check
  drawn text with `ocr: true`.
- **Coordinate grids:** `screenshot --grid 100` labels window coordinates
  for canvas apps.
- An element that Chromium lists twice now counts once; variables can use
  other variables in flows; launches that never complete time out.

## 0.2.0

Flows, recording and CI.

- **Flows:** YAML files of steps with expectations, run with `macos-harness
  flow run`. Setup, steps and a teardown that always runs; `${variables}`;
  `expect` checks for values, state, visibility and counts, retried until
  they hold; `only_if` guards so cleanup only touches what a flow created.
  Failures save a screenshot, the UI tree, the step log and, with
  `--record failures`, a movie; `--junit` writes a report for CI.
  `flow check` validates files without running them.
- **Export:** `flow export <session>` turns an agent's journal session into
  a flow. Text the agent typed becomes `${text_N}` variables to fill in,
  because the journal never records it.
- **Recording:** `record start/stop` captures one app's windows (nothing
  else) to a movie; `record frames` pulls stills out. MCP agents get a
  `record` tool.
- **Run-scoped policy:** a flow (or any connection) can add blocked or
  read-only apps on top of your policy for its own requests, never remove
  any.
- **Real input reaches more of the screen:** targets scrolled out of view,
  or past the edge of the display, are scrolled into view first, with the
  real wheel when an app offers no other way (SwiftUI). Visibility now
  accounts for every scroll area around an element.
- Selectors find items in open context menus; `role: window` matches a
  window by its title; quitting an app that isn't running succeeds.
- The journal keeps one session per agent process and the request details
  export needs, still without typed text or launch secrets.

## 0.1.0

First public release. macOS Harness lets coding agents (Claude Code, Codex, pi
and others) see and operate macOS apps.

- **See:** `apps`, `windows`, `snapshot` (the accessibility tree as refs with
  click points), `find`, `screenshot` (one window, optionally labeled or
  cropped) and `menu`.
- **Act through accessibility**, without moving your cursor: `press`,
  `set-value`, `type`, `key`, `focus`, `select`, `increment`, `decrement`,
  `scroll-to`, `menu-select`, `window`, `launch`, `quit` and `wait`. Every
  action reports what changed.
- **Real mouse and keyboard** when accessibility can't do it: `click`
  (including right-click menus), `hover`, `drag`, `scroll`, `type --real` and
  `key --real`, behind guard rails: one agent at a time, waits while you type
  or move the mouse, stops if you touch the mouse, cursor put back.
- **You stay in charge:** a menu bar panel shows which agent is driving what;
  stop one agent or all of them (also ⌃⌥⌘.); each new agent asks for your
  approval once.
- **Policy file** to block apps or make them read-only, and a **journal** of
  every agent request (typed text is never recorded).
- **Agents:** an MCP server (`macos-harness mcp`), `macos-harness setup
  claude|codex|pi`, and a skill for pi.
- Every command takes `--json`.

Requires macOS 15 or later.
