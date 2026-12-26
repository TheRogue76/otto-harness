# Moving to Otto 3

Otto 3 has one small API: three verbs, `look`, `do` and `see`, and one language of lines for
everything done in an app. The 24 MCP tools, the 44 commands and the old flow steps of 2.x are
gone, with no aliases. Permissions, pairings, settings and the journal carry over.

## Once, after updating

1. **If you block apps with a policy file, check it first.** Otto reads only
   `~/.config/otto/policy.yaml` now. A file still in `~/.config/macos-harness`, from before 2.0,
   is ignored, and the apps it blocks would be open to agents. Move it, then see that `otto
   doctor` shows the new file and how many apps it blocks. If there is a file in both places,
   `mv -n` leaves both as they are: copy the old one's entries into the new one yourself.

   ```bash
   mkdir -p ~/.config/otto
   mv -n ~/.config/macos-harness/policy.yaml ~/.config/otto/policy.yaml
   otto doctor
   ```

2. **Restart Otto** if `doctor` says that the helper that runs is of another version: quit it from
   its menu; the next command starts the new one. The command and the helper have to be the same
   version.
3. **Connect agents again that were registered under the old name.** The `macos-harness` command is
   gone, so a server that runs it no longer starts. Delete the `macos-harness` entry from the
   agent's MCP servers, and an `otto` entry whose command ends in `macos-harness`, then run `otto
   setup claude` (or `codex`, `cursor`, `gemini`, `opencode`). Start a new session in every agent, so
   that it sees the new tools.
4. **Change allowlists and instructions that name tools.** There are three now: `mcp__otto__look`
   and `mcp__otto__see`, which only read, and `mcp__otto__do`, which does everything else, reading
   included.
5. **For pi**, run `otto setup pi` for the new skill, and delete `~/.pi/agent/skills/macos-harness`
   if it is there.
6. **On Linux**, the old `macos-harness` link goes with the update. Only the tarball of 3.0.0 leaves
   it: delete `bin/macos-harness` where you installed, such as `~/.local/bin/macos-harness`; from
   3.0.1 on, `install.sh` does it. On GNOME, the Otto extension has a new version: a package brings it, and a copy from extensions.gnome.org is updated there once the version has
   been through its review. Log out and back in after it.
7. **Rename `MACOS_HARNESS_…` variables** to `OTTO_…`; the old ones are no longer read.

## Commands and tools

An MCP call gives `app`, `window` and `lines`; a command gives the same as `-a`, `-w` and one
argument for each line: `otto do -a Notes 'press "New Note"' 'type Shopping' look`.

| 2.x command or tool | 3.0 |
|---|---|
| `apps` | `look` with no app |
| `snapshot` | `look`; for what is inside one element the line `look <el>`, or `otto look -a Notes --inside k12` |
| `find` | `find <text>`, or `look` with `find` |
| `read`, `collect` | `read <el>`, which scrolls a list to its end; `read <el> until <text>`, `read <el> max <n>`, `read every <el>`; `read page` |
| `screenshot --element k12 --out a.png` | `otto see -a Notes --on k12 --out a.png`; the line `see k12` saves a picture that Otto deletes after an hour |
| `press`, `focus`, `scroll-to`, `key`, `paste`, `tabs`, `windows`, `clipboard` | the lines of the same names |
| `set-value` | `set <el> <value>`, for any control |
| `increment`, `decrement` | `set <el> <value>` with the value to reach, as the listing shows it (below) |
| `type --into k12` | `focus k12`, then `type <text>` |
| `select` | `select <el>`; `select <el> <option>` chooses in a pop-up |
| `menu`, `menu-select` | `menus`, `menu File > Save`; `menu extras > <name>` for a menu bar extra |
| `click --count 2`, `--right`, `--real` | `click twice <el>`, `click right <el>`, `click real <el>` |
| `scroll --down 300`, `drag --to` | `scroll <el> down 300`, `drag <el> to <el>` |
| `type --real`, `key --real` | `type real "text"`, `key real <keys>` |
| `window activate`, `window move --x 100 --y 80` | `window activate`, `window move 100,80` |
| `window resize --width 700 --height 500` | `window resize 700,500` |
| `launch Notes`, `quit Notes` | `launch`, `quit` in the app Notes: `otto do -a Notes launch` |
| `launch Notes --open a.txt --arg --flag --new-instance` | `launch a.txt new arg=--flag` in the app Notes |
| `launch "Google Chrome" --open https://example.com` | `open https://example.com` for a new tab of a running Chrome or Safari, `go https://example.com` for the tab showing; `launch https://example.com` still opens an address with any app |
| `quit Notes --force` | `quit force` in the app Notes |
| `wait --text Done --timeout 60`, `--gone` | `wait "Done" within 60`, `wait gone "Done"` |
| `steps` | `do` with several lines, each an argument, or one a line on its standard input |
| `sim boot`, `android install`… | `device boot`, `device install <path>`… in the app `sim:<device>` or `android:<device>` |
| `sim terminate`, `sim open-url`, `sim privacy` | `device quit <app id>`, `device open <url>`, `device permission grant photos <app id>` |
| `build --scheme MyApp --run`, `build_status` | `build MyApp run`, `build status <id>` |
| `record start --max-seconds 60 --out a.mov` | `record start a.mov max=60` |
| `live`, `mcp --slim` | `otto mcp`, whose three tools grew out of these |
| the tool `doctor` | `otto doctor` in a terminal; a call that can't work says what is missing |

`otto do 'help'` lists every line and `otto do 'help launch'` explains one; so does the
[reference](reference/lines.md).

**Sliders and steppers** take the number itself and not a count of steps, on the scale `look`
shows. On an iOS simulator that is 0 to 1 whatever range the app gives its slider, so 70 of 100 is
`set #volume-slider 0.7`. It moves the slider in the app now; in 2.x `set-value` changed only what
accessibility said there.

## Naming an element

| 2.x | 3.0 |
|---|---|
| `k12`, `ref: k12` | `k12` |
| `--text Save` | `"Save"` |
| `--role button --text Save` | `button "Save"` |
| `--id save-button` | `#save-button` |
| `--exact` | `exactly "Save"`, `button exactly "Save"` |
| `--ocr --text Total` | `ocr "Total"`, as in `click ocr "Total"` |
| `--x 120 --y 45`, in the window's points | `120,45`, a pixel of the last picture you took with `see` |

## Flows

The file's own keys (`name`, `app`, `vars`, `policy`, `platforms`, `setup`, `teardown` and the rest)
are as they were, but for `quick`, which is gone. Each step is a line now, and what a line can't
say goes beside it under `do:` ([Flows](flows.md)):

| 2.x step | 3.0 step |
|---|---|
| `- press: { id: save }` | `- press #save` |
| `- press: { role: button, text: Save, exact: true }` | `- press button exactly "Save"` |
| `- set-value: { id: name, value: Ada }` | `- set #name Ada` |
| `- increment: { id: volume-slider, count: 2 }` | `- set #volume-slider 0.7`, the value to reach |
| `- launch: { app: Notes, activate: true }` | `- launch activate`, with `app: Notes` for the flow |
| `- expect: { id: total, value: "42" }` | `- expect #total "42"` |
| `- expect: { id: wifi, checked: true }`, `enabled: false` | `- expect #wifi on`, `- expect #wifi disabled` |
| `- wait: { text: Done, timeout: 60 }` | `- wait "Done" within 60` |
| `- sleep: 2` | `- wait 2` |
| `- screenshot: result` | `- do: see` with `as: result` |
| `- collect: { within: orders, count: 40, last: … }` | `- read #orders`, `- expect items 40`, `- expect last item "…"` |
| `- quit: { app: Notes, if_launched: true }` | `- do: quit` with `if_launched: true` |
| `only_if: { id: sheet }` | `only_if: #sheet` |

`otto flow check` names the first step in each file that is still written the old way; put it
right and check again. A point in a flow is one of
the window's own, as before.

## What scripts will notice

- **No line takes `--options`.** After `type`, `paste` and the element of a `set`, the rest of the line is
  the text, so `type hello --into k12` types all of it. Text in double quotes can hold `\n`, `\t`, `\"`
  and `\\`.
- **Replies.** Each line gets one line back, which starts with `=` when it ran and `!` when it
  failed; one that starts with `~` is a change that came after its reply. `look` with no app prints
  the running apps as they are, one a line. `--json` prints a list with a result for each line, and
  the helper's result, with the fields it had, is under `result`.
- **A text as it is.** `read` answers on one line, with `= ` in front and `\n` for a line break. For
  the exact text of a field, use `--json` and take `.[0].result.element.value`.
- **The exit code** is 1 when a line failed and 64 when it couldn't be read. Lines after a failed
  one aren't run.
- **An action answers sooner**, as soon as its own outcome is known, and it fails when the value it
  set or the window it brought forward isn't there. Whatever reads the window through Otto waits for
  it to settle; a script that looks elsewhere, in a file or a log, needs a `wait` first. `--quick`
  and `--no-diff` are gone.

## With nothing in their place

- `--since`, `--query`, `--links`, `--max-nodes` and `--max-depth` of `snapshot`, and `--limit` of
  `find`: a listing holds what is in view, and `find` reaches the rest.
- `--labels`, `--grid` and `--max-size` of `screenshot`: a click takes a pixel of the picture as it
  is.
- `--key` of `collect`, `--all` of `apps`, `--timeout` of `quit`, `--duration` of `drag` and `--real`
  of `paste`.
- `--no-activate` of `menu-select`: `otto mcp --background-only` never brings an app forward.
- `--verbose` of `build`: a failed build's reply says where the log is.
