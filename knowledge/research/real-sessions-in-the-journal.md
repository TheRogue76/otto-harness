---
type: Analysis
title: "How agents really use Otto: a month of the journal"
description: Otto's journal of 220 real agent sessions (27 November to 25 December 2026) read for how often an agent goes back to its model; four in five acting turns carry a single action, the turn after an action is only a look 64% of the time, and the model's pauses are 85% of a session against 14% for Otto's own work, so the trips to the model are what cost.
tags: [journal, measurement, usage, round-trips, performance, api]
status: stable
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
verified: { by: claude-code/claude-fable-5-2, at: 2026-12-26T00:22:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: journal
    resource: "`~/Library/Logs/otto/journal/*.jsonl` on the owner's MacBook Pro, the release helper's journal as it stood on 25 December 2026: 220 sessions from 27 November to 25 December, 14,379 entries, read with the scripts kept in `~/otto-live-rig/api-shapes/journal` (`load.py`, `turns.py`). Only counts and times were taken; no label, value, search text or app name was copied out"
    title: Otto's release journal, 27 November to 25 December 2026
    author: claude-code/claude-fable-5-2
---

# What was asked

The owner, weighing a new shape for the API: how much back and forth is
there in real use? How often does a run go back to the agent, which has
to think and then write the next thing?

The [journal](/design/journal-and-policy.md) holds every request the
release helper handled for an agent in the last 30 days, so it can
answer for the agents that have used Otto on the owner's Mac: 204
sessions from Claude Code, 13 from Distill, 3 from opencode.[^journal]

# How a turn is counted

The journal has no record of the model's turns, only requests and their
times. These files were written by 2.3.0 and earlier, so an entry's time
is when it was written, after the response, to the second (2.4.0 writes
the start to the millisecond). The gap an agent left before a request is
that request's time, less its duration, less the time of the one before.

A **turn** here is a run of requests with gaps under 1.5 s: what an
agent sent without stopping to think, whether as one `steps` call, as
several tool calls in one message or as a shell line with several
commands. A gap of 1.5 s or more starts a new turn. With 2.5 s instead
the counts move a little and the picture doesn't (over all sessions,
55% of turns hold one request instead of 60%).

`restrict` entries are left out: one opens every connection of a process
that works in the background only. They also mark out scripts: in 30
sessions every request has its own `restrict`, so each came from its own
command-line process, 17 requests to a turn on average. Those sessions
are programs looping over the CLI, not a model deciding step by step,
and the figures below leave them out.

# What the 190 model-driven sessions look like

13.9 hours inside sessions, 4,997 turns, 8,647 requests.[^journal]

| | |
|---|---|
| Requests in a turn, on average | 1.73 |
| Turns that hold a single request | 62% |
| Acting turns that carry a single action | 82% |
| Pause before a turn, median | 5.8 s (a quarter under 3.4 s, a quarter over 9.9 s) |
| Otto's own time, of the time in sessions | 14% |
| The pauses between turns, of the time in sessions | 85% |

By what a turn holds: 48% looks only, 34% actions only, 9% a look and
then an action, 7% an action and then a look.

By where the requests go: 66% to a browser, 29% to native Mac apps, 4%
to iOS simulators, under 1% to Android. With the script sessions
counted too, browsers take 74%.

# The look after the action

After a turn that ends on an action, the next turn is only a look 64%
of the time. It begins with a screenshot in 35% of cases, a snapshot in
15%, a read in 13% and a find in 9%. In a browser the next turn is only
a look 73% of the time, in a native Mac app 44%, on a simulator 40%.

Otto's list of changes doesn't prevent it. When the action's reply
listed changes the agent came back only to look 62% of the time; when
it listed none, 76%; after an error, 34%.

Those looks are 1,362 turns, 27% of all turns, and with the pause before
each they take 2.63 hours, 19% of the time in sessions.

# What it says about speed

Two ideas for 3.0, each with the most it could save in these sessions:

| Idea | Most it could save |
|---|---|
| The agent doesn't have to come back for the look | 19% of session time |
| Every action answers 0.45 s sooner | 3% of session time |

Both are ceilings: not every look could be spared, and an action can't
always answer that much sooner. But they are a factor of six apart. For
a model that takes seconds a turn, the number of trips is what costs,
and Otto's speed per call is a small part. For a local model that
answers in a second or less the balance shifts, which is what the
[otto live](/design/live.md) measurements were about.

# What the journal can't say

- Whether a session came through the CLI or the MCP server. Only the
  script sessions give themselves away, by their `restrict` entries.
- Why agents act one step at a time. In the
  [head-to-head](/research/api-shapes-head-to-head.md) Claude Sonnet,
  given whole tasks, sent several steps in one call with every API
  shape, the old one included. The tasks there were stated in full
  beforehand; real sessions explore.
- What the look after an action was for: checking the result, or finding
  the next thing to act on.

[^journal]: Otto's release journal, 27 November to 25 December 2026
