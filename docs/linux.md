# Linux

Otto runs on Linux desktops under Wayland: GNOME, KDE Plasma, and Sway and other wlroots
compositors. Agents use the same commands and MCP tools as on the Mac. The helper reads
apps through the accessibility bus (AT-SPI), and the desktop's own interfaces show it the
windows and let it take screenshots and use the mouse and keyboard. X11 sessions aren't
supported.

It runs on x86_64 and arm64, and is tested on Ubuntu, Fedora and Arch.

## Install

Each [release](https://github.com/TheRogue76/otto-harness/releases) has `otto-harness`
packages for x86_64 and arm64 (aarch64):

```bash
sudo apt install ./otto-harness_*_amd64.deb             # Ubuntu 24.04 or later, Debian 13
sudo dnf install ./otto-harness-*.x86_64.rpm            # Fedora
brew trust therogue76/tap && brew install therogue76/tap/otto-harness   # Homebrew
```

Elsewhere, such as Arch, unpack the tarball and run its `install.sh`, which installs into
`~/.local` (or `--prefix /usr/local` with `sudo`); `install.sh --uninstall` removes it.
Pre-releases are `otto-harness@rc` in the tap. The packages start the helper through
systemd when you first use `otto`, and bring the GNOME extension along; GNOME loads it
after you log out and back in.

### From a checkout

Install Swift with [swiftly](https://www.swift.org/install/linux/), then the libraries:

```bash
sudo apt install libgtk-4-dev libadwaita-1-dev at-spi2-core tesseract-ocr   # Ubuntu, Debian
sudo dnf install gtk4-devel libadwaita-devel at-spi2-core tesseract          # Fedora
sudo pacman -S gtk4 libadwaita at-spi2-core tesseract tesseract-data-eng     # Arch
```

GTK 4 and libadwaita are for the Control Tower panel and Otto's window; without them the helper builds
and runs with a tray menu instead. Tesseract is for text recognition (`find ocr`, `wait ocr`). Recording
needs GStreamer (`gstreamer1.0-tools` and its good plugins, and `gstreamer1.0-pipewire`
on GNOME and KDE).

```bash
swift build -c release
mkdir -p ~/.local/bin
cp .build/release/otto .build/release/otto-helper ~/.local/bin/
cp .build/release/otto-tower ~/.local/bin/    # when GTK 4 and libadwaita were there to build it
mkdir -p ~/.local/share/otto-harness/providers
cp Resources/branding/providers/* ~/.local/share/otto-harness/providers/    # the logos in Otto's window
otto doctor
```

Keep the three programs in one folder: `otto` starts `otto-helper` from beside itself, and
the helper opens `otto-tower` from beside itself. `doctor` starts the helper and says what's
missing. Then grant what the desktop asks for, as in
[Getting started](getting-started.md#on-linux), and connect your agent with
`otto setup claude` (or codex, cursor, gemini or opencode).

On GNOME, from a checkout, `scripts/install-gnome-extension.sh` installs the Otto
extension; log out and back in once so GNOME loads it.

## What works

On desktop apps: `look`, `find`, `read` and `see`, `windows` and `window`, `launch` and `quit`,
`wait` and `expect`, menus and status icons in the tray (`menu extras > …`), `press`, `set`,
`focus`, `select`, `choose-file`, `type`, `paste` and `key`, `point`, the pointer (`click`, `hover`,
`drag`, `scroll`), text recognition, `record`, `clipboard`, and flows. Android emulators and
phones work as on the Mac (see [Android](android.md)).

`build` and simulators need macOS: Xcode only runs there.

You can [ask Otto yourself](ask.md#the-bar-on-linux) too, in a bar you type into or speak to.

Otto's window has the rest: agents at work and paired, the bar and its AI, your rules, the last steps
and the settings. Open it by choosing **Otto** in your app menu, or with **Open Otto**, in the panel or in
the tray icon's menu. The app menu has Otto when you installed a package or ran `install.sh`, and it starts
Otto when it isn't running. `launch` won't open the window for an agent.

Some things differ from the Mac:

- **Real input.** Clicks and keys go through the desktop's remote desktop interface, so
  they move your pointer; there are no background clicks.
- **Screenshots of one window** show that window alone on GNOME and KDE. On Sway they show
  the screen area the window covers, and a notice names any other app's window in front.
- **Some apps build their accessibility tree only when asked**, Chromium and Electron
  among them. `launch` starts them with it switched on, and Otto asks one that you started
  yourself the first time an agent reads or acts in it. The tree then stays on until you quit the
  app, which uses more memory with it and takes longer over very long pages. An app that gives none
  even so can still be worked in from pictures (`see`, then `click <x>,<y>`).
- **Some apps show accessibility no window at all**, such as Qt apps from a snap that you started
  yourself. Otto can still scroll, type and send keys there, and an agent can work from pictures, but what is
  in the window can't be listed. Quit the app and let Otto start it with `launch`, which tells Qt apps to show their
  contents.
- **Addresses and files for a running browser** open in the window you used last. Another one
  can't be chosen without bringing it forward first. Browsers from snap or Flatpak can't be
  given any.
- **`go` and `open`** work in Firefox and in Chrome and the browsers made from its source.
  `open` stays in the background in both, and opens the tab in the window you used last. `go`
  stays in the background in Firefox. (On KDE the browser may come forward for a moment, and your
  window then gets the front back.) In Chrome it takes the real keyboard for about a second
  and brings the window forward, so it needs the permission for input on GNOME and KDE and isn't
  available to an agent kept to the background. Use `open` there instead.
- **Pointing something out** (`point`) needs GNOME with the Otto extension, KDE Plasma or Sway. On KDE
  and Sway it is refused in a full screen window and inside an open menu, which show above the ring.
  On GNOME, minimizing a window while a ring is in it only takes the ring away; minimize it again.
  Pictures agents take don't show the ring, but films do.
- **Names of elements** are the app's own, so they can differ from the Mac's: GNOME's Calculator
  is worked with `otto do -a Calculator 'press "7"' 'press "×"' 'press "6"' 'press "="' look`.
- **`launch` options** `appearance`, `language` and `locale` do nothing, nor does `activate` for an
  app that is already running. A notice says so.
- **Some controls can't be worked in the background.** GTK 4's check and radio buttons and
  Qt's pop-up menus don't let accessibility press them; use `click`, which is the real mouse there.
- **File dialogs of GNOME and GTK 4** can be given only files in the folder they show or one
  above it; the error says how to type a path. GTK 3's and KDE's take any file.
- **Lists in GTK 3 apps** may be read only in part once their window is scrolled far down.
- **Dragging into another window** isn't supported yet.
- **The stop shortcut** is bound through the desktop on GNOME and KDE. To change its keys or the bar's
  later, go to **Apps › Otto › Global Shortcuts** in GNOME's Settings (with a package or `install.sh`), or
  to **Shortcuts** in KDE's System Settings. On Sway, bind
  `otto stop` yourself: `bindsym Ctrl+Alt+Mod4+period exec otto stop`.

## Where things are

| What | Where |
|---|---|
| Policy | `~/.config/otto/policy.yaml` |
| Logs and the journal | `~/.local/state/otto/` |
| The helper's socket | `$XDG_RUNTIME_DIR/otto/release.sock` (`dev.sock` for a dev build) |
| Start at login | `~/.config/autostart/io.github.therogue76.Otto.desktop` |
| The GNOME extension | `otto@therogue76.github.io` |

Packages also install `otto.socket` and `otto.service` for systemd, so the first command
starts the helper. Without them, `otto` starts the helper in its own session.
