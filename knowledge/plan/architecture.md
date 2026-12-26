---
type: Architecture
title: Architecture
description: The components and processes, how a line reaches an app, how looking and acting work, guard rails, access, flows and packaging.
tags: [architecture, design, plan]
status: draft
generated: { by: claude-code/claude-opus-5-5, at: 2026-10-06T15:48:51Z }
sources:
  - id: requirements
    resource: /project/requirements.md
    title: Requirements
  - id: permissions
    resource: /research/macos-permissions.md
    title: macOS permissions for UI automation
  - id: hosts
    resource: /references/agent-hosts.md
    title: Agent hosts and how they call tools
---

# Shape

Everything is Swift, in one Swift package, shipped on the Mac as one signed app
bundle and on Linux as packages.

```
agent, script or person
  ├─ MCP ───► otto mcp                 three tools: look, do, see
  ├─ shell ─► otto look | do | see     the same three verbs
  └─ file ──► otto flow run            YAML whose steps are lines
                 │
                 │  one line language, read by one parser (Lines),
                 │  run by one session (LineSession), in HarnessClient
                 ▼
              requests: JSON-RPC over a Unix socket only the user can open
                 │
                 ▼
Otto.app, or otto-helper on Linux: pairing, policy, claims, turns, Stop, journal
  ├─ HarnessCore:  tree shaping, search, settling, Android through adb
  ├─ HarnessMac:   AX, ScreenCaptureKit, CGEvent, Vision, simulators
  └─ HarnessLinux: AT-SPI, compositors, portals, Tesseract
```

The whole API is eleven commands: the three verbs, and `doctor`, `setup`,
`permissions`, `stop`, `resume`, `journal`, `flow` and `mcp` beside them. The
[API at a glance](../../docs/reference/api.md), generated from the code, is the
map of every way in and every verb by what it is for and what it touches ([how
it's made](/design/api-map.md)); what stays as it is until 4.0 is in the
[interface contract](/design/interface-contract.md).

| Component | Role |
|---|---|
| `HarnessCore` (library) | The helper's platform-neutral logic: the socket server, tree shaping and search, refs, read, collect and settle, policy, journal, pairing, activity, window claims, input turns and all of Android. Builds on macOS and Linux. Members the Mac side uses are `package`, not `public`; platform work comes in through interfaces (`ProcessIntrospection`, `ScreenImaging`) |
| `HarnessMac` (library) | All capture, AX, input, window and app logic on macOS. Runs only inside the helper; split from `HarnessCore` for Linux support (see the [Linux plan](/plan/linux.md)) |
| `HarnessLinux` (library) | The Linux counterparts of HarnessMac: desktop apps through AT-SPI over `HarnessDBus`, windows and input through each desktop's compositor and portals, `ScreenImaging` (rendering in `HarnessImaging`, text recognition through `tesseract`), recording and process inspection |
| `HarnessDBus` (library, Linux) | A D-Bus client in Swift: the wire format, authentication, pipelined method calls with timeouts, properties and signals, over a Unix socket with no C library. Used for AT-SPI, portals, compositors and notifications |
| `HarnessWayland` (library, Linux) | A Wayland client in Swift: the wire format, objects and listeners, round trips, globals, descriptor passing, and screen capture through wlr-screencopy into shared memory; plus Sway's IPC for windows and outputs |
| `HarnessImaging` (library) | An RGBA `Bitmap`, a PNG codec (zlib through the `CZlib` system library, the only C it uses), scaling, cropping, and labels and grids drawn with a built-in 5×7 font, in the macOS colors |
| `HarnessHelperCore` (library) | The helper's `@Observable` state, shared by the macOS and Linux helpers: sessions and stops, pairing, settings, the request observer |
| `otto-helper` on Linux | A headless helper, started by systemd's socket activation (`packaging/linux/otto.socket` and `.service`) or else by the CLI in its own session (`setsid`), logging to the logs directory. Drives desktop apps and Android; asks the user to pair agents with a desktop notification, and opens the Control Tower panel (`otto-tower`) from its tray icon |
| `Otto.app` | Menu bar helper (`LSUIElement`). Holds Screen Recording and Accessibility, serves the socket, shows pairing prompts, the activity overlay and the stop hotkey. Starts at login via `SMAppService` |
| `otto` CLI | Lives inside the app bundle, linked onto `PATH`. One line back for each line by default, `--json` for programs. Starts the helper through LaunchServices if it isn't running |
| `otto mcp` | Stdio MCP server over the same client code. Gives pictures as image content |
| Skill | A `SKILL.md` plus setup snippets that teach Claude Code, Codex and pi to use the CLI or MCP server[^hosts] |

**Why a helper app.** Permissions are charged to the responsible process. A
CLI spawned by an agent would borrow the agent host's permissions, so you'd
grant Claude.app or Terminal control of your Mac. A separately launched,
signed helper holds its own grants.[^permissions] The helper must always be
started through LaunchServices (`open`, `SMAppService`), never as a child of
the CLI, or it inherits the caller's responsibility. Spike S1 confirms this.

**Signing.** Release builds use the personal Developer ID with hardened
runtime and notarization. Dev builds use the Apple Development identity and a
`.dev` bundle ID, so dev and release grants don't overwrite each other.

# Targets and points

- A target is an app (a name, bundle ID, pid or path), optionally narrowed
  to a window (its ID or part of its title), `sim:<device>` for an iOS
  Simulator ([iOS Simulator targets](/design/ios-simulator.md)), or
  `android:<device>` for an Android emulator or phone
  ([Android targets](/design/android.md)).
- An agent gives a point as a pixel of its last picture. Inside the helper
  everything is window-relative points, top-left origin, which it converts to
  global display coordinates (multi-display, flipped AppKit Y).

# Looking

| Line | Gives |
|---|---|
| `look` | The window's elements with refs (`k12`), role, label, value and state; without an app, the running apps |
| `find` | Elements by text, role or identifier, in view or not |
| `read` | An element's whole text, a list or table to its end, or the page |
| `see` | A picture of the window or an element, even when other windows cover it |
| `menus`, `windows`, `tabs` | The menu bar, the app's windows, a browser window's tabs |

How much a model has to read is a design constraint. The tree is pruned
(single-child groups that do nothing collapsed) and capped, and an action
answers with what changed instead of a tree
([listing format](/design/snapshot-format.md)). A ref lasts while its element
does; a stale one is an error, never another element.

Poor trees (Electron, canvases) fall back in this order: enable the hidden
tree (`AXManualAccessibility`, `AXEnhancedUserInterface`), then on-device OCR
to find text, then a point read off a picture
([Chromium and canvases](/design/chromium-and-canvas.md)).

# Acting

Every action climbs this ladder until one rung works:

1. **Accessibility**: press, set a value, focus, select, scroll into view.
   The cursor never moves.
2. **Background events** posted to the target process, keys, clicks and
   scrolls, where the app takes them. The cursor doesn't move.
3. **Real input**: activate the app, check it's frontmost, move the cursor,
   post the events, and put the cursor and the front back afterwards.

A browser is sent to an address by the same means, `go` and `open` setting its
address bar and confirming it in the background
([going to an address](/design/browser-addresses.md)).

An action answers as soon as its own outcome is known, and says which of three
it was: seen, sent, or nothing changed. Whatever reads the window next waits for
it to settle ([actions](/design/actions.md)).

# Guard rails for real input

Real input is allowed by default, with:[^requirements]

- an overlay that marks where the next action lands and outlines the
  controlled window;
- a global stop hotkey (Carbon hotkey, so no Input Monitoring permission)
  that cancels all sessions;
- a frontmost-app check immediately before every keystroke batch;
- yielding when the user is actively using the mouse or keyboard;
- one input lease: only one session at a time may send real input, while
  reads and AX actions can run in parallel;
- clipboard saved and restored when typing goes through paste;
- a clear error when macOS Secure Input is on (password fields), which blocks
  synthetic keys by design.

# Access, policy and journal

- **Pairing.** On a connection the helper reads the peer pid, walks the
  process ancestry to the agent host (Claude, Codex, a `node` process running
  pi, a terminal) and identifies it by code signature, or by path and
  arguments when unsigned. A new identity gets a one-time approval prompt in
  the menu bar. This is a consent step, not a hard boundary against malware
  running as the same user; the docs will say so.
- **Policy.** `~/.config/otto/policy.yaml` can block apps or make
  them read-only. It ships absent (no restrictions, per the requirements).
  The test suite uses a strict policy of its own. See
  [journal and policy](/design/journal-and-policy.md).
- **Journal.** Every request is logged as JSON Lines per session with the
  element it named, the rung used and the result, with typed text redacted. This feeds
  `flow export`, debugging and the user's own audit.

# Flows and recording

- **Flow files** are YAML whose steps are lines, with `expect` as the check,
  naming elements by label or identifier and never by ref
  ([flows](/design/flows.md)). `otto flow run` runs them, saves a picture and the
  tree on failure, and can write JUnit XML for CI.
- **Export.** `flow export <session>` turns a journal session into a flow.
- **Recording.** `record start` and `stop` write an app's windows to a
  `.mov` with `SCRecordingOutput`; `record frames` pulls stills out with
  AVFoundation, so no ffmpeg is needed. On Linux both go through GStreamer.

# Diagnostics

`otto doctor` checks that the helper is running and its version
matches, which permissions are granted, the policy file, pairing state, and
whether Secure Input is on.

[^requirements]: Requirements
[^permissions]: macOS permissions for UI automation
[^hosts]: Agent hosts and how they call tools
