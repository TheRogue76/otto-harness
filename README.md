<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/branding/otto/otto-lockup-on-dark.svg">
    <img alt="Otto" src="Resources/branding/otto/otto-lockup-on-light.svg" width="368">
  </picture>
</p>

<p align="center">
  <b>Let coding agents see and operate desktop apps, on macOS and Linux.</b><br>
  Plus iOS Simulators and Android emulators and phones, with the same commands.
</p>

Otto gives coding agents (Claude Code, Codex, Cursor, Gemini CLI, opencode, pi and others) the
apps on your computer: what is in each window, as a list of elements and as a picture, clicks
and taps, typing, menus, windows and tray icons. It runs on **macOS** and on **Linux**
desktops (GNOME, KDE Plasma and Sway), through three tools, `look`, `do` and `see`: as an
MCP server and as commands, the same on both.

Agents work through accessibility first, so your cursor stays put. When they have to, they use
the real mouse and keyboard behind guard rails, and you can stop them at any moment.

https://github.com/user-attachments/assets/51030a7b-a30e-4a5c-8a99-c45f278317ce

<sub>On the Mac, a scripted agent works out 7 × 6 in Calculator, types the answer into
TextEdit, clicks a window in the background, double-clicks with the real mouse, and drives
an iOS Simulator. On Linux (Sway), it reads and presses GNOME Calculator, types into Text
Editor, moves its window and clicks with the real mouse, with Otto's marker and driving
panel showing what it does.</sub>

| | macOS | Linux |
|---|---|---|
| Runs on | macOS 15 or later, Apple silicon and Intel | GNOME, KDE Plasma, Sway and other wlroots desktops under Wayland, x86_64 and arm64 |
| Reads apps through | Accessibility | AT-SPI, the desktop's accessibility bus |
| Also drives | iOS Simulators, Android emulators and phones | Android emulators and phones |
| Lives in | the menu bar | the tray, with the same Control Tower panel |
| Stop agents with | **⌃⌥⌘.** | **Ctrl+Alt+Super+.** |
| Install | Homebrew cask | `.deb`, `.rpm`, tarball or Homebrew formula |

## Install

### macOS

```bash
brew trust therogue76/tap
brew install --cask therogue76/tap/otto-harness
open -a Otto
```

Choose **Open** when macOS asks. The **Otto** menu bar app opens a setup window: turn on
Accessibility and Screen Recording for it, then choose **Restart Helper** from its menu. Run
`otto doctor` to see that everything is green. To upgrade, refresh the tap first: `brew update && brew upgrade --cask otto-harness`.
Keep the `--cask`: without it, Homebrew picks the Linux formula of the same name.

### Linux

Download the package for your distribution from the
[latest release](https://github.com/TheRogue76/otto-harness/releases), or use Homebrew:

```bash
sudo apt install ./otto-harness_*_amd64.deb      # Ubuntu 24.04 or later, Debian 13
sudo dnf install ./otto-harness-*.x86_64.rpm     # Fedora
brew trust therogue76/tap && brew install therogue76/tap/otto-harness   # Homebrew on Linux
otto permissions grant
```

Elsewhere, unpack the tarball and run its `install.sh`. `permissions grant` says before each
step what your desktop will ask: Sway asks nothing, KDE asks once each for screenshots and
input, and GNOME also installs Otto's Shell extension. See [Linux](docs/linux.md).

Coming from 2.x? Read [Moving to Otto 3](docs/moving-to-3.md) first: the commands, the tools and
the steps of flows are new.

## Connect your agent

```bash
otto setup claude
```

`setup` shows what it will change and asks first. Use `codex`, `cursor`, `gemini` or
`opencode` for those agents, or `pi` to install the skill for pi; `otto setup` alone shows
what's connected. All but pi get an MCP server; pi and any other shell-based agent use the
commands directly. The first time each agent uses Otto, you're asked to allow it, once.

## What agents can do

- **Look** at any app's window as a list of its elements, read a long table or list
  to its end, and **see** a picture of the window or of one element; menus, menu bar extras and
  tray icons too.
- **Do** what is needed in lines, such as `press "Save"` or `menu File > Export…`, through
  accessibility and without touching your cursor, and with the real mouse and keyboard only
  when nothing else works. On the Mac, clicks and scrolls can also go to a window in the
  background. Every line answers with what changed, or why it failed.
- **Read what the tree can't** with text recognition, and **record** what happened as a
  movie.
- **Drive Android** emulators and phones on both platforms and **iOS Simulators** on the
  Mac with the same commands, and build and run iOS and Mac apps with `build`.
- **Repeat checks** as YAML flows of the same lines, export an agent's session as one, and run
  them in CI on macOS and Linux runners.
- **Stay in your control**: one approval per agent, a stop button and shortcut, real input
  that waits for you and stops when you move, a policy file to block apps, and a journal of
  everything agents asked for. [What goes over the
  network](docs/security-model.md#private-interfaces-and-the-network) is a short list.

## Talk to it yourself

Otto also works for you. Hold **⌃Space** on the Mac or **Ctrl+Alt+Space** on Linux and say what you want, or press it and type:
it's done in the app in front, while you go on talking. Your voice becomes text on your computer. Simple requests need no AI;
for the rest, pick your own: Claude Code, Codex, OpenCode, an API key or a local model. Open Otto and press **Set up** beside
**Talk to Otto**, or read [Asking in plain words](docs/ask.md).

## Guides

- [Getting started](docs/getting-started.md): install, permissions, pairing, a first
  look, and what the lines do
- [Moving to Otto 3](docs/moving-to-3.md): what to write in place of the commands, tools and
  flows of 2.x, and what to do once after updating
- [Linux](docs/linux.md): installing on GNOME, KDE Plasma and Sway, and what differs there
- [Connect any model](docs/any-model.md): the three MCP tools and an example host
- [Flows](docs/flows.md): repeatable UI checks, exporting sessions, CI
- [iOS Simulators](docs/ios-simulators.md) and [Android](docs/android.md)
- [Unattended runs](docs/unattended.md): agents on a schedule, with nobody watching
- [Staying in control](docs/security-model.md): pairing, stops, the policy file, the
  journal, and what isn't a security boundary
- [Troubleshooting](docs/troubleshooting.md) and [known limitations](docs/limitations.md)
- Reference: [the API at a glance](docs/reference/api.md), [the lines](docs/reference/lines.md),
  [command line](docs/reference/cli.md), [MCP server](docs/reference/mcp.md), and the
  [interface contract](knowledge/design/interface-contract.md) for what stays stable
  across versions

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) covers building from source, testing and the code style;
[SECURITY.md](SECURITY.md) how to report a vulnerability. Design notes, research and the
roadmap are in [knowledge/](knowledge/index.md). Agents working in this repo: read
[AGENTS.md](AGENTS.md) first.

## License

[MIT](LICENSE)
