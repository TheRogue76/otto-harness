---
type: Design
title: The API map
description: "`docs/reference/api.md`, the generated page that shows every way into Otto and every verb by what it is for and what it touches: what is read from the code and what is judged in the script's tables, how a change to the API fails the check until the map is brought up to date, the calls behind the tiers, and why the Mermaid diagrams are written the way they are."
tags: [design, docs, reference, api, mermaid, mcp, cli, live]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-25T22:40:00Z }
stale_after: 2027-06-25T00:00:00Z
sources:
  - id: renders
    resource: "The two diagrams drawn on the development Mac on 25 December 2026 with the Mermaid inside VS Code's built-in Markdown preview (12.2.0) and the one inside another VS Code extension (11.16.0), each with its own defaults, in the default and dark themes, in a column 860 px wide"
    title: "Renders of the API map's diagrams with Mermaid 11.16.0 and 12.2.0"
    author: claude-code/claude-fable-5-2
---

# What it is

`docs/reference/api.md`, "Otto's API at a glance", is one page for a person
who wants to know what Otto can be asked to do without reading two
references: a diagram of the ways in (the CLI, the MCP server, the slim MCP
profile, `otto live`, flows) through the helper to what it drives, a second
diagram with every verb in the card of its group and coloured by what it
touches, a table of every MCP tool and action with a note, the commands only
the CLI has, and the experimental ways in. It was added in
December 2026 on one condition: it has to change when the API changes.

`scripts/gen_reference.py` writes it beside `cli.md` and `mcp.md`, and
`--check`, which CI runs on macOS, covers it like the other two.

# What is read and what is judged

Read from the build, so it can't be wrong:

- the MCP tools and each tool's `action` values, from `otto mcp`'s
  `tools/list`;
- the CLI's commands and subcommands, from `--help`, as the CLI reference
  already reads them;
- the slim profile's tools, from `otto mcp --slim`;
- the lines of `otto live`, from `otto live --describe --pictures`: a line
  of that text is a command when it starts with a word in small letters.

Judged, in tables at the top of the script: the group a verb belongs to (one
of eight, each a purpose), what it touches (the tier), and a one-line note.
`API` holds the MCP tools and actions, `CLI_ONLY` the commands with no tool,
`LIVE_LINES` the MCP verb each live line runs as (`EVERY` for a line that
covers all of a tool's actions, which takes the furthest tier of theirs),
`LINE_NOTES` what else one runs as, `SLIM_TOOLS` the slim profile's three.

The script stops before writing anything, with a list of what to add or
remove, when the two disagree:

- a tool, action, CLI-only command, live line or slim tool that no table
  classifies, or a table entry for one that is gone;
- a tool that gained or lost its actions;
- a live line that points at a verb `API` doesn't have;
- a tool a table says only reads while the server doesn't mark it read only
  (`readOnlyHint`), or the other way round. `UNMARKED_READS` names the
  exception: `collect`, which scrolls the list it reads.

So a pull request that adds an action can't pass CI until someone has
decided what the action touches. A CLI command counts as covered by a tool
of the same name (`sim` by `simulator`, `build` by `build` and
`build_status`) and by the actions of `act` and `pointer`, which the CLI has
as commands of their own; a subcommand counts as covered by the action of
the same name, which is how `record frames` and the three `flow` subcommands
come out as CLI only. If `otto live` or the slim profile leaves the
experimental stage and shows in `--help`, it turns up as an unclassified
command, which is the moment to give it a place of its own.

# The tiers, and the calls that needed thought

- **Reads**: changes nothing. **Acts**: changes something in the app it
  names and leaves the user's front app, cursor and keys alone. **Takes**:
  needs the front, the real cursor, an app's key window or the clipboard.
  **Housekeeping**: Otto's own setup, control and files.
- A verb gets the tier of what it does by default, and the list under the
  table says where it reaches further: a click is "acts" because it goes to
  the window in the background, though a text field, a sheet, `modifiers` or
  `real` gets the real mouse ([actions](/design/actions.md)).
- `key` is "takes" though it moves nothing on screen: background keys go to
  the app's focused window, so it depends on, and with `window` changes,
  which window that is. `paste` takes the clipboard and, for an app that
  isn't in front, the front.
- `collect` and `read` stay "reads": what they scroll, they scroll in the
  background, and `read` puts a table back.
- `simulator` and `android` are "acts" but for `list`, which only lists. The
  first sketch had both whole as "acts".
- A live line has no tier of its own: it gets the tier of the verb it runs
  as, read off `LiveSession.execute`. That makes `menu` "takes", since it is
  `menu-select` with its default of bringing the app forward; the first
  sketch had it as "acts".
- `steps`, `flow run` and the slim profile's `do` are "acts" with the note
  that they touch whatever their steps or lines touch.
- The notes describe a Mac. On Linux clicks and keys are real input, which
  the list under the table says with a link to the Linux guide.

# Why the diagrams are written as they are

GitHub draws a `mermaid` block itself, so the page needs no pictures in the
repository. Which Mermaid version GitHub runs wasn't checked; the diagrams
were drawn with two versions and written to come out the same in both.[^renders]

- **Each diagram starts with a config block** that pins the dagre layout,
  the classic look and labels that wrap at 200 px. Those are the defaults
  of Mermaid 11.16.0. The 12.2.0 inside VS Code lays flowcharts out with ELK
  and wraps labels at 120 px unless told otherwise, and with that the verb
  map came out as one column 392 px wide and 3,000 px tall. With the block,
  11.16.0 and 12.2.0 draw the same map, about 1,115 by 1,376 px, which is
  860 by 1,060 px in a column 860 px wide, about the width of a page on
  GitHub.
- **The verb map is a subgraph for each group** with up to four boxes, one
  for each tier, and no links between the boxes. Boxes without links land on
  one rank, so each card is a row in the order written: reads, acts, takes,
  housekeeping.
- **Invisible links (`~~~`) between the subgraphs** put the cards where they
  are: two chains run from the key to the experimental card, one through the
  odd groups and one through the even ones, which gives two columns. Without
  any links Mermaid 11 puts all ten cards in one row 6,000 px wide, the last
  one written first.
- **A line in a box is at most 24 characters** and breaks only between
  verbs. Mermaid wraps anything wider than 200 px itself, at any space,
  which left single verbs on lines of their own and would split a command of
  two words such as `record frames`.
- **Fills are light with their own dark text**, so they read in GitHub's
  light and dark themes; "takes" also has a thicker border. Housekeeping has
  no fill and no text colour: a pale fill looked the same as "reads" in the
  dark theme, and without one its text takes the theme's colour.
- Node and class names avoid Mermaid's reserved words (`end`, `class`,
  `style`, `default`), and no class shares a name with a node.

# Checking a change

`swift build`, then `python3 scripts/gen_reference.py`, and `--check` is
what CI runs. To see the diagrams before pushing, open the page in VS Code's
Markdown preview, which draws `mermaid` blocks with the Mermaid it ships.

[^renders]: Renders of the API map's diagrams with Mermaid 11.16.0 and 12.2.0
