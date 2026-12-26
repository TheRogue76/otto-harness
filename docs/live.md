# Otto live: fast local models (experimental)

A model that runs on your own machine can answer in a fraction of a second. Driving
Otto through MCP, most of a task then goes on things that aren't the model thinking:
reading the definitions of 24 tools (about 10,000 tokens) and waiting for each action to
settle before its reply comes. Otto live is a leaner way in for such models:

- one command per line and one line back, on one connection;
- a prompt of about 400 tokens in place of the tool definitions;
- replies that come as soon as Otto has read the window once after an action, with
  whatever changes later sent on as it lands.

On the two machines it was measured on, the same small task took half to two thirds of
the time it took through MCP, and a model that needed 16 seconds to read the tool
definitions cold read the slim ones in 2.

Otto live is experimental: `otto live` and `otto mcp --slim` don't show in `--help` yet,
and the lines may still change. Nothing about what an agent is allowed to do is different
in live mode; see [Staying in control](#staying-in-control).

There are two ways to use it:

- **`otto live`**, for a loop you write yourself around a model's endpoint. This is the
  fastest, and an [example](examples/live_host.py) is included.
- **`otto mcp --slim`**, for a host that speaks MCP and that you can't change.

## A session

`otto live -a <app>` operates one window of one app (`-w` picks a window by its title or
ID). It reads commands from standard input, one per line, and writes one line back for
each:

```
$ otto live -a "Harness Fixture"
look
= b1 window "Harness Fixture" | b4 text "0" id=count-value | b5 button "Increment" | b9 textfield "Name" | b10 text "Hello, nobody" id=greeting | …
press "Increment"
= b4 text "0" → "1"
set "Name" Ada
= b9 textfield "" → "Ada"; b10 text "Hello, nobody" → "Hello, Ada"
read b10
= Hello, Ada
press "Nope"
! Nothing matches “Nope”. look lists what is there.
```

A reply starts with one of three marks:

| Mark | Meaning |
|---|---|
| `=` | The line ran. What follows is what changed in the window, and where the keyboard focus went if it moved; `= ok` when nothing was seen to change yet. |
| `!` | The line failed, and why. Lines already written after it are not run; each gets `! not run: the line before it failed`. |
| `~` | A change that landed after a reply had already been sent. It comes on a line of its own, before the next reply. |

An element is named by its label in double quotes (`"Increment"`) or by its ref from a
listing (`b5`). Refs are shorter and exact; labels work without a `look` first. The
session above is from Linux. On a Mac refs look like `z1885`, with a letter that changes
each time Otto starts, and a field can be named by the text beside it when it has no label
of its own.

The app has to be running, with a window, before the session starts: open it yourself or
run `otto launch <app>`.

## The prompt

`otto live --describe` prints the text to give your model. It is the whole grammar:

```
$ otto live --describe
You operate one app window by writing commands, one per line, and nothing else. Each line gets one line back.
look              list the window, each element as: ref role "label" state
look <el>         list only what is inside one element
find <text>       elements whose label or value holds the text, in view or not
…
```

The line `help <command>` gives a command's options with an example, so the list can stay
short.

Add one sentence of your own saying how the model should finish, since that is between
your loop and the model: the example uses `done <answer>`.

## Writing the loop

The [example host](examples/live_host.py) is a short Python script with no dependencies,
for any endpoint that speaks the OpenAI chat API (llama.cpp, LM Studio, Ollama, oMLX and
others):

```bash
otto launch Calculator
python3 docs/examples/live_host.py --app Calculator --model <name> "Work out 27 × 46 and tell me the result"
```

It expects the endpoint at `http://127.0.0.1:8080/v1`, where llama.cpp's server listens;
give another with `--endpoint` (LM Studio's is `http://127.0.0.1:1234/v1`, Ollama's
`http://127.0.0.1:11434/v1`, oMLX's `http://127.0.0.1:8000/v1`). An endpoint that wants a
key gets it from the environment variable `OPENAI_API_KEY`. `--extra` takes JSON to add to
each request, which is where a model's thinking is turned on or off; for Qwen on llama.cpp
and oMLX that is `--extra '{"chat_template_kwargs": {"enable_thinking": false}}'`.

What it does, and why:

1. **Start one `otto live` for the task** and keep it. Starting a new one for every
   command gives the speed back.
2. **Stop the model at the first newline**, so that it writes one command and sees its
   reply before it writes the next. This is the reliable way. A model allowed to write
   several lines at once will sometimes write its answer in the same breath as the
   commands whose replies it hasn't seen.
3. **Send the line, then read until a line that starts with `=` or `!`.** Any `~` lines
   that come first belong to the command before; give them to the model too.
4. **Give the reply back as the next user message** and ask for the next line.
5. **Don't answer for the model.** A line that isn't a command gets a `!` reply saying
   so, which costs a turn but puts it right.

The numbers in this guide were measured with the model's thinking turned off. For tasks
that need pictures it can be worth turning on; see below.

A few lines are taken as they were meant, because models write them: `press tab` sends
the tab key unless something in the window is labelled exactly "tab", `wait 1` is a pause
and not a wait for the text "1", and a colon before a command is ignored.

## Pictures

A model that can take images can look at the window:

- `otto live --describe --pictures` adds the lines about pictures to the prompt.
- `see` answers `= picture <file> 440x648`: a PNG of the window. `see <el>` is a picture of
  one element. Attach the file to the model's next message. With `--inline-pictures` the
  reply carries the picture as a data URL in place of the file's name, which is what the
  example uses (`--pictures`).
- A point in a later line, `click 220,300`, is taken as it is in the last picture of the
  window; before any picture it is refused. The model
  writes the pixel it sees; Otto works out where that is in the window.
- Pictures are small on purpose, at most 768 pixels on their longest side, because a
  picture's size is what a model's reading time goes by. For small targets raise it:
  `--picture-size 1200`. Where it was measured, a model clicking squares 30 points wide hit
  2 of 3 at 768 and 3 of 3 at 1200.

With pictures, some models start explaining themselves before each command ("Let me first
get a picture of the window"), and every such line costs a turn. No wording in the prompt
cured this where it was measured: 14 to 20 such lines in nine runs, whatever the prompt
said. Turning the model's thinking on did (5 lines, and every task right), at the price of
the thinking's time.

## A host that speaks MCP

`otto mcp --slim` is the same thing behind three tools, for hosts where you can't write
the loop:

```json
{ "mcpServers": { "otto": { "command": "/opt/homebrew/bin/otto", "args": ["mcp", "--slim"] } } }
```

Give the command its full path, the one `which otto` prints: desktop apps don't start
servers through your shell, and won't find `otto` by its name alone.

| Tool | What it does |
|---|---|
| `look` | Lists what is in an app's window. With no app, lists the running apps and how many windows each has. |
| `do` | Runs lines like the ones above in an app's window, any number in one call, and answers with each line's reply. |
| `see` | A picture of the window or of one element, as an image. `--no-pictures` leaves this tool out, for a model that can't take images. |

Its tool definitions come to between one and two thousand tokens where the full server's come to ten
thousand. A change that lands after a call has answered opens the next call's answer as
`~ after your last call: …`. A model behind `do` tends to write several lines in one
call, which makes this as fast as a loop of your own.

## Staying in control

Live mode changes how fast replies come, not what an agent may do: pairing, the policy
file, stopping agents, the journal and the pause while you're using the mouse and keyboard
all apply as they do to any agent (see [Staying in control](security-model.md)).

- The first time an agent uses live mode, Otto asks you once to allow it, as it does for
  pairing.
- While a live session is open, the menu bar panel shows it as one (a notification on
  Linux).
- The journal records each live command with the time it started, to the millisecond.

## What to expect

- **A reply can come before the app has finished.** That is the point, but it means
  `= ok` is sometimes followed by a `~` line with the change. When the next step depends
  on something that takes time, write `wait <text>`: it answers when that text shows.
- **A picture taken straight after an action** waits for that action's changes first. An
  app that repaints late can still be caught before it has; `see` again, or `wait` first.
- **A label names the element that holds those words**, which for `read` and `see` may be
  a caption and not the control beside it. Use the ref from `look` when it matters.
- **A field on a Mac may keep its text only when editing ends.** When nothing else in the
  window took the text, `set` says `nothing else in the window took it: if it should show
  elsewhere, key tab or key return ends the editing`.
- **The first `look` at a Chromium or Electron app** takes four or five seconds, while the
  app turns its accessibility on. Later ones don't.
- **The real mouse** is used only when a click can't be made in the background, as with
  the other commands; `click real <el>` asks for it. On a Mac a real click brings the app
  to the front, and real clicks that follow one another keep it there until they stop.
