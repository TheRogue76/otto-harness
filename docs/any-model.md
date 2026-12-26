# Connect any model

Otto's MCP server has three tools, small enough to stay loaded in any model's context:
their definitions come to about 1,500 tokens.

| Tool | What it does |
|---|---|
| `look` | Lists what is in an app's window, one element after another. With no app, lists the running apps and how many windows each has. |
| `do` | Runs commands in an app's window, one per line and any number in one call, and answers each with one line. |
| `see` | A picture of the window or of one element, as an image. |

There are two ways to use it: from a host that speaks MCP, or from a loop you write
yourself around a model's endpoint, for which an [example](examples/mcp_host.py) is
included. For Claude Code, Codex, Cursor, Gemini CLI and opencode, `otto setup` does the
connecting; see [Getting started](getting-started.md).

## From a host that speaks MCP

Register the server under whatever the host calls its MCP servers:

```json
{ "mcpServers": { "otto": { "command": "/opt/homebrew/bin/otto", "args": ["mcp"] } } }
```

Give the command its full path, the one `which otto` prints: desktop apps don't start
servers through your shell, and won't find `otto` by its name alone. Two options go after
`mcp`:

- `--no-pictures` leaves `see` out, for a model that can't take images.
- `--background-only` keeps the agent off your mouse, keyboard and front app; see
  [Working unattended](unattended.md).

The tools are marked as always loaded, so a host that otherwise has the model search for
tools, as Claude Code does, gives it these from the start.

## What the model writes and reads

A `look` at the test app, then a `do` with four lines:

```
look  app: Harness Fixture
= b1 window "Harness Fixture" | b4 text "0" #count-value | b5 button "Increment" | b9 textfield "Name" | b10 text "Hello, nobody" #greeting | …

do    app: Harness Fixture
      press "Increment"
      set "Name" Ada
      read b10
      press "Nope"
= b4 text "0" → "1"
= b9 textfield "" → "Ada"; b10 text "Hello, nobody" → "Hello, Ada"
= Hello, Ada
! Nothing matches “Nope”. look lists what is there.
```

A reply starts with one of three marks:

| Mark | Meaning |
|---|---|
| `=` | The line ran. What follows is what changed in the window, and where the keyboard focus went if it moved; `= sent; nothing has shown yet` when nothing was seen to change so far, and `= ok` when it is as asked with nothing else to say. |
| `!` | The line failed, and why. The lines after it are not run; each gets `! not run: the line before it failed`. |
| `~` | A change that landed after a reply had already been given. When it came after the last call had answered, it opens the next answer as `~ after your last call: …`. |

An element is named the way a listing prints it: by its ref (`b5`), its label in double
quotes (`"Increment"`), its role and label when several share a label
(`button "Increment"`), or its identifier (`#greeting`). Refs are shorter and exact;
labels work without a `look` first. Refs start with a letter that changes each time Otto
starts, and a field can be named by the text beside it when it has no label of its own.

Every line is in the [reference](reference/lines.md). The model learns the
rest the same way: the line `help` lists them, and `help launch` gives one command's
options with an example.

A few lines are taken as they were meant, because models write them: `press tab` sends
the tab key unless something in the window is labelled exactly "tab", `wait 2` pauses for
two seconds and isn't a wait for the text "2", and a colon before a command is ignored.

A text runs to the end of its line. A line break in one is written `\n` inside double
quotes, `paste "Dear all,\nthanks"`; a quote that isn't closed on its line is refused, so
that the lines after it don't run as commands. `lines` also takes a list of texts, one
command each, where a text may hold real line breaks.

## Writing the loop yourself

The [example host](examples/mcp_host.py) is a short Python script with no dependencies,
for any endpoint that speaks the OpenAI chat API with tool calls (llama.cpp, LM Studio,
Ollama, oMLX and others):

```bash
python3 docs/examples/mcp_host.py --model <name> "Work out 27 × 46 in Calculator and tell me the result"
```

It expects the endpoint at `http://127.0.0.1:8080/v1`, where llama.cpp's server listens;
give another with `--endpoint` (LM Studio's is `http://127.0.0.1:1234/v1`, Ollama's
`http://127.0.0.1:11434/v1`, oMLX's `http://127.0.0.1:8000/v1`). An endpoint that wants a
key gets it from the environment variable `OPENAI_API_KEY`. `--extra` takes JSON to add to
each request, which is where a model's thinking is turned on or off; for Qwen on llama.cpp
and oMLX that is `--extra '{"chat_template_kwargs": {"enable_thinking": false}}'`.

What it does, and why:

1. **Start one `otto mcp` for the task** and keep it. The server speaks JSON-RPC, one
   message a line, on its input and output.
2. **Use the server's instructions as the system prompt** and its `tools/list` as the
   model's tools. Nothing else has to be explained to the model.
3. **Pass each call on, and its answer back**, as text. A failed line comes back as a `!`
   line, which the model can put right; don't answer for it.
4. **Give pictures as images.** The example runs without `see` unless you pass
   `--pictures`, for a model that can take images.
5. **Stop when the model answers without a call.**

## Pictures

- A point in a later line, `click 220,300`, is a pixel of the last picture of the window;
  before any picture it is refused. The model writes the pixel it sees; Otto works out
  where that is in the window.
- Pictures are at most 768 pixels on their longest side, because a picture's size is what
  a model's reading time goes by. For a small target, ask for a picture of the element it
  is in.
- `see` is a line of `do` too, so a call can act and end in a picture.
- For text that is drawn and isn't an element, the lines `find ocr <text>` and
  `wait ocr <text>` read the window's pixels and answer with points to click, and
  `click ocr "<text>"` clicks it.

## Staying in control

Pairing, the policy file, stopping agents, the journal and the pause while you're using
the mouse and keyboard all apply as they do to any agent (see
[Staying in control](security-model.md)). When Otto isn't ready, because the helper is
missing, a permission isn't granted, you haven't allowed the agent or you stopped it, the
first call's answer says so and what you have to do; `otto doctor` in a terminal checks
all of it.

## What to expect

- **An action answers before the app has finished.** What lands later comes as a `~` line
  with the next answer. Everything that reads (`look`, `find`, `read`, `see`, `expect`,
  `tabs`…) first waits for the window to settle, so put a `look` or a `see` after the last
  action, in the same `do`, to get the window as it ends up. When the next step depends on
  something that takes longer, write `wait <text>`: it answers when that text shows.
- **A picture taken straight after an action** waits for that action's changes first. An
  app that repaints late can still be caught before it has; `see` again, or `wait` first.
- **A label names the element that holds those words**, which for `read` and `see` may be
  a caption and not the control beside it. Use the ref from `look` when it matters.
- **A field on a Mac may keep its text only when editing ends.** When nothing else in the
  window took the text, `set` says `nothing else in the window took it: if it should show
  elsewhere, key tab or key return ends the editing`.
- **Nothing hangs for good.** Otto gives up on a request that takes far longer than it
  should, and says so. A call the host cancels stops before its next line.
- **The first `look` at a Chromium or Electron app** takes four or five seconds, while the
  app turns its accessibility on. Later ones don't.
- **The real mouse** is used only when a click can't be made in the background;
  `click real <el>` asks for it, as `key real` and `type real` do for the real keyboard.
  On a Mac real input brings the app to the front, and gives the front back afterwards.
