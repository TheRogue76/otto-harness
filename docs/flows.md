# Flows

A flow is a YAML file of steps and checks, for UI checks you want to repeat. A step is a line, as
`otto do` takes it:

```yaml
name: Calculator multiplies
app: Calculator
setup:
  - launch
steps:
  - press #One
  - press #Two
  - press #Multiply
  - press #Three
  - press #Four
  - press #Equals
  - expect text "408"
teardown:
  - do: quit
    if_launched: true
```

`otto do 'help'` lists the lines, and the [reference](reference/lines.md) explains each. Lines
you have tried with `otto do` can be pasted into a flow, but for those that name a ref, which ends
with the app, or a point, which is counted differently there ([below](#steps)).

## Steps

A step that needs more than its line is a mapping, with the line under `do:`:

```yaml
  - do: press button "Delete"
    only_if: window "Scratch"
```

| Beside `do:` | Means |
|---|---|
| `app: Notes` | The line is for this app and not the flow's; with `shell`, where `only_if` looks |
| `window: Inbox` | The window, by its ID or part of its title, and not the focused one |
| `only_if: #sheet` | Run it only when this element is there; it is written as a line names one, and refused when it can't be read |
| `if_launched: true` | With `quit`: only when this flow launched the app, so a copy you had open stays |
| `as: name` | What the step gives is called this: the copy that `launch` or `build … run` starts, which later steps name with `app: name`, or the file `see` saves |
| `refused: true` | It passes only when the policy refuses the line |
| `platform: macos` | Run it only on macOS, or `linux`, or a list of them |

`- shell: <command>` runs a command in the flow's folder; it takes `only_if`, with `app` and
`window` for it, and `platform` too.

A line goes on to the end of its line, exactly as it is written, so a comment needs a line of
its own, here and anywhere among the steps: where YAML would take a `#` for the start of one and
cut something off, the file is refused with the line's number. There are three ways to write one that is awkward in YAML: in single quotes, with each `'` in it
doubled; in `{ do: '…', app: … }`, where it has to be in quotes; and folded, for a long one:

```yaml
  - do: >-
      launch new arg=--no-first-run arg=--user-data-dir=/tmp/test-profile
      arg=https://example.com
    app: Google Chrome
    as: test-chrome
```

The value of a variable stays what it is: inside double quotes, as in `type real "${text}"`, its
own quotes and backslashes are escaped, and outside them it goes in as it is.

In a flow:

- a point, as in `click 40,120`, is one of the window's own, from its top-left corner, since a
  flow has seen no picture;
- `see` saves the picture among the run's artifacts;
- `build` waits for the build to end;
- a path that isn't whole starts from the flow's folder.

## Checks

`expect` fails the flow unless the element is as it says. It keeps looking for 5 seconds, or
for as many as `within <seconds>` at the end gives:

| Line | Passes when |
|---|---|
| `expect #status` | the element is there |
| `expect #total "42"` | its whole text is that |
| `expect heading exactly "Page 1"` | an element with that label, and no longer one, is there |
| `expect #status holds "Saved"` | its text holds that |
| `expect "Wi-Fi" on` | it is so: `on`, `off`, `enabled`, `disabled`, `focused`, `selected`, `visible`, `not focused`, `not selected`, `not visible` or `gone` |
| `expect row count 3` | so many match; a role alone, like `row` or `link`, is any element of that kind |
| `expect ocr "Total"` | the text is drawn in the window's pixels |
| `wait "Done" within 60` | the text shows in time; `wait gone "Loading"`, that it goes |

A list is read first, to its end, and then checked:

```yaml
  - read #orders
  - expect items 40
  - expect first item "Order 1"
  - expect last item "Order 40"
```

An action ends as soon as its own outcome is known, and every line that reads the window waits for
it to settle first, so a flow needs no pauses between a press and its check. A `shell` step
doesn't wait: put an `expect` or a `wait` before one that looks at what an action did.

## The file

| Key | Means |
|---|---|
| `name` | What reports call it; the file's name by default |
| `app` | The app the lines are for; `sim:<device>` or `android:<device>` for a device |
| `vars` | Values for `${name}` anywhere in the file; `null` for one that `--var name=value` has to give. `${home}` and `${flow_dir}` are there already |
| `platforms`, `min_macos` | Where it runs (`[macos, linux]`), and from which macOS version; elsewhere it is skipped |
| `skip_if_running` | Apps whose running copy makes it skip, for flows that start an app with arguments of their own |
| `policy` | `read_only: […]`, `blocked: […]` or `background_only: true`, added to yours while it runs |
| `private: true` | Failure files go to `~/Library/Logs/otto/flow-results` (`~/.local/state/otto/flow-results` on Linux), since they may show personal data |
| `setup`, `steps`, `teardown` | Lists of steps |

## Running

```bash
otto flow check flows/                 # read and check the files without running them
otto flow run flows/                   # run every flow in the folder
otto flow run calc.yaml --var n=12 --junit report.xml --record failures
```

Setup runs first, then the steps until one fails, then teardown always. A failure saves a
picture, the window's elements and the step log under `--artifacts` (and, with `--record
failures`, a film of the run); `--junit` writes a report CI systems read. The exit code
is 1 when any flow fails.

Each step is marked `✓` when it passed, `✗` when it failed, or `→` when an action was sent
but no effect had been seen when it ended. `→` doesn't fail the flow; use `expect` to check what
should be true. Text that is typed or set isn't in the reports.

Teardown steps that delete or close things should say what they're allowed to touch,
with an `only_if` naming what the flow created, so a flow never closes or deletes
something of yours, and say `exactly`: `press menuitem exactly "Delete"` can't reach "Delete
All". Name elements by identifier or label and not by ref: a ref ends with the app.

## From an agent's session

```bash
otto flow export last --name "Sign in" --out sign-in.yaml
```

turns the latest journal session into a flow (printed, or saved with `--out`): what the
agent did, line by line. Text it typed becomes `${text_1}`, `${text_2}`… variables to fill
in, since the journal never records typed text, and the arguments of a `launch` become
`${arguments_1}`, so that a replay can't open your own browser profile where the agent had one of
its own. The flow doesn't run until they are filled in. `otto journal` lists the sessions.

## In CI

GitHub's macOS runners grant Accessibility and Screen Recording to the job's shell, so
the helper can run as a child of it and use them. Two environment variables opt in:
`OTTO_LAUNCH=child` starts the helper that way, and
`OTTO_AUTO_APPROVE=1` approves every caller, since no one is there to answer the
pairing prompt. Both are needed, and they grant nothing the job's shell didn't already
have.

This repository's own [UI flows workflow](../.github/workflows/ui.yml) is a working
example: it builds and installs the app, runs `flow check`, runs the flows with `--record
failures --junit`, and uploads the results. Hide the Dock on runners, whose screens are
small. Flows that need a real user's apps or data belong on your own Mac, not in CI.
