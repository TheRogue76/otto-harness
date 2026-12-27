# Known limitations

## Platforms

- macOS 15 or later, on Apple silicon or Intel, or a Linux desktop under Wayland (GNOME,
  KDE Plasma, Sway and other wlroots compositors); X11 sessions aren't supported, and
  there's no Windows version. What differs on Linux is in [Linux](linux.md#what-works).
- Agents drive the Mac you're using; there's no virtual-machine mode that keeps them off
  your desktop.
- Windows on a second display and full-screen windows work like any other. A window
  across two displays is only drawn on the one holding most of it (while each display has
  its own Spaces, the default), so the real mouse can't reach the rest; move it onto one
  display. Recordings show only that display.
- In a full-screen window, moving the pointer to the top slides the menu bar and title bar
  down over the window's top edge, where real clicks can hit them instead.
- Windows on a Space (desktop) that isn't showing: reading, accessibility actions,
  screenshots and background clicks, scrolls and keys reach an app's main or focused window
  there, or a window read before it moved; the real mouse and keyboard don't, and a
  background window nothing has read can't be reached until its desktop shows
  (`launch activate` switches to it).
- With Stage Manager, windows in the strip are drawn as thumbnails: `look`, `press`
  and background clicks still reach them, real input brings them to the stage first, and
  pictures and text recognition need them brought forward (`window activate`).
- There's no way to reset an app to a clean state between checks; flows clean up after
  themselves with teardown steps.

## Mac apps

- Hovers, drags, swipes, long presses and clicks with modifier keys always use the real
  mouse: your cursor moves (it's put back after) and the app comes to the front. They wait
  for you to be idle.
- Clicks and scrolls go to a window in the background only where the app accepts them.
  Text fields, text views and sheets ignore background clicks, so clicks there use the real
  mouse. Elsewhere, a background click that shows no effect isn't retried with the real
  mouse (it may have worked out of sight); the result says so, and
  `click real <el>` repeats it. Background clicks use private
  macOS functions that a future macOS could remove; the real mouse would then be used.
- Some apps ignore background keystrokes; `type real "<text>"` and `key real <keys>` send real ones,
  which need the app in front. Secure Input (a password field with focus anywhere) blocks
  synthetic typing entirely.
- Electron, Chrome and other Chromium apps hide most of their accessibility tree; the
  harness switches it on, but some apps need relaunching with
  `--force-renderer-accessibility` (`launch` adds it to Chromium browsers and CEF apps
  itself). On Linux that is no longer needed for Chrome and Electron apps. Canvases and images have no tree: text recognition and
  points read off a picture are the only way in. On the Mac, text recognition leaves out a lone
  digit, such as a counter standing by itself.
- `go` and `open` work in Safari and in Chrome and the browsers made from its source. Firefox is
  refused, and so is a window without an address bar, such as a web app's; `launch <url>` opens an
  address there. A minimized window loads nothing until it is restored.
- A Chromium or Electron window that other windows cover completely is throttled by
  Chromium, so clicks and scrolls sent in the background show late or not at all. Apps
  the harness launches are started with that turned off; apps you started yourself
  aren't.
- A change to an element scrolled out of view only shows as a `changedOutOfView` notice,
  and apps that list only what's on screen (Catalyst, like iOS) don't show it at all. A
  background click whose only effect is there reads as unconfirmed: it isn't repeated, in
  case it worked, so repeat it with `click real <el>` if it didn't take
  ([#32](https://github.com/TheRogue76/otto-harness/issues/32)).
- Refs last as long as the app and the helper; after either restarts, look
  again.
- Key combinations follow the Mac's keyboard layout; typed text doesn't depend on the
  layout.
- System dialogs and permission prompts are reported, never answered.

## iOS Simulators

- Simulators only, with Xcode 27 or later; physical iPhones and iPads aren't supported.
- The tree comes through Device Hub, which only sees simulators that were running when it
  started and shuts them all down when it quits.
- iOS lists only what's on screen, and the bridged tree lags the screen by 1–4 s. Finding
  an element further down a list means paging to it, for up to 35 s.
- Taps, long presses, swipes and drags use the real mouse in Device Hub's window.
- Keys and real typing use US key positions; `type` refuses characters a US keyboard can't
  type and suggests `set`.
- `launch` and `quit` are for apps on the Mac; use `device launch <app id>` and `device quit <app id>`. Creating, erasing
  and deleting simulators is left to you.
- On a heavily loaded Mac, Device Hub can drop Home presses.

## Android

- Every read of the screen takes 2–3 s; a tap takes about 5 s end to end.
- `type` sends plain ASCII only.
- `hover` and right-clicks aren't available (a right-click becomes a long press); `menu`,
  `window`, `launch` and `quit` don't apply (`device launch <app id>` and `device quit <app id>` do).
- `location` works on emulators only; recordings stop after three minutes.
- Creating, wiping and deleting emulators is left to you; phones are never started or
  stopped.
