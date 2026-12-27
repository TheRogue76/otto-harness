# Otto

A harness that lets coding agents (Claude Code, Codex, pi and others) see and
operate the apps of a Mac or a Linux desktop, iOS Simulators and Android
devices: the counterpart of Claude's iOS Simulator tool.

Status: the latest release is 3.0.0, of 26 December 2026
([decisions](knowledge/plan/otto-3.md), [design](knowledge/design/api-3.md)):
one small API of three verbs and one language of lines, in place of the 24 MCP
tools and 44 commands of 2.x. What each release brought is in
[CHANGELOG.md](CHANGELOG.md), and the milestones are in the
[roadmap](knowledge/plan/roadmap.md).

Commands: `look`, `do` and `see` for apps, the same as the MCP server's three
tools ([design](knowledge/design/command-line.md)), `ask` for a plain request
([design](knowledge/design/talk.md)), and beside them `doctor`,
`setup`, `permissions`, `stop`, `resume`, `journal`, `flow` and `mcp` (and the
hidden `spike` and `parse`). What is done in an app is a
[line](knowledge/design/lines.md) of `do`; `otto do 'help'` lists them. What
stays as it is until 4.0: [interface contract](knowledge/design/interface-contract.md);
the whole of it on one page: [the API at a glance](docs/reference/api.md).

Designs: [actions](knowledge/design/actions.md),
[listings, refs and pictures](knowledge/design/snapshot-format.md),
[flows](knowledge/design/flows.md),
[Electron, Chromium and text recognition](knowledge/design/chromium-and-canvas.md),
[going to a web address](knowledge/design/browser-addresses.md),
[iOS Simulators](knowledge/design/ios-simulator.md),
[Android](knowledge/design/android.md),
[several agents at once](knowledge/design/several-agents.md),
[permissions](knowledge/design/permissions.md),
[policy and journal](knowledge/design/journal-and-policy.md), helper UI:
[Control Tower](knowledge/design/ui-control-tower.md). Releases:
[release process](knowledge/plan/release-process.md). Plan and next milestones:
[`knowledge/plan/`](knowledge/plan/index.md).

## Working on the code

```bash
swift build && swift test                 # build and run unit tests (--no-parallel on a slow machine, as CI does)
scripts/build-app.sh dev --install        # install the dev helper; CLI: otto-dev
otto-dev doctor                           # check helper, permissions and pairing
scripts/acceptance-m1.sh                  # a listing and a picture of every tier A app
scripts/acceptance-m2.sh                  # the four M2 tasks, no real input
scripts/acceptance-m3.sh                  # real input: fixture, Finder, stop hotkey
scripts/acceptance-m10.sh                 # several sessions: claims, turns, menus (review commands)
otto-dev flow run flows/fixture flows/apps # what CI runs
otto-dev flow run flows/tier-b            # Notes, Reminders, Calendar test areas (local only)
otto-dev flow run flows/spaces            # windows on a desktop that isn't showing (local only; needs a second desktop)
otto-dev flow run flows/ios --var "device=macos-harness tests"   # iOS fixture on a test simulator
otto-dev flow run flows/android --var device=macos_harness_tests # Android fixture on a test emulator (local only)
scripts/release.sh [--publish]            # notarized release; see the release process
python3 scripts/gen_reference.py          # regenerate docs/reference, API map included, after changing commands or lines
python3 scripts/check_examples.py         # read every command, line and flow the guides show with the built otto
```

- The command is `otto` (`otto-dev` for the dev build). Nothing answers to
  `macos-harness`, the name before 2.0, since 3.0; it stays in the Mac
  app's bundle ID, the Swift targets and the names of the test areas.
- `acceptance-m3.sh` moves the user's cursor and ends by stopping every
  agent (the stop hotkey check); the user resumes from the menu bar panel.
  Don't restart the helper to clear a stop: stops are saved, and restarting
  around one is exactly what the guard rail forbids.
- Testing on the owner's Mac: Notes, Reminders and Calendar only inside a
  `macos-harness tests` folder, list or calendar you create and remove;
  Finder only in `~/macos-harness-sandbox`; Mail, Messages and FaceTime read
  only; Safari may be used freely for tests; Chrome only as a throwaway
  profile you start and address by pid. Prefer `look --find` and `see --on`
  to whole listings and pictures of those apps, which show personal data.
  See [test targets](knowledge/plan/test-targets.md).
- `flows/tier-b`, `tier-c`, `tier-d` and `chromium` touch the owner's apps
  and only run locally, never in CI. Every teardown step that deletes or closes
  something needs an `only_if` guard naming what the flow created.
- iOS Simulators: test on a simulator you create (`xcrun simctl create
  "macos-harness tests" "iPhone 18 Pro"`) and delete afterwards, never on
  the owner's. Never quit Device Hub while a simulator runs: it shuts them
  all down. Device Hub only sees simulators that were running when it
  started, so boot with the line `device boot`.
- Android: test on an emulator you create (`avdmanager create avd -n
  macos_harness_tests -d pixel_8` from an installed phone system image; without
  `-d` it gets a 320x640 screen that the fixture flow doesn't fit) and delete
  afterwards, never on the owner's emulators or phones. If it asks to allow
  USB debugging, or taps go nowhere while the keyboard shows, see
  [fresh test emulators](knowledge/research/fresh-test-emulators.md). The
  emulator can't run on GitHub's macOS runners. CI runs `flows/android` on
  an Ubuntu runner with KVM, through the Linux helper, as a non-blocking job.
- The command line talks to the helper over a Unix socket in
  `~/Library/Application Support/otto/`. If your sandbox blocks it
  (Codex's default one does), it says so; allow that path or run outside
  the sandbox. See [agent hosts](knowledge/references/agent-hosts.md).
- The first gated command from a new agent shows a pairing prompt that the
  user must approve.
- Validate locally before every commit and release: CI has no iOS job and
  its Android job (on Linux) is non-blocking, so run the unit tests, the
  fixture, app, Mac and Catalyst flows, and `flows/ios` (and `flows/android`
  when Android code changed) on a simulator or emulator you create. See the
  [release process](knowledge/plan/release-process.md).
- **Before merging any PR, run the iOS flows on its head yourself.** CI
  dropped its iOS job for being too slow, so nothing else checks simulator
  targets. Install the dev helper built from the PR's head commit
  (`scripts/build-app.sh dev --install`), then on a simulator you create:

  ```bash
  xcrun simctl create "macos-harness tests" "iPhone 18 Pro"
  otto-dev do -a "sim:macos-harness tests" "device boot"
  otto-dev flow run flows/ios --var "device=macos-harness tests"
  xcrun simctl shutdown "macos-harness tests"
  xcrun simctl delete "macos-harness tests"
  ```

  Merge only when it passes, and say in the PR which commit it passed on.
- On Linux (see the [Linux plan](knowledge/plan/linux.md)),
  `swift build && swift test` builds and tests what runs there: the
  protocol, client, command line, core, helper core and the headless Linux helper.
  `.build/debug/otto doctor` starts that helper and talks to it;
  `look` and `do` work on desktop apps through AT-SPI (try
  GNOME Calculator, not apps showing the owner's files or terminals).
  Never start a compositor's program (KWin, Sway, GNOME Shell, mutter) outside
  `scripts/headless-desktop.sh`, not even with `--help`
  ([why](knowledge/research/implementation-notes.md)).
  `scripts/headless-desktop.sh .build/debug/otto flow run
  flows/fixture` runs the fixture flows in a private headless desktop (needs
  mutter and libgtk-4-dev), as CI does; `HEADLESS_DESKTOP_COMPOSITOR=sway`
  runs them in Sway instead, where windows, positions, pictures and real
  input (the pointer flow) work, and `kwin_wayland` in KDE's KWin (needs
  `kwin-wayland`, `kwin-common`, `xdg-desktop-portal-kde`,
  `qml6-module-qt5compat-graphicaleffects` and PipeWire), where they work
  too. Install Swift with swiftly. Code in those
  targets builds with strict memory safety and warnings as errors, so mark
  unsafe calls with `unsafe` and check both platforms in CI.
- The home page is `site/`, published by `pages.yml` on every change on `main`; its
  pictures come from the app in `fixtures/ridge` ([design](knowledge/design/home-page.md)).
- User guides live in `docs/`; `docs/reference` is generated and CI checks
  it, and that every example in the guides, the README, this file and the skill
  can be read. Tag a block of lines ```` ```lines ````. Command, option, tool and parameter names follow the
  [interface contract](knowledge/design/interface-contract.md): renames keep
  the old name as a hidden alias.
- `docs/reference/api.md` is the map of the whole API, drawn by the same
  script. A new, renamed or removed tool, line or command has to be classified in the tables at the top of
  `scripts/gen_reference.py` (its group, what it touches, a one-line note),
  or the script, and so the reference check in CI, fails saying what to add
  or remove. See the [API map](knowledge/design/api-map.md).

## Observable state

- Observable state uses the Observation framework only: `@Observable`
  classes, `@ObservationIgnored` for stored properties views don't need,
  `@Bindable` where a view binds to one, and `withObservationTracking` for
  code outside SwiftUI that reacts to changes. It's what runs on Linux, and
  what the GTK Control Tower will watch.
- Don't use Combine's observation: no `ObservableObject`, `@Published`,
  `@StateObject`, `@ObservedObject`, `@EnvironmentObject`,
  `.environmentObject`, `objectWillChange`, `import Combine`, publishers or
  `AnyCancellable`. CI fails the build on any of them.

## Comments

- No comments in code. The one exception is a doc comment on a declaration
  (`///` in Swift, a docstring in Python, KDoc in Kotlin) saying what the
  function, type or property does or is, never how it works inside.
- So no inline or trailing comments, `// MARK:` lines or commented-out code.
  If code needs explaining, rename or restructure it.
- Reasons behind non-obvious code (platform quirks, workarounds, ordering
  that matters) go in `knowledge/`, not in the code.
- A script's header saying what it does and how to run it counts as its doc
  comment. Toolchain directives (`// swift-tools-version`, shebangs) aren't
  comments.

## Project knowledge (OKF)

Durable project knowledge lives in [`knowledge/`](knowledge/index.md), an
[Open Knowledge Format v0.2](knowledge/references/okf-spec.md) bundle: a folder
of markdown files with YAML frontmatter, one concept per file.

- Start at `knowledge/index.md` and open only what the task needs.
- Treat `status: draft` or unverified concepts as leads, not settled facts.
- Check `stale_after` before relying on facts about machine state or versions.

### When to write

Write or update a concept when you learn something a future agent would
otherwise have to rediscover: a decision and its reasons, a platform
constraint, an API gotcha, a measured fact about the environment.

Don't write what the code or git history already records, or notes that only
matter to the current task.

### How to write

- One concept per file, kebab-case name, in the folder that fits. Make a new
  folder (with an `index.md`) when nothing fits.
- Frontmatter: `type` (required), `title`, `description` (one sentence, reused
  in `index.md`), `tags`, `status` (`draft` | `stable` | `deprecated`), and
  `generated: { by: <actor>, at: <UTC ISO 8601> }`.
- Actors: agents write `<agent>/<model>` (for example
  `claude-code/claude-opus-5-5`, `codex/<model>`, `pi/<model>`); people write
  `human:<id>`. The owner is `human:parsa.nasirimehr`. Only a person adds a
  `human:` entry to `verified`; an agent that re-checks a fact against the
  machine adds itself.
- Facts with a shelf life (machine state, OS or tool versions) get a
  `stale_after` instant.
- Cite external material under `sources` with an `id`, and attribute specific
  claims with footnotes `[^id]`.
- Link concepts with bundle-relative links: `[permissions](/research/macos-permissions.md)`.
- Write a decision as a decision ("the bundle ID stays") with its reasons.
  Don't quote the owner or anyone else, and don't say how or where it was
  said.
- Keep personal details out: don't name the owner's other projects, apps,
  tools or accounts, and don't record where he lives, what is installed on
  his machines, or his hardware beyond what a measurement needs. Examples
  use made-up names and a neutral place (Cupertino).
- Never delete superseded knowledge: set `status: deprecated` and link to its
  replacement.
- After any change: update the folder's `index.md`, add an entry to
  `knowledge/log.md` (newest date first), then run:

```bash
python3 scripts/okf_lint.py
```

Concept types in use: `Project Brief`, `Requirements`, `Architecture`,
`Plan`, `Test Plan`, `Design`, `Analysis`, `Platform Constraint`, `Reference`,
`Environment`. Add new types when none fit, such as `Decision` for choices
made during the build. Spike results go in `research/` as `Analysis`.
