# iOS Simulators

With Xcode 27 or later, `sim:<device>` goes wherever an app does: a UDID, a name, or `sim:booted`
for the only booted simulator.

```bash
otto do -a "sim:iPhone 18 Pro" 'device boot'
otto do -a sim:booted 'build run'
otto look -a sim:booted
otto do -a sim:booted 'press "Sign in"' 'type ada@example.com' 'swipe "Card" up 400' look
otto do -a sim:booted 'device button home'
```

MCP agents use the same three tools with `app: sim:<device>`.

## How it works

The simulator's screen is reached through Device Hub, Xcode's simulator window, which
passes the iOS accessibility tree to macOS. A picture shows the device's screen,
whatever Device Hub's zoom, and a point such as `click 120,300` is a pixel of the last one.

| You ask for | On a simulator |
|---|---|
| `press`, `select`, `set`, `type` | Accessibility, in the background |
| `key` | The on-screen keyboard's key when it shows one; otherwise a tap on the field, then the key |
| `scroll`, `scroll-to` | Accessibility scrolling, a page at a time |
| `click`, `long-press`, `swipe`, `drag` | The real mouse in Device Hub's window |
| `device button home`, `device rotate left` | Device Hub's own buttons |
| `device button lock`, `siri`, `app-switcher`, `action` | Device Hub's Controls menu, which brings it to the front |

iOS lists only what's on screen, so a selector that matches nothing pages through the
screen's main list looking for it, for up to 35 s. The bridged tree lags the screen by
1–4 s, so actions wait for it.

Pictures and films come straight from the simulator (`simctl`), with no window
around them and no Screen Recording permission needed.

## The `device` line

`device` works on the device named as the app: `list`, `boot`, `shutdown`, `install`, `uninstall`,
`launch`, `quit`, `open`, `button`, `permission`, `location`, `appearance`, `rotate`, `status-bar`,
`push` and `pasteboard`. `otto do 'help device'` says what each takes. For example,
`device status-bar time=9:41 battery=100` gives clean pictures, and `device permission grant
photos <bundle ID>` skips a permission prompt. `device list` needs no app. Creating, erasing and
deleting simulators stays with you (`xcrun simctl`).

## Building

With `sim:<device>` as the app, `build` builds the project in the current folder (or
`project=`, `workspace=`, a scheme's name) for that simulator with `xcodebuild`, and `build run`
installs and launches it afterwards. The full log goes to `~/Library/Logs/otto/builds`. Over MCP
the line answers with an ID at once, since builds outlast a tool's time limit, and `build status
<id>` reports progress and the result. A scheme with no iOS Simulator, or `mac`, builds for this
Mac instead ([your own Mac app](getting-started.md#your-own-mac-app)).

## Device Hub

- Device Hub only sees the screens of simulators that were already running when it
  started. Boot with `device boot`, which boots first and opens Device Hub
  after; a simulator booted while Device Hub was open may have no elements until Device Hub
  restarts.
- Quitting Device Hub shuts down every simulator it shows, so the harness never quits it
  while a simulator runs, and you shouldn't either while an agent is working.
- The harness works in a Device Hub window of its own when it needs one and leaves yours
  alone. It opens one at a time and keeps using it; if you close the window it was using,
  the next command opens another.

More: [iOS Simulator targets](../knowledge/design/ios-simulator.md) and
[known limitations](limitations.md#ios-simulators).
