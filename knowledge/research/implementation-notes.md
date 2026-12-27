---
type: Platform Constraint
title: Platform quirks the code works around
description: macOS, AppKit, accessibility and Swift behaviours that shaped the code but aren't visible in it, collected when code comments were removed.
tags: [macos, accessibility, appkit, swift, gotchas]
status: stable
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-06T19:30:00Z }
stale_after: 2027-10-06T00:00:00Z
---

The code carries no explanatory comments (see AGENTS.md), so the reasons
behind its less obvious choices live here. Behaviour found during
acceptance runs is in the [M1](/research/m1-acceptance.md),
[M2](/research/m2-acceptance.md) and [M3](/research/m3-acceptance.md) write-ups.

# Accessibility

- **Attribute names are string literals.** The `CFSTR` constants
  (`kAXTitleAttribute` and friends) don't import cleanly under Swift 6
  strict concurrency, so `AX` spells names out (`"AXTitle"`).
- **Batched reads report missing attributes as errors, not nil.**
  `AXUIElementCopyMultipleAttributeValues` returns an `AXValue` of type
  `.axError` for each attribute an element lacks; `AXReader` treats those as
  absent.
- **The intersection of two rectangles that don't meet has an infinite
  origin.** `CGRect.intersection` gives `CGRect.null`, whose x and y are
  `inf`, and JSON can't hold that. A listing of an element outside its window
  failed with `EncodingError` for this reason, not for a frame an app
  reported. `TreeShaper.makeNode` leaves out any frame that isn't finite, and
  `visiblePart(in:)` gives nil where nothing shows.
- **Window IDs need a private call.** `_AXUIElementGetWindow` (private, but
  stable for years) maps an AX window to its `CGWindowID`. Matching by frame
  and title instead fails for identical windows. An ID of 0 means it isn't a
  real window (Finder's desktop is one).
- **`AXSelectedText` insertion can land late.** Some apps apply it a beat
  after the call returns, so `type` polls the value (5 × 40 ms) before
  falling back to key events; otherwise the text would be typed twice.
- **An app pressing its own controls through AX runs their handlers on
  the calling thread.** The helper pressing its own status item ran the
  `@MainActor` toggle off the main thread and crashed (Swift's isolation
  check traps), so actions refuse the helper's own windows and extra.
- **A fixture quit can time out right after a reinstall** (2026-11-05). In
  two full runs of the Mac flows straight after `scripts/build-app.sh dev
  --install`, `menu-extra.yaml`'s setup `quit: Harness Fixture` waited out
  its 5 s for a copy left from `menu-extra-overflow.yaml`; six later runs
  didn't. The fixture has nothing to save, so both extra flows force their
  quits.
- **macOS 27 hides extras behind « when the menu bar is full** (seen on
  macOS 27.2, 2026-11-05). MenuBarAgent adds an extra with identifier
  `menu-bar-overflow-indicator` ("Show Hidden Menu Bar Items"); the hidden
  extras vanish from their apps' `AXExtrasMenuBar`. `AXPress` on it shows
  them (in MenuBarAgent's full-width bar, over the app's menus), renames it
  "Hide Menu Bar Items" and adds `-expanded` to its identifier; pressing
  again hides them. They hide again by themselves when the front app
  changes. While they show, `AXUIElementCopyElementAtPosition` at a revealed
  extra can return a hidden extra of another app, while the window list has
  nothing there but the menu bar, and a real click there reaches the
  revealed one. `AXPress` on MenuBarAgent's stand-in button for an app's
  extra does nothing ([#113](https://github.com/TheRogue76/macos-harness/issues/113)).
- **macOS 27 moves the system's menu bar extras to MenuBarAgent.** Each
  `AXMenuBarItem` sits inside an `AXGroup` (a SwiftUI hosting view) in its
  `AXExtrasMenuBar`, and their panels are layer-101 windows of Control
  Center (Notification Center for the clock), listed by AX as `AXWindow`
  with subrole `AXSystemDialog` only when the extra was pressed with
  `AXPress`, not `AXShowMenu`.
- **Some windows don't support `AXRaise`.** Calculator's SwiftUI window
  on macOS 27.2 answers it with -25205 (`kAXErrorAttributeUnsupported`)
  even though making the app frontmost brings it forward, so `window
  activate` falls back to setting `AXMain` and `AXFocused` and checks the
  app's focused window rather than failing.
- **Background clicks need the point inside the window.** Events posted with
  `SLEventPostToPid` reach SwiftUI and Chrome only when
  `CGEventSetWindowLocation` gets the window-relative point; the screen point
  does nothing on macOS 27.2. Wheel events reach AppKit only when also posted
  with the public `CGEvent.postToPid`. Making a window key without raising it
  redraws its title bar, so the background route compares pictures taken
  after that, or every click would look like it changed something. These
  events don't reset the system's idle counters (`leftMouseDown` stayed
  idle after one), so they aren't mistaken for the user's input. See
  [S9](/research/s9-background-clicks.md).
- **Menu shortcuts for special keys** arrive as private-use characters
  (U+F700–F72D: arrows, home, end, page up and down, forward delete) or
  control characters (return, escape, tab, delete), which `MenuService`
  maps to their symbols.

# AppKit and processes

- **A child started with Foundation's `Process` is a background job.** It
  gets a process group of its own, so if it inherits the terminal as stdin
  and touches it, the kernel stops it (SIGTTIN or SIGTTOU, state `T` in
  `ps`) and whoever waits for it waits forever. `setup claude` hung that way
  on `claude mcp add`, which works when typed in a shell because it's then
  in the foreground. Children get `/dev/null` as stdin (`CommandRunner`,
  flow `shell` steps, `build`'s tools) and `setup`'s a time limit too
  ([#52](https://github.com/TheRogue76/macos-harness/issues/52)).
- **A locked screen hides every app window.** Accessibility lists no
  windows, launched apps never show one, and the lock screen's password
  field turns Secure Input on. `CGSessionCopyCurrentDictionary()` says so
  (`CGSSessionScreenIsLocked`; `kCGSessionOnConsoleKey` false after a
  switch to another user), so window lookups, real input and `doctor` say
  the screen is locked instead of that the app has no windows, and `launch`
  stops waiting for a window.
- **Light mode for one app on a dark system:** the launch arguments
  `-AppleInterfaceStyle Light` change nothing (TextEdit stayed dark);
  `-NSRequiresAquaSystemAppearance YES` makes it light, for AppKit and
  SwiftUI apps alike. Dark is `-AppleInterfaceStyle Dark` (with
  `-NSRequiresAquaSystemAppearance NO` for apps that opt out of dark
  mode); not checked on a light system. `-AppleLanguages (fr)` gave
  TextEdit French menus.
- `NSWorkspace.openApplication` right after the same app quit (a flow's
  teardown quits it, the next flow's setup launches it) can hand back the
  old process, which is gone a moment later; seen once on GitHub's Intel
  macOS 26 runner. `launch` tries again, up to three times, half a second
  apart, when the process it got back has already ended.
- **`NSRunningApplication.isActive` is false for every app** when read
  inside an accessory (menu bar) app like the helper.
  `NSWorkspace.frontmostApplication` is reliable.
- **`apps` always lists the frontmost app**, even a background-only
  process: one showing a system dialog is often what's frontmost.
- **Window counts don't need Screen Recording.** The window list hides
  titles without it, but not owners or bounds. Windows under 50 pt on a side
  are invisible helper windows and aren't counted.
- **`$HOME` can't be trusted.** Agent sandboxes sometimes override it, so the
  harness reads the home directory from the user database.
- **Unix socket paths are limited to 104 bytes**, so a very long home
  directory moves the socket to a per-user directory under `/tmp`.
- **A leftover socket file** from a crashed helper is removed at start; one
  that still accepts connections means another helper is running.
- **The helper answers a connection's requests one at a time, in order.**
  When the client stops waiting for a reply, the helper still finishes
  that request, and its reply arrives before the next one's. The client
  remembers the requests it gave up on and skips their replies instead of
  failing the next request; see [S7](/research/s7-simulator-window.md).
- **Install replaces app bundles whole.** Overwriting a signed binary in
  place can leave macOS with a stale code signature for the file, and the
  new binary gets killed at launch.
- **Key codes used to follow the US ANSI layout.** Since
  [#15](https://github.com/TheRogue76/macos-harness/issues/15) `key` finds
  printable keys through the current layout; see Keyboard layouts below.
- **Real scrolling goes in steps of about 40 px**, 16 ms apart, so apps
  animate as they would for a trackpad instead of jumping.
- **The cursor can jump back to where it rested in the middle of a step.**
  On GitHub's runners, starting a drag-and-drop session put the cursor
  back where it sat before the step's posted events (where the last warp
  left it), and the drag stopped as if the user had moved the mouse. The
  idle counters can't tell during a gesture, since our own events reset
  them every 16 ms, so the cursor check only blames the user for a place
  that no posted event, no lag behind them and no such return explains;
  see [the analysis](/research/ci-drag-stops.md).
- **Replies don't wait for on-screen feedback.** The router answered only
  after its observer had recorded the activity, which on the main thread
  also drew the window marker, ripple and driving panel. On CI's slow VMs
  that added up to 3 s to a request, and the iOS flow's slow simulator
  steps started passing the client's timeouts. The journal entry and claim
  renewal still happen before the reply; the activity log and overlays
  follow it.
- **Touching the menu bar icon closes other apps' open menus.** Setting
  the attention dot's `isHidden` on every activity update, even to the
  value it already had, made the menu bar redraw, and a right-click's
  context menu in another app closed within 5 s, before an agent could
  choose from it. The dot is set only when it changes.
- **An overlay that joins all Spaces shows on every Space.** The old window
  outline was a floating panel with `canJoinAllSpaces`, so it was drawn over
  a full-screen app (or whatever was in front) even when the agent's window
  was behind it or on another desktop. The marker now sits at the normal
  level instead.
- **`NSWindow.order(.above, relativeTo:)` works with another app's window
  number** at the same level: the marker lands directly above the agent's
  window in the window server's list, under anything in front of it. When
  that window isn't on the current Space, the order goes to the top instead,
  so the marker checks first.
- **Only the window server's on-screen list knows the current Space.**
  `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` leaves out windows that
  are minimized, hidden or on another Space; ScreenCaptureKit's `isOnScreen`
  reported a window on another desktop as on screen.
- **Borderless panels are pushed below the menu bar.** AppKit's
  `constrainFrameRect` moved the marker 36 pt down for a window at the top
  of the screen, so overlay panels return the frame unchanged.
- **Window corners on macOS 27 measure about 16 pt** (TextEdit, Finder and a
  SwiftUI window all fit 16.5 pt); the marker measures each window from a
  capture of its top-left corner without the shadow.
- **A `ScrollView` keeps the panel's natural height.** Wrapped in a vertical
  `ScrollView`, the Control Tower's `NSHostingView.fittingSize` is still its
  content's full height (the settings page stays 931 pt on macOS 27), so the
  panel wraps every page in one and caps only its frame at the room under
  the icon, where the page then scrolls. `.scrollBounceBehavior(.basedOnSize)`
  keeps a page that fits from bouncing.
- **Listing the system's windows costs as much as a picture.**
  `SCShareableContent` takes about 16 ms on an M3 Pro, as long as a
  480-pixel capture, so pictures taken in a run (the pixel watch, `wait
  --ocr`) keep a window's `SCWindow` and the displays for 2 s. A kept
  `SCWindow` captures the window as it is now. It is used only while
  `CGWindowListCopyWindowInfo` (0.1 ms) still lists the window where it
  was drawn and the window keeps the frame it was resolved with; a capture
  with it that fails looks again once, so a closing window gives the error
  it always did. Measured in the [Skyfall comparison](/research/skyfall-comparison.md).
- **The pixel watch's length depended on how long a look took.** It ends at
  the first look without a change 0.5 s or more after it began, looking
  every 150 ms, so halving a look from 33 to 16 ms added a fourth round to
  most watches and made `key tab` about 190 ms slower. The wait before a
  look stops at 0.5 s, so no look starts after it.
- **Recognized text is kept by the picture's bytes.** A SHA-256 of the
  CGImage's data with its layout (1.6 ms for 880×1296 pixels) keys what
  Vision read; the query is matched again each time, since a line's part
  has its own box. The `VNRecognizeTextRequest` is kept with its results.
  `wait --ocr` adds the reused reading's time to its pass, which decides
  whether another pass fits before the timeout.
- **An image read from a file is read when it's first drawn, not when
  it's made.** `CGImageSourceCreateImageAtIndex` with no options hands
  back an image that still needs the file, so one read from a
  temporary file that is then removed fails later with "can't encode
  PNG". A simulator's screenshot survived only because shrinking it
  redrew it first; at full size, whole or cropped, it didn't (2.3.0's
  `screenshot --max-size 0` on a simulator, and then an element's
  picture once those stopped being shrunk first). The option
  `kCGImageSourceShouldCacheImmediately` reads it while the file
  exists. Found on the Mac in
  [otto live's step 6](/design/live.md).

# Keyboard layouts

How `key` maps combinations is in [actions](/design/actions.md); these are
the API facts behind it, checked on macOS 27 with the installed layouts
(the selected input source left alone).

- **Apps recompute a key event's characters.** A `CGEvent` made from a key
  code gets a Unicode string at creation, but `NSEvent(cgEvent:)` ignores
  it unless it was set with `keyboardSetUnicodeString`: key 18 with Shift
  set afterwards reads "!" in `characters` while the event's own string is
  "1". So background and real key events must carry the key code the
  receiving app's layout puts the character on, and typed text, which sets
  its string, doesn't depend on the layout.
- **`charactersIgnoringModifiers` drops ⌘ but `characters` doesn't.** For
  ⌘⇧ and key 18 on US, `characters` is "1" (the layout's ⌘⇧ layer) and
  `charactersIgnoringModifiers` is "!".
- **Layouts have their own ⌘ layer.** Dvorak – QWERTY ⌘, Russian and Greek
  type QWERTY letters with ⌘ held (⌘ plus key 6 types z), so combinations
  with ⌘ search that layer (`UCKeyTranslate` with `cmdKey >> 8`) before the
  plain one. US's ⌘⇧ layer keeps unshifted characters ("1", "z"), and
  French AZERTY needs Shift for digits even with ⌘.
- **`kUCKeyTranslateNoDeadKeysBit` is a bit number, not a mask.** Passing
  it as the options (0) leaves dead keys on, and a dead key then types
  nothing; pass `kUCKeyTranslateNoDeadKeysMask` to get its accent instead
  (German ^ and ´).
- **The keyboard type moves keys.** `UCKeyTranslate` takes the physical
  keyboard type (`LMGetKbdType()`), and ISO keyboards swap what keys 10
  and 50 type. The table is cached per input source and keyboard type;
  tests pass 40 (ANSI) so they don't depend on the Mac.
- **Text Input Sources calls belong on the main thread.** The header says
  the API isn't thread safe and UI apps must call it there, so
  `KeyLayout.current()` and `installed(_:keyboardType:)` are `@MainActor`
  (a quick off-main call in a command-line tool didn't crash, but the
  helper is a UI app).
- **`TISCopyCurrentKeyboardLayoutInputSource`** gives the layout an input
  method types with, so Japanese or Chinese input still has a table.
  `TISCreateInputSourceList` with `includeAllInstalled` finds layouts the
  user hasn't turned on, which is how the tests load German, French,
  Dvorak and Russian without touching the user's settings.
- **Not verified on a real non-US layout:** that every app takes ⌘⇧ plus
  the &/1 key as ⌘1 on AZERTY, and how apps with "Automatically switch to
  a document's input source" on pick the layout; switching layouts wasn't
  allowed while another session used the Mac.

# Apps and environments

- **SwiftUI scroll areas expose no scroll bars and no `AXScrollToVisible`**
  on their content, so only the real wheel scrolls them.
- **GitHub's macOS runners have a small screen** (the fixture's lower half
  sat under the Dock and past the bottom edge); CI hides the Dock.
- **A server on 127.0.0.1 still triggers the local network prompt** for
  Python, and the prompt blocks real input until answered.
- **Messages and FaceTime ignore a quit request at their sign-in screens.**
- **CEF apps (Spotify) ignore `AXManualAccessibility` and
  `AXEnhancedUserInterface`**; only `--force-renderer-accessibility` at
  launch builds their tree. Electron apps honor `AXManualAccessibility`.
- **Chrome shows its toolbar and tabs to any client but builds its pages'
  tree only after `AXEnhancedUserInterface`** (Chrome 157, macOS 27.2): with
  `AXManualAccessibility` alone, a page stayed absent from the tree for more
  than 4 s; `AXEnhancedUserInterface` brought it within 2 s. Chrome's own
  toggles in chrome://accessibility don't survive a restart. So the helper
  judges a browser by its web area, not its node count.
- **Chromium trees reach some elements by two paths**, so searches and
  snapshots de-duplicate by element identity.
- **Device Hub's bridged iOS tree** reports positions in only the newest
  view showing a simulator, lists elements scrolled out of view with
  positions off the screen, serves only simulators that were running when
  Device Hub started, and lags the screen by seconds; quitting Device Hub
  shuts its simulators down. Target resolution, `sim boot` and the waits
  around simulator actions are shaped by this; see
  [S7](/research/s7-simulator-window.md).
- **Android list rows are recycled**, so an Android element's identity
  includes its text as well as its place and resource ID; see
  [Android targets](/design/android.md).
- **`wm size` doesn't follow rotation**; the Android screen size comes from
  `dumpsys window displays` (`cur=`).
- **Emulators are started through `/bin/sh` with `nohup … &`** so they
  outlive the helper that started them.
- **LaunchServices can list Device Hub with process ID -1** (Xcode 27.0),
  even as the frontmost app, so the harness finds its process by
  executable path and maps that entry to it in frontmost checks.
- **Key events reach a simulator only after a real click on its screen**,
  and by key code alone, so simulator typing sets AX values and key codes
  follow a US map.
- **Opening an app can never complete** (a second Chrome on GitHub's
  runner); `launch` waits for the system with a deadline from a main-actor
  task, because the launch configuration can't leave the main actor.
- **Each Claude Code session is its own process.** The Claude desktop app
  starts a `claude` process per Code session with the session's folder (a
  worktree for most) as its working directory, read with `proc_pidinfo`
  and `PROC_PIDVNODEPATHINFO`; every session shares one signing identity,
  so only the process tells them apart.
- **Test apps started from an agent's shell need a bundle.** LaunchServices
  credits an unbundled GUI process started by Claude Code to Claude.app, so
  it shows up under Claude's name; wrapping it in a minimal `.app` and
  starting it with `open` gives it its own name.

# Swift

- **Swift 6.2 wants `SendableMetatype` spelled out** when handlers capture a
  method's metatype in `@Sendable` closures; `RPCMethodBase` adopts it under
  `#if compiler(>=6.2)`.
- **Connection threads block, concurrency threads don't.** Each socket
  connection has its own thread, which waits on a semaphore while the
  handler runs in a `Task`. Blocking a Swift concurrency thread that way
  could starve the pool.
- **Tests must not block on sockets from async code.** A blocking client
  call inside an async test holds a concurrency thread; on a small CI runner
  the server's handlers then have none left and every call times out. The
  server tests run their clients on plain threads. Locally,
  `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test` (a one-thread pool)
  reproduces the starvation; on CI's Swift 6.0 that setting hangs the whole
  test run, so CI doesn't use it.
- **CI's compiler is older than a local one.** 1.x built with Xcode 16
  (Swift 6.0, macOS 15 SDK). Since the Linux work (October 2026) the tools version is 6.2 and
  code uses the `unsafe` keyword, so the macOS 15 jobs select the runner's
  newest Xcode 26; the macOS 26 runners use Xcode 26.6 (Swift 6.3), still
  older than a local Swift 6.4. An older compiler times out on long `??`
  chains and ternaries the newer one handles, and Xcode 16's SDK lacked Sendable annotations on ScreenCaptureKit
  types (hence `@preconcurrency import` in the thumbnailer) and treats more
  AppKit properties as main-actor only (`NSWindow.windowNumber`). A local
  Xcode 27 build passes either way, so find the risky expressions before
  pushing with `swift build --scratch-path .build/slowcheck -Xswiftc
  -Xfrontend -Xswiftc -warn-long-expression-type-checking=25`: anything it
  flags (a big array literal of tool definitions at 50 ms, an activity
  summary built from four `??` and a `.map`) is worth splitting. In October
  2026 such a summary failed CI on macOS 15 for six commits in a row before
  anyone looked, so check CI after every push.
- **Observation reports a change before the new values land.**
  `withObservationTracking`'s `onChange` runs as a property is about to
  change, so the menu bar controller re-lays out from a main-actor task
  (which runs once the values have landed) and re-arms the tracking there.
  It touches every property the panel shows, so any of them changing counts,
  as Combine's `objectWillChange` used to. Assignments in an `@Observable`
  class's `init` don't run `didSet`, so the settings model doesn't re-save
  what it just loaded.

# Linux

- **Foundation's `Process` reports an exit late.** On Linux it learns that
  a child exited through a socket the child inherits, so the termination
  handler and `isRunning` wait until every program the child left running
  in the background has exited too, even when the output goes to a file.
  `CommandRunner` instead watches `/proc/<pid>/stat`: an exited, unreaped
  child is in state `Z`, and field 52 holds its raw wait status. The last
  field ends in a newline, so split on whitespace. For the same reason a
  program meant to keep running, like the emulator `android boot` starts,
  is launched directly and not waited on: through `sh -c "nohup … &"`, the
  wait for `sh` never ended, because the emulator holds the socket, and
  `android boot` hung after Android had booted.
- **GTK 4's accessibility, as AT-SPI sees it.** `AccessibleId` holds the
  widget's builder ID (`calc_7_button`), which is what `--id` matches, in
  GTK 4.22 (Ubuntu 26.04) but not 4.14 (Ubuntu 24.04), where elements have
  no identifiers; so CI's desktop job runs in an Ubuntu 26.04 container. The
  Action interface lists the action groups a widget can reach (`win.close`,
  `clipboard.copy`), not only its own actions, so names with a dot are left
  out. Pages of a stack that aren't showing stay in the tree without the
  `showing` state, so trees keep only showing elements. Just after an app
  starts, its cache holds only the elements something has asked about, so
  when an element counts more children than the cache lists, the tree is
  walked instead, which creates them. A button's label is also a child text element, as on macOS.
  `Component.GrabFocus` answers `NotSupported`, so `focus` on text sets
  the caret instead; other elements can't be focused on request. Nothing
  reports the `focused` state while the app's window isn't active, so
  `type` without an element only finds a field in the active window.
- **A GTK 4 check button has no accessibility action**, unlike buttons,
  toggle buttons and switches, so it can only be clicked; the fixture's
  toggle is a switch, as SwiftUI's is.
- **GTK 4's menus, as AT-SPI sees them.** A `GtkMenuButton` has no action;
  the toggle inside it does, so `press` falls through to an element's one
  pressable child. Its popover menu sits inside the button and exists
  only while open (the toggle is on), and while open GTK names the button
  after its label and its menu together ("More More"), so menu buttons are
  titled by their label text. Menu items have no name of their own: a
  "labelled by" relation (type 2) points at a label whose name is empty
  and whose text comes from the Text interface. A popover menu bar's items
  have no action at all. For about two seconds after a popover opens, GTK
  answers slowly (its cache reply takes 0.7 s and other calls 2 s), so
  menus are waited for, and windows' and containers' actions, only ever
  GTK's action groups, aren't asked for.
- **Status icons are D-Bus all the way.** The watcher lists entries as
  `service@/path` (Ayatana's) or a bare `org.kde.StatusNotifierItem-<pid>-<n>`
  name, whose object is `/StatusNotifierItem`. Without a watcher (the
  headless desktop) icons still own those names, so they're found by
  listing names too. Menus are DBusMenu layouts (`(ia{sv}av)`) whose
  labels carry mnemonic underscores; `AboutToShow` first lets a menu
  built on demand fill in.
- **A launched GTK window reaches the cache empty.** It's listed before its
  contents, so `launch` waits until the window has children in a read.
  When only part of the cache is missing (after a popover opens, say), only
  the elements below the gaps are walked.
- **Apps started with Foundation's `Process` inherit a blocked signal
  mask** on Linux: Dispatch's worker threads block nearly every signal, and
  the child keeps the mask, so the app ignored SIGTERM (and would never see
  SIGCHLD). `launch` uses `posix_spawn` with an empty mask, default
  handlers, its own process group and every other descriptor closed
  (`posix_spawn_file_actions_addclosefrom_np`).
- **A headless `gnome-shell` starts a whole session**: Files, Evolution's
  services and the keyring daemon, which reads the real keyring folder. The
  headless desktop runs plain `mutter --headless` instead. With no active
  window there, the target window is a showing modal one before the first,
  and a hidden GTK window can stay in the tree at 0×0, so windows without
  a size are passed over.
- **Wayland on wlroots.** Headless Sway's renderer offers capture buffers
  as `BG24` (24-bit BGR888, three bytes a pixel), not only the 32-bit
  formats, so the capture reads 24- and 32-bit DRM layouts; fourcc
  names list channels from a little-endian word's top byte, so memory
  holds them in reverse. Sway's IPC gives each window's container `rect`
  and its `window_rect` inside it; their sum is where the content is,
  and AT-SPI's window coordinates line up with it. The foreign-toplevel
  protocol has no pid or position, which is why windows come from the IPC.
- **GNOME's pieces, as the harness uses them.** A portal method returns a
  request object, and the answer comes later as its `Response` signal, so
  the harness subscribes to the request's path (derived from its unique
  name and a token it picks) before calling. A non-interactive screenshot
  needs the `screenshot` permission (table `screenshot`, app ID empty for
  host apps), which GNOME asks for once; a headless session gets it set in
  its own permission store. The extension's frame rectangles line up with
  AT-SPI's window coordinates, title-bar buttons included. Newly installed
  extensions need a log out and in on Wayland. A headless `gnome-shell`
  needs the system bus and logind (its login manager, backgrounds and
  time limits connect to them during start-up), so it runs on a desktop
  machine but not in a plain container; it also registers with GDM and
  watches the user's login session, read-only.
- **GNOME's RemoteDesktop portal.** Absolute pointer moves go through a
  screencast stream and need someone reading it (they're dropped
  silently otherwise), so the harness asks for devices only and moves
  relatively: far up and left first, where the pointer stops in the
  layout's corner, then by the point's offset, which lands exactly (GNOME
  doesn't accelerate them). Scrolling is smooth (`NotifyPointerAxis`), but
  GNOME hands it to GTK 4 as touchpad scrolling: one event that carries the
  distance and `finish` together moves nothing, and `finish` right after the
  distance starts GTK's kinetic coasting. So the distance goes in small
  pieces 8 ms apart, then `finish` alone 200 ms later, when the speed has
  fallen to nothing. How far an app moves for each unit sent is the
  toolkit's affair; see the next point. Found on a real session (2026-11-05); a headless one
  can't approve input. Keys go as keysyms (`NotifyKeyboardKeysym`),
  and Mutter picks the key and Shift level from the user's layout. The
  portal answers `Start` only once the user has, so the call gets the
  whole timeout. Its dialog's "Allow Remote Interaction" switch is off
  until turned on, and Share stays disabled until it is. In a headless
  GNOME Shell the session starts but its input reaches no app, and the
  screencast part needs PipeWire running in the session.
- **Every toolkit scrolls its own distance for the same event.** Points
  moved for each unit of a Wayland touchpad scroll, measured on Sway, KWin
  and GNOME (2026-12-27): GTK 4 2.5, Chrome 12, Firefox 4, Qt 6 widgets
  about 6 (a `QScrollArea` 6, a list by pixel 5.4), and GTK 3 the height of
  the view to the power ⅔, divided by 10 (8.4 at 773 points, 5.2 at 373).
  `ScrollScale` divides by these, by the toolkit name an app gives
  accessibility; an unknown one gets 5. A distance then lands within 5% in
  the first three and GTK 3. Qt Quick wasn't measured.
  - **A big wheel turn in one event is something else again**: GTK takes
    each step as the view's height to the power ⅔ (1,684 points for a
    `scroll down 300` once), and Chrome moves at most one page for each event.
    So on Sway the virtual pointer scrolls as two fingers do.
  - **An X11 window loses the first wheel event** after the pointer enters it
    (Xwayland on GNOME, 2026-12-27): it only tells the app where the wheel
    stands, so 300 points came out as 252. A first event of 0.008 units is lost
    in its place. Chrome also cuts each event down to whole points there, which
    lost 6 of 300, so the others are whole units and a hair (0.004) more. 300
    then comes out as 300 in X11 and Wayland windows.
  - **Chrome's `ScrollToPoint`** (coordinates of the window) moves the box around
    an element until the element is there, to the point, without wheel events and
    whatever keys are down. On the document itself it does nothing, on an element
    with a fixed position it scrolls anywhere, and an element that scrolls by
    itself is scrolled instead.
  - **KDE's portal gets wheel steps.** KWin sends each on as one unit, which
    the same factors fit, except that Firefox reads them as lines, 13.8
    points each. Its smooth scrolling (`NotifyPointerAxis`) goes the other
    way round than GNOME's.
  - **Sway crashes, and every app in it with it**, when a virtual pointer ends
    a scroll (`axis_stop`) in a direction it never scrolled in (Sway with
    wlroots, seen 2026-12-27). So only what was begun is ended.
- **A private headless desktop has to forget the real one before its bus starts.**
  Programs the bus starts get the bus's own environment. With the real
  session's `DISPLAY` and `XAUTHORITY` in it, KDE's part of the portal opened
  its questions on the user's screen once the private KWin had been killed.
  `scripts/headless-desktop.sh` therefore takes the display variables away
  before `dbus-run-session`, not after.
- **No compositor's program is started outside `scripts/headless-desktop.sh`, not
  even for its help or its version.** `kwin_wayland_wrapper` starts KWin whatever
  its options are, takes the next free display name in the real runtime folder,
  and announces it to systemd and D-Bus. The name stays there after KWin has
  ended, and every service started later gets a display that isn't there. Read
  the manual page or the program's strings instead. To check afterwards:
  `WAYLAND_DISPLAY` in `systemctl --user show-environment` has to name a socket
  in `XDG_RUNTIME_DIR` that takes a connection.
- **KWin gives ordinary clients no window list, capture or input.** Its
  Wayland globals have no wlr-screencopy, virtual pointer, virtual keyboard
  or plasma window management for a client without an authorised desktop
  file, so on KDE windows come from KWin scripts (`org.kde.KWin`
  `/Scripting` `loadScript`, then `/Scripting/Script<id>` `run`), which
  can't return a value: each calls back into the helper with
  `callDBus(<unique name>, …)`, so the harness's D-Bus client answers
  method calls on an exported path. Window UUIDs (`internalId`) become
  numbers by hashing. Screenshots and input go through the portals as on
  GNOME.
- **Otto's driving panel sometimes keeps the keyboard focus in KDE**, though a
  guard script (`focusGuard` in `KWinCompositor`) should give it back, so the
  user's window doesn't have it and what they type can't reach it. In headless
  KWin, in two series of 32 `window activate` lines (8 in each of 4 desktops),
  the window was without the focus until the end of the 1.9 s watched after 2
  and 3 of them, and for 25 to 100 ms after the first line in most desktops. In
  Sway it never was, in 6 lines. The compositor's list of windows gave the focus
  to `Driving panel`, of the marker's app, meanwhile. The cause is unknown.
  Having the guard give the focus back again every 20 ms with a `QTimer` didn't
  help (4 of 32), but whether KWin runs that timer wasn't checked. Not tried:
  whether the guard, when it is loaded after the panel has the focus, knows no
  window to give it to; and overlay windows that take no focus at all.
- **Ubuntu's KDE packages are split oddly.** `kwin-wayland` doesn't pull in
  `kwin-common`, which holds KWin's `screenshot`, `screencast` and `eis`
  plugins; without it `org.kde.KWin.ScreenShot2` is missing and the
  RemoteDesktop portal finds no `zkde_screencast_unstable_v1`.
  `xdg-desktop-portal-kde` builds its screenshot dialog even for a
  non-interactive screenshot, and the dialog needs
  `qml6-module-qt5compat-graphicaleffects`, which it doesn't depend on.
  Full Plasma installs have both.
- **`kwin_wayland` has the `cap_sys_nice` file capability**, for realtime
  scheduling, and a container that can't grant it fails to start it with
  "Operation not permitted"; CI removes it with `setcap -r`, and KWin runs
  without realtime priority.
- **KWin checks privileged clients by their desktop file**: it lets
  `xdg-desktop-portal-kde` call `org.kde.KWin.ScreenShot2` and bind
  `zkde_screencast_unstable_v1` only if the portal's executable matches a
  desktop file listing them. In CI's root container that check fails ("The
  process is not authorized to take a screenshot", "zkde_screencast_unstable_v1
  does not seem to be available") though it passes on a desktop, so the
  headless desktop starts KWin with `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1`,
  which covers Wayland protocols only, and
  `KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1`, which the screenshot plugin
  reads for `ScreenShot2` (without it, text recognition's captures failed in
  CI as "The Screenshot portal failed").
- **KWin takes screenshots only while it composites with OpenGL.** With no
  GPU (CI's container) it falls back to QPainter ("Configured compositor
  not supported by Platform"), and `ScreenShot2` then answers every capture
  with `Error.Cancelled` ("Screenshot got cancelled"), which reaches the
  harness as a failed portal request; forcing `KWIN_COMPOSE=Q` locally does
  the same. OpenGL on Mesa's software renderer (`KWIN_COMPOSE=O`,
  `LIBGL_ALWAYS_SOFTWARE=1` for KWin alone) breaks the apps' connections
  ("error in client communication"). So CI's KWin job skips
  `flows/fixture/ocr.yaml`, and on KDE a failed capture says OpenGL
  compositing is needed: a KDE virtual machine without 3D acceleration has
  no screenshots or text recognition (2026-11-05).
- **The clipboard on Linux is data control** (`ext_data_control_v1`, or
  wlroots' `zwlr_data_control_v1` with the same requests): reading needs
  no window. Every transfer hands a pipe across, so the Wayland client
  receives descriptors with `recvmsg` and events take them in order.
  Glibc's module hides `pipe2`, so pipes are made with `pipe` and
  `FD_CLOEXEC`. Mutter has no data control: GNOME's clipboard goes
  through the portal's Clipboard interface inside a RemoteDesktop session
  (`RequestClipboard` before `Start`), with descriptors on D-Bus
  (`NEGOTIATE_UNIX_FD`, header field 9).
- **GNOME's clipboard is tied to the remote desktop grant.** A session
  restored from a token saved without the clipboard comes back with
  `clipboard_enabled` false, so the harness drops that token and GNOME asks
  once more. The types arrive in `SelectionOwnerChanged` just after
  `Start`, so reads wait for them. The pipe `SelectionRead` hands over is
  non-blocking: reading it at once gets `EAGAIN`, and closing it then makes
  Mutter log "Broken pipe", so pipes are made blocking first. What the
  harness puts on the clipboard lasts only as long as its session, which
  closes after 30 s unused, so on GNOME `paste` types instead of borrowing
  the clipboard: putting the user's copy back would lose it when the
  session ends.
- **KWin 6.6 garbles clipboard types that data control sets.** Apps (GTK,
  `wl-paste`) see a garbage MIME type for what `wl-copy` or the harness put
  on the clipboard, though data control clients see the right ones, so a
  check from the harness's side can't tell; reading what apps copied works.
  On KDE `paste` types the text instead and says so (`pasteTyped`), as on
  GNOME.
- **Lock and idle on Linux.** A session is locked when logind's
  `LockedHint` says so (`/org/freedesktop/login1/session/auto`, which
  resolves to the user's display session even from a systemd user
  service) or the desktop's screensaver does (`org.gnome.ScreenSaver`, or
  `org.freedesktop.ScreenSaver` at `/ScreenSaver` on KDE). How long since
  the last input comes from Mutter's `org.gnome.Mutter.IdleMonitor`
  `GetIdletime` on GNOME, and from `ext_idle_notifier_v1` on Sway and KWin,
  which only says idle or resumed, with a timer that starts when the
  notification is made (so the first check after the helper starts waits
  up to 1.5 s). Both count the harness's own virtual input as activity, so
  activity within half a second of the harness's own is taken for its own.
  Unlike macOS, the mouse counts as well as the keyboard.
- **Registering an app ID with the portal needs a loadable desktop
  entry.** `Register` fails with "App info not found" unless GLib can load
  `<id>.desktop`, and GLib won't load one whose `Exec` program isn't on the
  portal's `PATH`, so the entry names the CLI by its full path. A freshly
  written entry can take a moment to be noticed, so registering is retried
  for a few seconds after writing one. KDE's GlobalShortcuts dialog is a Qt
  window the harness can read and press once Qt's accessibility is on
  (`QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`, which the headless desktop sets for
  KWin), and `org.kde.kglobalaccel` `invokeShortcut` fires a bound shortcut
  for tests.
- **Recording on Linux goes through GStreamer** (`gst-launch-1.0 -e`),
  started with a clean signal mask so SIGINT reaches it and it finishes the
  file. On Sway the harness grabs the window's part of its output with
  screen copy ten times a second and pipes raw RGBA to `fdsrc !
  rawvideoparse`; closing the pipe ends the file. On GNOME and KDE a
  ScreenCast portal session streams the monitor (`persist_mode` 2, its own
  restore token) and `pipewiresrc fd=3 path=<node>` reads the remote
  `OpenPipeWireRemote` hands over, scaled to the stream's logical size and
  cropped to the window. H.264 needs `x264enc` (or `openh264enc` with
  `h264parse`); without one, only .webm (VP8) and .mkv work. KDE's portal
  skips its screen chooser only when restoring an earlier choice: there's
  no `kde-authorized` entry for screen casting as there is for remote
  control, so a headless KDE session can't record. In the headless desktop
  PipeWire has to be listening before KWin starts, or KWin's screencast
  never connects.
- **A GlobalShortcuts binding lasts one portal session.** After the helper
  restarts (or the user logs in again), `ListShortcuts` in a new session
  is empty, so the shortcut has to be bound again; the desktop remembers
  the user's approval and doesn't ask. The helper keeps a marker in its
  state folder once the user has allowed it, binds again at start only
  then, and `permissions reset` removes the marker. A binding is also gone,
  without a word, when the portal, the desktop's part of it or the shell
  restarts ([what Otto does then](/design/talk-linux.md)).
- **Tray icons on Linux are StatusNotifierItem.** The helper owns
  `org.kde.StatusNotifierItem-<pid>-1`, answers `Properties.Get/GetAll`
  and `Introspect` itself, and registers with
  `org.kde.StatusNotifierWatcher`; the menu is DBusMenu (`GetLayout`'s
  `(ia{sv}av)` tree, `Event` with `clicked`). Icons are looked up by name
  in `IconThemePath`, so the helper writes its SVGs there, flat and in
  `hicolor/scalable/apps`.
- **GTK from Swift.** The panel imports GTK 4 and libadwaita as a system
  library (`CGtk`, through pkg-config; SwiftPM warns that pkg-config's
  `-pthread` flags are prohibited, which is harmless). GTK runs its own
  main loop on the main thread, which Swift's main actor on Linux (the
  dispatch main queue) never gets, so the panel uses no main actor: the
  helper is called on a queue of its own and answers come back with
  `g_idle_add`. Widgets are a `@safe` wrapper over the C pointer, so only
  the binding layer is `unsafe`. Signal handlers are C callbacks with a
  retained box as user data; `notify::<property>` handlers get the
  property's spec before the data, unlike `clicked` and `activate`, and
  reading the wrong argument as the box crashes in `swift_retain`.
- **GTK 4 doesn't map a window with nothing to draw.** A window with no
  background whose content is at opacity 0 never gets a buffer, so the
  compositor never lists it; the marker waits at opacity 0.01 instead.
  Transparency itself needs only the `background` class removed and
  `background: none`; an empty input region (`gdk_surface_set_input_region`
  with an empty cairo region, set again on every map) lets clicks through.
  Setting a region draws nothing, and it only counts from the next frame:
  on GNOME a window that had just been laid out got no other, and took no
  clicks at all, so a frame is asked for after it
  (`gdk_surface_queue_render`).
- **Sway's title bar is outside `rect`.** A container's `rect` is the
  window with its borders; the title bar is `deco_rect` above it, so the
  outer frame is `rect` grown up by the title's height. `for_window` and
  `no_focus` work at run time through IPC, but `for_window … border none`
  fails ("Only views can have borders"), so the border goes with each
  placement instead.
- **New windows take focus on KDE and GNOME**, even a window of a background
  process shown without an activation token, and Mutter can hand it focus
  later than a check right after mapping sees, so a one-off "give focus
  back" isn't enough. A KWin script stays loaded for that (`loadScript`
  with a fixed name, never unloaded; `isScriptLoaded` says whether it's
  there), and the Shell extension watches `notify::focus-window`. KWin also
  places a new window itself just after it maps, undoing a move made at
  once.
- **Linux's `UserDefaults` saves only when asked.** On macOS a value set in
  `UserDefaults` reaches disk by itself; swift-corelibs-foundation keeps it
  in memory until `synchronize()`. The Linux helper is usually killed, not
  quit (a restart, a log-out), so pairings, the saved stops, the settings and
  the ref tag were lost each time until every write called
  `UserDefaults.persist()` (2026-11-05). Found on a real session, where a
  pairing the owner allowed was asked for again after a restart; a stop
  surviving a restart is a guard rail.
- **GTK 4 doesn't implement AT-SPI's `Component.ScrollTo`**: it answers
  false even for a row scrolled out of view, so `scroll-to` and `collect`
  can't move a GTK list without the pointer. Chromium implements it.
- **Sway's `resize set` sizes the container**, title bar and borders
  included, and re-centres a floating window, so `window resize` adds the
  decorations and moves the window back. Sway has no minimizing; the
  scratchpad (`move scratchpad`, then `scratchpad show, floating disable`)
  stands in, and a window there sits on the `__i3_scratch` workspace.
- **Mutter's maximize API changed in GNOME 49**: `is_maximized()` and an
  `unmaximize()` without flags replace `get_maximized()` and
  `unmaximize(Meta.MaximizeFlags.BOTH)`; the extension checks which exists.
- **Capturing one window alone on Linux** (2026-11-05). The portals only
  capture whole screens, so a crop showed whatever was in front of the
  window, the harness's own panel included. GNOME: Mutter's
  `MetaWindowActor.get_image(clip)` gives the window's own pixels, clipped
  to its frame (the frame relative to its buffer rectangle); the Shell
  extension saves it as a PNG with cairo (`import 'cairo'` registers the
  type GJS needs) in the runtime folder. KWin: `ScreenShot2.CaptureWindow`
  (the window's `internalId`, `include-decoration` off) writes raw pixels
  into a pipe passed as a descriptor, then answers with width, height,
  stride and a QImage format (4 to 6 are blue, green, red, alpha in memory;
  16 to 18 red, green, blue, alpha); KWin allows it only to a client it
  trusts, by a desktop file naming the interface, so the helper falls back
  to the portal's crop until packaging installs one. Sway 1.11 offers
  `ext_image_copy_capture` for outputs only, not windows: the harness makes
  its own windows clear with Sway's `opacity` command for the moment of the
  capture, and names other apps' floating windows in front (tiled ones never
  overlap) in a `covered` notice. A capture right after an action first waits
  (up to 0.8 s) for the marker being placed to show, or it would map after
  the harness's windows were made clear and land in the shot. Both window captures skip the portal's
  consent dialog, so they wait until the user has allowed screenshots
  through the portal once.
- **KWin scripts sometimes go unanswered** (2026-11-05). In CI's KWin job,
  and about one run in five locally, the pointer flow failed with "KWin's
  script didn't answer" (a script's `callDBus` reply never arrives) or, fast,
  "KDE doesn't show the window" (the listing script failed, so the window
  list came back empty). The helper retries a script that doesn't answer in
  half the time (every script it runs is safe to repeat), and falls back to
  `Scripting.start()` when running the script's own object fails. A script
  kept loaded made it much worse: #157 had the marker's cover script stay
  loaded 1.6 s to follow the window's `frameGeometryChanged`, and the pointer
  flow went from 11 s to about 18.5 s locally, with scripts unanswered twice
  in a row; without it, runs are 11 s again, now and then 13.5 s when a retry
  was needed. So the KDE marker follows its window by polling, as on Sway,
  and nothing but the focus guard stays loaded (taking that out made no
  difference). The cause (27 December 2026, KWin 6.6.7): KWin numbers a script by
  how many are loaded, so once an earlier one is unloaded the next gets the
  number, and the D-Bus object, of one that is still there, and `run` goes to that
  one. With three loaded and the first unloaded, the fourth got the third's
  number. Scripts that run side by side hit it: 8 of 5,435 listings took over
  1 s, up to 2.5 s. A script that hasn't answered within 0.1 s is now run through
  `Scripting.start()`, which runs all that haven't yet; then none of 9,063 took
  over 0.14 s.
- **KWin leaves the focus where it was when a script changes it in
  `windowActivated`** while a new window is getting it, so the guard that gives
  the focus back from a marker tries again from a timer of 0 ms. Without that a
  marker kept the user's keys for 30 ms, or for good when the window before it was
  gone, such as a bar that had just closed. The guard also has to know the windows
  that were used before, not just the last. It was missing altogether when two
  markers came up at once at first, as both loaded it under one file name and the
  first to fail deleted the file.
- **Stacking one window just above another in KWin.** Scripts can't insert a
  window at a place in `workspace.stackingOrder`, only `raiseWindow` it to
  the top; raising the marker and then each window that was above the
  target, in order, leaves it directly above the target with the rest as
  they were.
- **KWin starts the portals itself**, before a script around it can tell
  D-Bus the display, so the headless desktop puts `WAYLAND_DISPLAY` and
  `XDG_CURRENT_DESKTOP=KDE` in the activation environment before starting
  KWin; otherwise xdg-desktop-portal picks GNOME's backend or the KDE one
  can't open its window.
- **The harness's home is the user's, not `$HOME`.** Its logs, journal and
  state follow the password database's home, so a private session that
  only changes `HOME` still writes to the user's; the headless desktop
  sets `XDG_STATE_HOME` too.
- **Virtual devices on a seat with no others (headless Sway).** The seat
  offers a pointer or keyboard only once a virtual one exists, and apps
  bind theirs after hearing so, so events sent at once are lost: devices
  wait 150 ms after they appear, keyboards stay 100 ms after their last
  key, and every step flushes with a round trip before letting go. A
  pointer destroyed after a step makes apps see it leave, which undoes a
  hover, so devices stay for 30 s between steps, as a real pointer stays
  where it was left.
- **GTK 4 and real input.** Setting the caret in a `GtkEntry` doesn't move
  keyboard focus there, so `focus` checks the focused state and clicks when
  it didn't move. A popover parented to a `GtkLabel` stays out of the
  accessibility tree; the fixture parents its context menu to a box.
- **A private session starts services that read the user's data.**
  Starting an app in a fresh D-Bus session activates portals and the
  keyring daemon, which looked in the real `~/.local/share/keyrings`, so
  the headless desktop gives the session its own data, config and cache
  folders (keeping swiftly's home so Swift still works).
- **Swift's Glibc module has no `ucred`.** It's declared only under
  `_GNU_SOURCE`, which the module isn't built with, though `SO_PEERCRED` is
  there. `LinuxProcesses` reads the peer's credentials into three `Int32`s
  (pid, uid, gid), the same layout.
- **`/proc/<pid>/stat`'s command name can contain spaces and parentheses**,
  so fields are counted from the last `)`. `/proc/<pid>/exe` and `cwd` are
  unreadable for other users' processes, so their absence is normal, not an
  error.
- **Glibc differs from Darwin in small ways.** `SOCK_STREAM` is an enum
  (`Int32(SOCK_STREAM.rawValue)`), `timeval.tv_usec` is `Int`, there is no
  `SO_NOSIGPIPE` (send with `MSG_NOSIGNAL`), `stdout` is a mutable global
  that Swift 6 refuses to read (flush with `fflush(nil)`), and
  `FileManager.createFile` isn't `@discardableResult`.
- **`XMLParser` lives in `FoundationXML` on Linux**, which links libxml2,
  and distributions ship it under different names (`libxml2.so.2` on Ubuntu
  24.04, `libxml2.so.16` on Fedora 45 and current Arch), so one Linux build
  linking it can't run everywhere. Android's tree parsing was its only user;
  since 2026-11-05 it reads `uiautomator dump` with `AndroidXML`, a small
  reader of its own, on both platforms, and the helper links no libxml2.
- **`UserDefaults` suites persist to `$XDG_CONFIG_HOME/<suite>.plist` on
  Linux**, so the Linux helper keeps pairings, stops and settings in a suite
  named after its variant (`~/.config/io.github.therogue76.macos-harness.plist`
  for the release build).
- **The Linux helper outlives the CLI that starts it** because the CLI runs
  it through `setsid -f`. Otherwise it would share the agent's terminal
  session, and a Ctrl-C there would end it.
- **Socket activation can be tried without installing anything.**
  `systemd-socket-activate -l <socket> -E <variable>… <helper>` listens like
  the `.socket` unit and starts the helper on the first connection, with the
  socket as descriptor 3. Point `XDG_RUNTIME_DIR` at a short folder so the
  CLI computes the same socket path.
- **`notify-send` 0.8.8 drops buttons on GNOME 50.** It sends `Notify`
  before GNOME's answer to `GetCapabilities` arrives, decides actions aren't
  supported, prints "Actions are not supported by this notifications server"
  and shows a notification with no buttons, though GNOME advertises
  `actions`. The helper calls `org.freedesktop.Notifications` itself
  (`DesktopNotifications`): `Notify` with the actions, then
  `ActionInvoked` or `NotificationClosed` for its ID. Clicking the body sends
  the `default` action, which counts as no answer.
- **The Linux screenshot pipeline is Swift with zlib.** `HarnessImaging`'s PNG
  decoder handles 8-bit, non-interlaced images (what `adb screencap` and
  most tools write) and every row filter. Its tests check it against PNGs
  written by Python's own zlib, not only against its own encoder. Labels use
  a built-in 5×7 font, because refs and coordinates only need digits,
  lowercase letters, `-` and `.`.
- **Swift on Fedora and Arch comes from swiftly's RHEL 9 build.** swiftly
  refuses distros it doesn't know (Fedora after 39, Arch) unless given
  `--platform ubi9`. It then exits with an error over RHEL packages it can't
  find, even after installing, unless `--post-install-file` takes the
  dependency script. Arch needs `libxml2-legacy` for `libxml2.so.2`, and
  `libncurses.so.6` linked to `libncursesw.so.6` (it has `libtinfo.so.6`). In a
  CI container, set `SWIFTLY_HOME_DIR`, because swiftly installs under the
  account's home while `$HOME` points elsewhere.
- **Swift 6.4.1 doesn't run on Fedora 45.** Fedora 45 (November 2026) ships
  libxml2 2.15, which is `libxml2.so.16`, and has no package for
  `libxml2.so.2`, which swiftly's RHEL 9 toolchain loads, so `swift-build`
  fails to start. A link to `libxml2.so.16` doesn't help, because
  `FoundationXML`'s symbols are versioned. CI builds on `fedora:44`
  (libxml2 2.12) until a toolchain built against the new libxml2 exists.
- **Apple's SDK marks C-variadic APIs unsafe, Linux's Foundation doesn't.**
  `String(format:)` builds clean under strict memory safety on Linux and
  fails on macOS, so a Linux build doesn't prove the portable code is clean.
  Shared code formats decimals with `Double.fixed(_:)` instead.
- **Where `unsafe` goes depends on the compiler.** Swift 6.2 and 6.3 count
  `withUnsafePointer(to:)`, `withUnsafeBytes(of:)` and
  `withUnsafeMutableBytes(of:)` as unsafe; Swift 6.4 doesn't, and warns that
  a marker on them is unnecessary. CI runs all three (6.2 and 6.3 on macOS,
  6.4 on Linux and the iOS runner), so no placement of the marker satisfies
  them all. Code that needs memory of a C struct instead allocates an
  `UnsafeMutablePointer`, initializes it and works through it
  (`LineSocket`), which every version rates the same way, and needs no
  `allocate` marker. A value derived from an unsafe buffer
  (`$0.prefix { … }`) needs the marker on the expression that consumes it
  (`unsafe String(decoding: …)`). To check older compilers on Linux, run
  swift.org's Ubuntu 24.04 tarballs from a scratch folder; on Ubuntu 26.04
  they need `libxml2.so.2` pointed at `libxml2.so.16` through
  `LD_LIBRARY_PATH`. That's enough to compile, but not to link anything that
  uses `FoundationXML` (its symbols are versioned), so check those
  compilers with `swift build --target <module>`.
- **GTK waits 250 ms before a button pressed through accessibility is
  clicked.** `Action.DoAction` on a button activates it as a key press
  would: GTK shows it pressed, and emits `clicked` a quarter of a second
  later. The fixture's counter changed its name on the bus 250 ms after the
  press, every time. A fixed 300 ms wait after each action covered that by
  50 ms; a switch answers in about 130 ms, and a field set through
  `EditableText` at once.
- **GTK ignores a second accessibility press of a button while the
  first is still waiting to be clicked.** During those 250 ms the button
  is already "pressed", and another `Action.DoAction` on it does
  nothing. Until [otto live](/design/live.md) every action waited 300 ms
  before the next could be sent, so it never showed; with live replies
  two presses of the fixture's Increment button 80 ms apart raised the
  count by one. The Linux helper now holds a press of an element pressed
  less than 270 ms ago, counted from when that press's call returned,
  until the time is up; presses of other elements aren't held. Five
  quick presses of one button then all land, 270 ms apart.
- **Telling which of a GTK app's windows opened.** GTK makes a
  dialog's window before it shows it, untitled, and names it when it
  shows; a tooltip is an untitled top-level window too; and a dialog
  that was closed can linger in the tree, hidden. So the Linux helper
  counts a window as open only while it has a title and says it is
  showing or minimized, and reports "Opened window" and "Closed window"
  from that. Before the first rule a second opening of the same dialog
  reported nothing.
- **KDE's file dialog answers for one element at a time, and stops answering
  while it closes.** A folder dialog has an element for every folder there is.
  Reading it whole to see whether it held still took so much of its time that
  `choose-file` on a folder went from 2 s to between 14 and 26 s, so only its
  first 200 elements are compared. After one was answered, the portal's process
  answered nothing for 10 to 23 s, and a check for its open requests held up the
  next press for as long. So that check runs beside the action, which goes by
  the last answer it got (`PortalWatch`).
- **Under Sway, GTK 4 marks no element focused and no window active**,
  so the Linux helper can't say where the keyboard focus went there.
  Under KWin both states are set.
- **A live press's reply on Linux waits for the app's first change.**
  The early read of a live action came 50 ms after it, which for a GTK
  press is 200 ms before the click: the reply was empty, and the change
  was then reported by the next action as if that action had made it. A
  model pressing a counter twice read "ok", then "0 → 1", and pressed a
  third time. So a press through accessibility, and a menu choice, wait
  for the first change event for up to 300 ms before the early read. Other
  actions keep the
  50 ms: a set value, a switch and a key show their effect at once or
  not in the tree at all.
- **With `quick`, the settle after an action follows the app's AT-SPI
  events** (`ATSPIChanges`, `SettlePacer`), from the
  [comparison with Skyfall](/research/skyfall-comparison.md). The helper
  adds match rules for the app's bus name on
  `org.a11y.atspi.Event.Object` and `.Window`, and asks the registry to have
  events sent with `RegisterEvent(event, properties, app bus name)` on
  `/org/a11y/atspi/registry` (`DeregisterEvent(event, app bus name)` undoes
  it). The registry tells every app about a listener even when given one
  app's name. GTK 4 sends its events with no listener registered at all (it
  sent them at launch, before the helper asked); Qt and apps on the ATK
  bridge are said to send only what a listener registered for, which wasn't
  tried. The helper stops listening to an app 60 s after the last action on
  it, so no app keeps sending events to nobody and a busy app doesn't keep
  waking the helper. `org.a11y.atspi.Cache`'s signals aren't counted: GTK
  fills its cache as elements are first asked about, so the helper's own
  read might count as a change; that wasn't tried either.
- **Why the pacer waits as it does.** Quiet is 50 ms on Linux, the margin
  the fixed wait left after a button's click, and 120 ms on the Mac, one
  turn of its loop. It is never counted from before the action ended, since
  bringing a window forward for real input causes events of its own. An
  app still sending events 300 ms after its first is read anyway, so an
  app that never stops changing costs what it did under the fixed wait.
  Events that arrive during the read cause one more read and no more, or a
  busy app would be read without end. An app that sends nothing is read
  when the usual wait would read it.
- **An app's change events don't say its effect is in the tree**, which is
  why `quick` is something a caller asks for. On the Mac a pop-up menu
  closed with Escape posts its notifications and is still in the tree
  120 ms later while it fades; Chrome posts the focus change of a pressed
  button at once and brings the page's own change into its tree later; and
  an app that changes something again 200 ms on posts nothing in between.
  So the early read ends the wait only when it shows a change other than
  focus moving, in a window with no web content (found on the read's raw
  tree, since the shaped one is cut at 400 nodes), and not just a tooltip
  window; and even then a later change is missed, where the usual wait
  reaches to about 250 ms.
- **The Mac's observer runs on a thread of its own** (`AXChanges`), not the
  main run loop, which the helper's UI can hold up. Notifications are asked
  for on the application element, which delivers its descendants' too:
  presses on the fixture and in Calculator took the short wait. Its source is
  taken off the run loop on that thread, so no callback is running when the
  observer goes. An app that refuses the observer (it may only have been
  busy) is asked again after a minute.
- **A live action's lines have an order the server keeps**
  ([otto live](/design/live.md)). For each request on a connection the
  socket server first ends the live action still running for the request
  before it, with notifications going straight out, and only then holds
  notifications, handles the request, writes its response and lets them
  go. Holding first would put request N's last lines after the response
  to N+1; not holding at all would let a line reach the wire before the
  response of its own request, since the action carries on the moment it
  has handed over its early reply.
- **A notification decodes as a response.** Every field of `RPCResponse`
  is optional, so a line with a `method` and no `id` decodes without
  error. The client looks for those two things before it takes a line
  for a response.
- **A live action's last read on Linux came 10 ms after the usual
  wait's would** (until 3.0, whose reads go on until two are the same). With the same 300 ms sleep started at the same point,
  a label that landed right at 300 ms after a press was reported 14 of 20
  times by the usual wait and 8 of 20 by live: the helper is idle through
  the usual wait and wakes a little late, while live's check for a cut
  keeps it awake, so its read began a fraction of a millisecond sooner.
  With the margin live reported it 20 of 20 times. The Mac needs none,
  since its loop reads until two reads match.
- **A live action's early read on the Mac doesn't count towards the two
  reads that must match.** The usual wait reads 120 ms after the action,
  then 120 ms after each read ends, and stops at the first read past
  250 ms that matches the one before. With the fixture's reads of 65 ms
  its reads start at 120 and 305 ms. An early read at 50 ms, counted as
  the first, would put the second at 235 ms, where it matches and the
  loop stops: a change landing between 235 and 305 ms would be reported
  by the usual wait and not by live. So an early read that began before
  120 ms is extra, and the loop starts at 120 ms as if it hadn't
  happened; a slow early read only pushes the loop's reads later, never
  sooner. One that began at 120 ms or later (an app that posts no
  notifications) is the loop's first read, as the usual wait's would be.
  The early read is also taken once: reading again when notifications
  arrive during it, as `quick` does, would hold the reply for another
  read, and the loop reports whatever it missed.
- **App Nap makes every action on a covered native app about half again
  as slow, from about 35 s after the app's launch.** Measured by the Mac
  session on 22 December 2026 (M3 Pro, macOS 27.2, a7a844d), pressing a
  fixture button the usual way, with `quick` and with `live` in turn for
  36 rounds: for the first 11 rounds the usual wait settled in 405 ms,
  `quick` in 201 and live replied at 210 (early read 116, `done` 421);
  from the twelfth on, 601, 304 and 371 (235, 761), all three together.
  Launched with App Nap off (`open -g -a "Harness Fixture" --args
  -NSAppSleepDisabled YES`, which lasts for that launch only), 30 rounds
  over 73 s stayed at 401 to 408, 205 and 210 to 212 throughout. So when
  timing on the Mac, launch the app that way and take the things being
  compared in turn: timed one after another, whichever came last looks
  slower. Otto starts Chromium apps so that they keep working when
  covered, and since [otto live's step 9](/design/live.md) starts native
  apps with that argument too; an app the user opened themself still
  naps, and an agent driving it covered pays this on every action. On a
  battery at 10% the nap didn't show at all in the same measurement that
  showed it every time on mains, so time App Nap with the Mac plugged
  in.
- **Chrome obeys key codes, not only what the keymap says they type.** On
  wlroots real typing brings a keymap of its own with a key for each character
  used. The characters were put on key codes in the order they came up, so the
  10th different one had Backspace's code and the 24th Return's, and Chrome
  took them for those keys: letters were lost, or a form was sent. Characters
  now go only on the codes of keys that type one on a real keyboard, a text
  with more different ones than there are such keys is typed in pieces, and
  Return, Backspace and the like keep their own codes.
- **An app given `-NSAppSleepDisabled YES` must be one that reads its
  arguments as settings.** An app built on Cocoa does, for that run only
  and without touching its saved preferences. Firefox and the JetBrains
  IDEs take the bare word YES for a file or an address to open; a Java
  app's launcher loads Cocoa and hands every argument to the Java
  program; an app that loads AppKit with a strict argument parser of its
  own (the terminals and editors written in Rust) quits on an option it
  doesn't know. Which apps get it, and the second start without it for
  one that quits, are in [the design](/design/live.md); `otool -L` on
  the main executable is how the Mac session sorted a sample of Mac
  apps.
- **On a Cocoa app's command line an argument that starts with a dash
  takes the next argument as its value, whatever that is.** So
  `--menu-extra -NSAppSleepDisabled YES` gives `--menu-extra` the value
  `-NSAppSleepDisabled` and leaves `YES` over as a bare argument, and a
  bare argument is a file to open: the app is asked to open "YES" and
  shows no empty window of its own. CI's macOS flows found it in the
  one flow that launches the fixture with an argument (`launch` waited
  its 15 s for a window that never came), and the Mac session showed
  it by hand: the fixture started with `--menu-extra -NSAppSleepDisabled
  YES` has no window, and with the pair first it has. Otto's own
  arguments therefore go first, before the caller's: the App Nap pair,
  then the appearance, language and locale presets. The presets used
  to come after the caller's arguments and were split the same way, so
  through 2.3.0 a launch with a lone flag and an appearance gave an app
  with no window (`--menu-extra -AppleInterfaceStyle Dark …`: none; the
  presets first: the window). What no order cures is a caller who ends
  their own arguments with a name that wants a value.

- **A thread's name set before `start()` is ignored on Linux**, whatever its
  length, and one longer than 15 characters is refused; the thread then shows
  under the process's name, in the kernel's trap messages too. The helper's
  connection and accept threads name themselves as their first step
  (`otto.connection`, `otto.accept`).
- **Foundation reads `/proc` files wrong past 4,096 bytes.** On Linux
  (Swift 6.4.1) `FileManager.contents(atPath:)`, on a file whose size says 0
  as those of `/proc` do, returned 4,096 bytes too many once the content was
  longer than that: leftover memory after the text, which at times ended the
  process. The helper read callers' command lines that way, so a command from
  a shell started with a long inline script could end it, which is most
  likely what two rare traps on a connection's thread were in December 2026.
  It reads them with `read(2)` now; the same reads gave nothing wrong 20
  million times.
- **AT-SPI's window coordinates don't start where the window does.** On
  Wayland many apps draw a shadow and an invisible border round their window
  and count from the edge of that; the compositor's frame and the picture
  start inside it, so real clicks, element pictures and labels were off, by
  10 to 26 points across and 10 to 23 down. `WindowPlaces` finds where the
  window starts whenever a window is looked up, and every place read through
  AT-SPI is moved by that; recognised text never needed it. Measured in
  December 2026 (Chrome 159, Firefox 161, GTK 3.24.52 and 4.22.4, Qt 6.10.2)
  with a solid box compared in the picture with what the app says of it, in
  Sway, KWin 6.6 and GNOME Shell 50, and in Sway with real clicks, which now
  land on the point aimed at. What was found:

  | App | Its window element | Off, tiled in Sway | Off, floating | Off, maximised |
  | --- | --- | --- | --- | --- |
  | Chrome | starts at 0,0, as large as all it draws | 10,10 | 12,10 (KWin 16,10) | 0,0 |
  | Firefox | as large as the window, starts at the border | 20,20 | 26,23 | 0,0 |
  | GTK 3 with a header bar | starts at 0,0, as large as all it draws | 20,20 | 26,23 | 0,0 |
  | GTK 4 | the window itself | 0,0 | 0,0 | 0,0 |
  | Qt, title bar from the compositor | the window itself | 0,0 | 0,0 | 0,0 |
  | Qt on GNOME, drawing its own title bar | only what is below the title bar | - | -1,-39 | 0,-38 |

  Where the window starts comes from the first of these that fits, never from
  a number for a toolkit:
  1. The window element is as large as the compositor's frame: its own corner.
  2. It is as large as the window's whole surface, which KWin
     (`bufferGeometry`) and version 8 of the Shell extension
     (`get_buffer_rect`) tell: the frame's place in the surface.
  3. Sway tells no surface, and an older extension doesn't either: the
     element near the top of the tree that is as large as the frame (Chrome's
     client view), or the ones as wide as it that are together (GTK 3's header
     bar and content).
  4. Chrome only: the element with the same border on both sides and no less
     below than above. After full screen in Sway, and after maximising on
     GNOME until the next resize, Chrome draws itself smaller than its window,
     so no size fits, but its client view still starts where its picture does.
  5. Qt only, where the compositor draws no title bar: Qt's decorations have
     one border on both sides and below, and the title bar above, so the two
     sizes give both. It held for the adwaita and the bradient decoration
     (3,30 with a border also when maximised).

  With none, places stay as the app gives them. The sizes are compared on
  every look-up, so a window that is tiled, floated or maximised in between is
  right at once. It costs nothing when the window element is the window, one
  call for the toolkit's name otherwise, and up to four rounds of calls for
  Chrome and GTK 3 in Sway: 1 to 2 ms of a snapshot of Chrome's 25.
- **GTK 3's popovers and menus have coordinates of their own.** In window
  coordinates a popover's contents count from the popover, so a button in one
  was said to be 85 points from where it was. Screen coordinates (AT-SPI's
  type 0) count from the window's surface on Wayland, popovers included, so
  GTK 3 windows with a border are read in those. Menus fit neither, and their
  places stay as given, which is wrong: choose from them with an action.
- **What is still off in GTK 4.** 4.22 leaves the CSS padding and border of
  what holds an element out of its place, so in a box with 12 points of
  padding everything in it is said to be 12 too far up and left. The keypad of
  GNOME Calculator is said to be 12 too far down and right, in a floating
  window, while its header and entry are right, and the contents of popovers 5
  and 3 too far. None of it is the window's border, and nothing on the bus
  tells how much it is, so it isn't corrected; recognised text is right there.
- **A menu that is a window of its own keeps its own coordinates.** Chrome's
  context menus are separate windows on the bus, counted from their own
  corner, and the compositors' lists don't have them, so places in them say
  nothing about the screen. A `<select>`'s options are in the page's window
  and are right.
- **A pointer sent off the screen stops at its edge.** Compositors don't
  refuse the point, so the click lands on whatever is at the nearest edge.
  Checks of what a click would hit have to use the place it stops at.
- **A new window can lack its app ID.** For a moment after a window opens,
  the harness may not find it in the compositor's list, and accessibility
  gives GTK apps no ID, so all that says whose it is is the process. In a
  checkout both builds run the same `otto-tower`; `OTTO_VARIANT` in its
  environment tells them apart.
- **The marker app's windows pass through the middle of the screen.** They
  are mapped there, sometimes with the focus, before they are put in their
  place, so the check for Otto's own windows gives them up to 500 ms to go.
- **A reply from the RemoteDesktop portal doesn't mean the key was pressed.**
  The portal answers once it has passed the key to the desktop's part of it,
  which passes it on again. Asking each of them for a property afterwards
  waits behind it, since each takes its messages in order. With that and 50 ms
  more, no letter reached a window that took the keyboard in the middle of a
  text: 40 times in GNOME Shell 50.1, 17 in KWin 6.6.7 and 19 in Sway 1.11.
  Without waiting, everything after that moment went into it.
- **KWin 6.6.7 ends when a text has hundreds of different characters** that
  aren't on the keyboard, typed through the portal: it went after 285 of 300
  Chinese ones, and took the desktop with it.
- **`wsdd` outlives a private desktop.** gvfs starts it to look for Windows
  computers as soon as a file dialog opens, and its AppArmor profile takes no
  signal from a program that is itself confined, root's included, so
  `scripts/headless-desktop.sh` leaves its mount out through
  `GVFS_MOUNTABLE_DIR`. It keeps the helper's log when its command fails.
- **On a GNOME desktop without a mouse the first real input is lost**, after
  each half minute without any: the portal's pointer is the only one, and an app
  gets to know of it too late for what comes with it. That is so in a headless
  desktop only. With a pointer that stays, as a mouse does, each first scroll
  arrived, also the one right after the user allowed input.
- **GTK 4.22 ends an app that is asked for a window or a link it can't name
  yet.** When an accessibility client asks for the app's window in the moment
  after it is shown, or for the link in a label whose page is going, GTK puts a
  missing path into its answer and aborts. With the bar read 80 times a second
  it happened about once in 40 openings; the helper starts the bar again. For
  links, Otto's window has buttons instead.

- **A window can be put at any point on GNOME with an extension that only knows
  edges.** `PlaceNear` puts a window 8 pt from the sides and 6 pt from the top
  or bottom of the work area. A window that is given the size from the wanted
  corner to the bottom right, put there and then resized by its app keeps its
  top-left corner, so it ends up exactly where it should. The two placements at
  opposite ends also give the work area, which the extension doesn't tell.
  Mutter centres a new window just after it maps, so both are measured again on
  each try: an area measured too early is wrong by some 50 pt.
- **A GTK popover has no role of its own.** Over AT-SPI it is an unnamed panel
  inside its button that reaches out of the button's frame; only menus have a
  role. That is how `point` tells what lies above the rest of a window.

# The 2.0 folder rename

3.0 removed the move, the old policy path and `migrateLegacyFolders`: 2.x
moved the folders on every start of the CLI or the helper, so whoever ran it
has their files in the new ones, and 3.0 reads and writes only those. The
one case left out is a policy file that 2.x read from
`~/.config/macos-harness` because `~/.config/otto` already existed without
one; 3.0 doesn't see it, so it has to be moved by hand. What 2.x did, and
why:

- **The helper moves the old folders, not the CLI.** `HarnessPaths.migrateLegacyFolders`
  runs first thing at helper start and moves only the folders worth
  keeping: the policy's and the logs' (journal, flow results, the Linux
  state folder with its portal tokens). The folders that hold sockets
  (Application Support, `$XDG_RUNTIME_DIR`) stay where they are: moving a
  running 1.x helper's live socket into the new folder made the new helper
  find it answering and stop as "already running", leaving the old helper
  in charge. The new helper binds a fresh socket in the new folder instead,
  and an old helper still running keeps its own until it quits. The CLI
  runs the same migration as it starts, since it makes folders of its own
  there first (the Linux helper's log, flow results, builds); otherwise the
  new logs folder exists before the helper looks, and the old one stays.
  Running a 2.0 build on a machine moves its folders for good, so a 1.x
  helper there loses its policy, journal and portal tokens until they're
  moved back.
- **systemd's socket unit names the folder too.** With socket activation
  the helper adopts systemd's socket and never binds its own, so
  `ListenStream` in `packaging/linux/otto.socket` must match
  `HarnessProduct.folderName`, or the CLI looks somewhere systemd isn't
  listening.
- **The policy store resolved its file on every read (2.x).** `PolicyStore.path`
  was the new file, or the old one while only that exists, and the cache was
  keyed by path as well as modification date, so a policy written at the
  new path later took over without a restart. `legacyPath` defaulted to
  nil, so tests that pass a temporary path never read the user's real old
  policy. In 3.0 the path is fixed.

# The 2.0 command rename

3.0 removed every old name kept here: the four CLI names are two, and
`setup`, the Linux helper and `permissions grant` leave what they find under
the old ones alone. What an older install left behind does no harm: the old
GNOME extension serves its own bus name, the old focus guard acts only on
the old app ID's windows and goes when KWin restarts, and an old autostart
entry starts the old helper on its own socket.

- **Linux names move together.** The helper and tower (`otto-helper`,
  `otto-tower`), the app IDs (`io.github.therogue76.Otto…`), the tray
  icon's ID and the KWin scripts' names (`linuxNameStem`), the GNOME
  extension and the systemd units changed in one step (step 5), since the
  CLI finds the helper beside itself or in `../libexec/<packageName>/` and
  the systemd unit starts it by path. In 2.x what an older helper left behind was
  moved or cleared when the new one started: the autostart entry moves to
  the new app ID; the stop shortcut's marker and the hidden desktop entry
  `grant` wrote go, because the desktop binds a shortcut to one app ID, so
  the user allows it again; KWin keeps scripts loaded by name across helper
  restarts, so the old focus guard is unloaded before the new one loads;
  and `permissions grant` on GNOME removes `macos-harness@therogue76.github.io`
  once Otto's extension answers (`scripts/install-gnome-extension.sh`
  removes it too). Screenshot and remote-desktop grants don't depend on the
  app ID, so they carry over. Panels may show the renamed tray icon as new.
  The skill kept its folder name (`skillName`) until step 6 renamed it
  `otto`; `setup pi` rewrites `` `otto `` in its text to the name the CLI
  was run as, and in 2.x removed the old `macos-harness` skill only when its
  front matter said it was ours, since pi's skills folder is shared with others.
- **The Mac app's executables are found through the bundle.** Step 4
  renamed the app to `Otto.app` and its helper to `otto-helper`, and a Mac
  could still have `macOS Harness.app` from 1.x (same bundle ID) until it
  updated, so in 2.x the CLI looked for both names; it starts a found app's
  helper by the bundle's `CFBundleExecutable` rather than by a fixed name.
- **A login item keeps the path it was registered from.** Background Task
  Management records the app's path when `SMAppService.mainApp` is
  registered, and `status` goes by bundle ID. So after `macOS Harness.app`
  became `Otto.app`, Settings showed Start at login on while the record
  still pointed at the removed old app. Turning it off and on again moved
  it, as measured on the Mac on 2026-11-05. The helper remembers the path it
  registered from (`loginItemPath` in its defaults), and at launch registers
  again when the login item is on and that path isn't its own.
- **Links resolve on Linux.** The CLI finds itself through `/proc/self/exe`
  and the helper names callers by `/proc/<pid>/exe`, both resolved, so a CLI
  run through a link of another name looks like `otto` to both. A `-dev`
  link to a release build isn't taken for the dev build by its name; set
  `OTTO_VARIANT=dev`. The helper treats both names
  (`HarnessProduct.commandNames`) as its own CLI in a caller's chain.
- **`setup` tells its own server by the command's file name.** An `otto`
  entry is replaced when it runs one of the CLI's names, wherever it lives
  (Homebrew's link, `~/.local/bin`, inside the app); one that runs anything
  else is left alone, and `setup` says so. 2.x removed a `macos-harness`
  entry by the same rule. An `otto` entry that 2.x registered through the
  `macos-harness` link counts as another program's in 3.0. Codex keeps its servers in
  TOML, but `setup` reads and changes them through `codex mcp get --json`
  and `codex mcp remove`, as it does Claude Code's and Gemini CLI's through
  their own `mcp` commands; only Cursor's and opencode's JSON files are
  edited directly.
- **Hosts name tools after their config, not the server.** Claude Code and
  the others call the tools `mcp__<name in their config>__…`, whatever
  `serverInfo.name` says, so the tools are `mcp__otto__…` only where
  the entry is called `otto`, and agents' allowlists follow that name.

# Linux packages

- **One build for every distribution.** `swift build -c release
  --static-swift-stdlib` on Ubuntu 24.04 gives programs that need only
  glibc, libstdc++, libgcc and zlib (the panel also needs GTK 4 and
  libadwaita), so the same `.deb`, `.rpm` and tarball contents run on
  Fedora and Arch. glibc sets the floor: what Ubuntu 24.04 links (2.39).
  Each program is about 60 MB, mostly ICU data from Foundation. This only
  works without libxml2 (see `XMLParser` above).
- **Paths follow from the CLI.** `otto` finds the helper in
  `../libexec/otto-harness/`, the helper finds `otto-tower` beside itself,
  and `setup pi` finds the skill in `../../share/otto-harness/skills` from
  the helper, so the tarball installs under any prefix: `~/.local` puts
  `share` in `$XDG_DATA_HOME`, where GNOME, the icon theme and systemd's
  user units (`share/systemd/user`) look. `install.sh` rewrites the desktop
  entry's `Exec`, without its argument, and the unit's `ExecStart` to the
  prefix, since KWin matches the program in the desktop entry's `Exec` against
  the helper before allowing `ScreenShot2`.
- **GLib and the portal pass over a desktop entry whose program isn't there**,
  as if there were none, so an app ID can't be registered with it and no
  shortcut bound.
- **The headless desktop keeps the real HOME** except under `gnome-shell`:
  it only points the XDG folders and `$XDG_RUNTIME_DIR` at private ones. A
  test that installs into `~/.local` needs
  `HEADLESS_DESKTOP_PRIVATE_HOME=1` (on 2026-11-05 an installer test wrote
  into the real `~/.local` and removed it again). `systemctl --user` there
  reaches no user manager, since `$XDG_RUNTIME_DIR` is private.
- **Packages enable the socket for everyone** with `systemctl --global
  enable otto.socket` (from each user's next login) and disable it before
  removal; the tarball enables it for the user only, or globally under a
  system prefix.
