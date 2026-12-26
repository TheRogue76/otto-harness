---
type: Design
title: Flows, recording and export
description: "The YAML flow format, whose steps are lines as `do` takes them: what a step can have beside its line, how a line is taken before YAML sees it, how flow run reports and saves failures, recording app windows to movies, turning journal sessions into flows, and how CI runs them."
tags: [design, m5, flows, recording, ci, testing]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T06:10:00Z }
sources:
  - id: roadmap
    resource: /plan/roadmap.md
    title: Roadmap, M5 decisions
  - id: acceptance
    resource: /research/m5-acceptance.md
    title: M5 acceptance run
---

# A flow

```yaml
name: Calculator multiplies
app: Calculator            # the lines act on this app unless a step says `app:`
vars:                      # ${name} anywhere; --var name=value overrides
  digit: "4"               # null means "must be given with --var"
private: false             # true: artifacts go to ~/Library/Logs/otto/flow-results
policy:                    # added to the user's policy for this run only
  read_only: [Mail]        # and background_only: true; flows/fixture/background-only.yaml
platforms: [macos, linux]  # where the flow runs; elsewhere it's reported as SKIP
min_macos: 27              # the oldest macOS it runs on; on older ones it's a SKIP
skip_if_running: [Spotify] # SKIP while the user's copy runs, for flows that launch with arguments (2.2)
setup:
  - launch activate
steps:
  - press #One
  - key ${digit}
  - expect text "14" within 5
teardown:
  - do: quit
    if_launched: true
```

Built-in variables: `${home}`, `${flow_dir}` (absolute). Unknown keys and
variables, and lines that can't be read, are errors that name the step and the
line ("step 3 in steps: `press`: press needs an element: …"); `flow check`
reports them without running anything.

# Steps

A step is [a line](/design/lines.md), as `do` takes it, or a mapping with the
line under `do:` and beside it what a line can't say:

| Key | What for |
|---|---|
| `app`, `window` | Another app than the flow's; a window by its ID or title |
| `as` | The name of the copy a `launch` or a `build … run` starts, or of the file `see` saves |
| `only_if` | An element, written as a line names one: run only when it is there. Teardown uses it so cleanup never touches something the flow didn't create |
| `if_launched` | With `quit`: only an app this run launched |
| `refused` | The step passes only if the policy blocks it, which proves a read-only policy is in force before reading (tier D) |
| `platform` | `macos`, `linux` or a list, for steps one platform needs and the other can't do, like `key tab` to commit a SwiftUI field that GTK updates as you type |

`shell: "…"` runs a command in the flow's folder and takes `only_if`, with `app`
and `window` for where that looks, and `platform`. Nothing else has a key: a pause is `wait 2`, a picture `see`, a
device's button `device button home`.

**A step that is neither** gets one error, which says that steps are lines
since Otto 3 and names the guide. It is what a flow of 2.x gets, whatever its
first step; the parser knows none of the old keys.

**A line is taken before YAML sees it.** In YAML ` #` starts a comment, so
`- press #save` would read as `press`, and `: ` makes a mapping, so
`- expect "Total: 4"` would be an error. `FlowLines` puts the lines among the
steps in quotes first: a list item of `setup`, `steps` or `teardown` that starts
with a word and no colon, and what follows `do:` and `only_if:`, each to the end
of its line, unless it is in single quotes, folded (`>-`) or inside `{ … }`
already. It follows quotation marks, brackets and blocks of text only as far as
that takes, and where YAML would still take a ` #` among the steps for a comment
it refuses the file with the line's number, so nothing is cut off unseen. A
program that reads flow files with a YAML parser alone sees such lines cut; none
does.

**Values stay what they are.** Inside double quotes a variable's quotes and
backslashes are escaped, since the line would end at the first of them; outside
quotes, where a text is taken as written, the value goes in as it is.

**A guard is never quietly false.** `only_if` takes an element as a line names one,
and what isn't one is refused when the file is read, as a step that never runs
looks like one that passed. Teardowns name what they delete with `exactly`.

**One session runs the lines** (`LineSession`), on the flow's connection, so
that its policy holds. It differs from a server's in this
([the options](/design/command-line.md)): a point is one of the window's own
and not a pixel of a picture, since who writes a flow has the window's
measures or the journal's; `see` saves its picture among the artifacts, at
1,600 pixels at most; `build` waits for its end; a list is given whole, since the
20,000 characters a reply holds are for a reader, and `more` would give the
rest of a cut one again; and paths start from the
flow's folder. `launch` is run by `FlowRunner`, which remembers what it
started for `as` and `if_launched`.

A line that types, sets or pastes a text is shown in reports with the text's
length in its place. Refs don't belong in flow files: they end when the app or
the helper restarts.

# Running

`flow run <files or folders> [--var k=v] [--junit out.xml] [--artifacts
dir] [--record off|failures|always]`. Each flow gets its own connection, so
its policy restrictions end with it. Setup failures skip the steps;
teardown always runs, every step of it. The first failure saves
`failure.png`, `failure-tree.txt` and `steps.txt` (and `recording.mov`
with `--record`). Exit code 1 if anything failed; JUnit has one test case
per flow.

Each step's line starts with `✓` when it passed (for an action, when its
effect was seen), `→` when an action was delivered and nothing was seen,
followed by whether nothing changed or no effect was seen yet, `✗` when it failed
and `-` when it was skipped. `→` doesn't fail the flow: check what matters
with `expect`. In the JSON such a step is `passed` with an `effect` of
`noChange` or `unverifiable` ([actions](/design/actions.md)).

# Recording

The line `record start [<file>] [max=600]` records only that app's
windows (menus and popovers included, nothing else) on the display its
window is on, at 15 fps, at most 1440 px wide, with the cursor. It stops
on its own at `max`. `record stop [<id>]` finishes the file; `record
frames <file> [every=1] [folder=<path>]` saves PNG stills with AVFoundation, or
with GStreamer on Linux.

# Export

`flow export <session|last>` turns a journal session into a flow of lines:
successful actions in order, reads, waits for stillness and failures left
out. Elements are named by identifier, then role and label, then what the
agent named them by, and never by a ref. A drag into another window ends in
`in <window ID>` (IDs only last while the app runs, so edit them for a later
run). Text that was typed, set, chosen or answered wasn't journaled, so it
becomes a variable (`${text_1}`, `${option_2}`, `${path_3}`) set to `null` with
the length as a comment; the flow won't run until they're filled.[^roadmap] The
arguments of a `launch` aren't recorded either, only how many there were, and
become one too: a replay without them would open the user's own browser profile
where the agent had a throwaway one. A copy started with `launch new` gets a
name (`as: copy-1`), and what the agent did in it by its process ID is done in
the copy of that name. Labels are written with `exactly`, as the journal has the
whole of them. Add `expect` lines for what should be true afterwards.

# Where flows live

| Folder | Runs | Notes |
|---|---|---|
| `flows/fixture` | CI and locally | Includes a recorded agent session, exported and replayed[^acceptance] |
| `flows/apps` | CI and locally | Tier A apps (Calculator) |
| `flows/tier-b` | Locally only | Notes, Reminders, Calendar test areas; private |
| `flows/tier-c` | Locally only | Safari, local file in a private window |
| `flows/tier-d` | Locally only | Mail, Messages, FaceTime read-only; private |
| `flows/chromium` | Locally only | VS Code (sandbox folder; a second instance with its own profile for background clicks and scrolls), a throwaway Chrome (background clicks, long lists, typing accents, CJK and emoji, controls that refuse a set and a ref in a hidden tab), Slack read-only, Spotify |
| `flows/catalyst` | Locally; CI could | The iOS fixture built for Mac Catalyst by the flow's own `xcodebuild` step (into `.build/catalyst-fixture`), clicked and scrolled in the background |
| `flows/mac` | CI and locally | The native Mac fixture built and run by `build`, then rebuilt in place of the running copy ([your own Mac app](/design/mac-app-builds.md)) |

CI (`.github/workflows/ui.yml`) installs an ad-hoc signed dev build, starts
the helper as a child of the job's shell with
`OTTO_AUTO_APPROVE=1` (see [S5](/research/s5-ci-permissions.md)),
hides the Dock, and runs `flows/fixture`, `flows/apps` and `flows/mac` with
`--record failures` and JUnit output, uploading `flow-results`. There's no
iOS job: it ran non-blocking because Device Hub's Home failed on the loaded
runner too often ([#35](https://github.com/TheRogue76/macos-harness/issues/35)),
and was dropped on 4 November 2026 as too slow, so `flows/ios` runs locally
before every merge and release. Both workflows cancel
a run still going for an older commit when a newer one is pushed to the
same branch or pull request; runs started by hand (`workflow_dispatch`)
each get their own group, so several can run at once to measure a flaky
step.

[^roadmap]: Roadmap, M5 decisions
[^acceptance]: M5 acceptance run
