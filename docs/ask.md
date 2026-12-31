# Asking in plain words

`otto ask` does what a short request says, with no AI and no account:

```bash
otto ask open Safari
otto ask -a Safari scroll down a bit
otto ask -a Notes "type hello and press return"
```

It turns the request into [lines](reference/lines.md) and runs them, in the background where the
app takes that. Each line is shown before its reply, so you can see what was understood. Say which
app with `-a`, unless the request names it.

| To | Say |
|---|---|
| Scroll | “scroll down”, “scroll up a bit”, “scroll down two pages”, “scroll to the top” |
| Press something | “press Save”, “click the Sign In button”, “double click notes.txt”, “right click Report” |
| Fill in | “type hello”, “put Ada in the Name field”, “set Volume to 50” |
| Switch | “turn on Wi-Fi”, “uncheck Send updates” |
| Use the menus | “choose Export from the File menu” |
| Use keys | “press return”, “press command shift T”, “undo”, “copy”, “save”, “select all” |
| Move around | “next tab”, “new tab”, “go back”, “reload”, “go to example.com”, “zoom in” |
| Use windows and apps | “open Safari”, “switch to Notes”, “quit Mail”, “full screen”, “minimize”, “open the Downloads folder” |

“Please”, “can you”, “hey Otto”, “um” and “okay, so” make no difference. A request it doesn't know, or one that only
points at something (“click that”), does nothing and exits with 64. When nothing in the window has
the name you gave, the reply says so.

Ask your AI where something is, as in “where do I export this?”, and it can show you: a ring around the
button and a note beside it for a few seconds. On Linux this needs GNOME with the Otto extension, KDE
Plasma or Sway.

It asks nothing before it acts, as `otto do` doesn't, unless you turn on [Ask me before](security-model.md#asking-you-first).

## The bar, on the Mac

Open Otto (from its menu bar icon, the gear, **Open Otto**) and press **Set up** beside **Talk to
Otto**. It has four short steps: you say “scroll down” to a practice page, pick your AI or none, pick
the keys, and try a request. You can leave at any step, and change everything later under **Talk**.

**To type**, press ⌃Space in any app. A small bar opens at the top of the screen: type the request,
press Return, and it's done in the app in front, which stays in front. An app you ask for, as in
“open Safari”, comes to the front. The bar closes by itself; Esc closes it before, and ⌃⌥⌘. stops a
request.

**To speak** (on Apple silicon), press **Download** beside **Speech model** under **Talk** once, about
630 MB, then hold ⌃Space and say it. Each part is done as soon as you have said it, at a comma or the end of a sentence, while
you go on speaking, and letting go ends the last one. Otto never waits for you to be quiet: hold the keys again while your AI is at work and say more, and it
goes by that with its next step, whether it is a correction or something more to do. A correction can come too late for a step
that is done, so turn on [Ask me before](security-model.md#asking-you-first) for those you can't take back. What you say becomes text on your Mac, with a speech model
that runs there, and is never sent anywhere. The model is Parakeet Ultra by Moondream, made from NVIDIA's
Parakeet, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), run by
[FluidAudio](https://github.com/FluidInference/FluidAudio). The microphone is on only while you hold the keys; pick which one under **Talk**.
If Otto hears nothing, **Try it** there shows whether any sound comes. A Bluetooth headset needs a
moment to turn its microphone on: speak once the bar says “Speak now”.

**To speak without holding the keys**, turn on **Always listening** under **Talk**. Press ⌃Space once and
say one thing after another, with or without pauses; each sentence is done as you go on. Everything you say
goes to the AI you picked, which leaves alone what isn't meant for it, though it can be wrong about that. Escape stops what is
being done, and pressed again it stops the listening, as
⌃Space does; Escape still reaches your app too. The bar stays on screen as long as the microphone is on. If you picked no
AI, Otto does the requests it knows.

**To dictate**, say “now write this”, and then the text.

**Answers** of a sentence show in the bar. A longer one comes on a card with **Copy**, which stays until
you close it, and when the answer is about something on screen, Otto points at it.

- It's off until you turn it on. Requests it knows never leave your Mac.
- **For other requests**, pick an AI provider, in the setup or under **Talk**. It starts as none.

  | Provider | With your own tool | With an API key |
  |---|---|---|
  | Claude | Claude Code | yes |
  | OpenAI | Codex, 0.179.0 or newer | yes |
  | Gemini | | yes |
  | OpenRouter, DeepSeek | OpenCode | yes |
  | Local model | | Ollama, LM Studio or any server that speaks OpenAI's form |

  With a tool, Otto starts the one you have, signed in as you are, with none of its own tools, so it
  can only write steps. With a key, Otto shows the provider's own list of models; the key stays in
  your keychain. A server outside your network has to be https.

  Whoever you pick gets your request, what you said and what was done before it, the names of the apps that are
  open and the text of the window in front, and writes lines that Otto runs as they come. Where a window
  has little text to read, or when the AI asks for it, it gets a picture of that window too. Each way a
  request can go is drawn in [How talking to Otto works](how-talking-works.md). The bar
  turns orange and shows them, with a stop button. It asks nothing before it acts unless you turn on
  [Ask me before](security-model.md#asking-you-first), so mind what you ask in apps where a step
  can't be undone.
- **Apps go by what you call them**: “open Chrome” is Google Chrome, “VS Code” is Visual Studio
  Code. When several match, the bar asks which one, and you say it, type it or click it: “the second
  one”, “the beta one”, or its name. “Never mind” drops it.
- **Say “in the background”** before or after a request and it's done behind the app you're in. A
  step that only works in front, such as a menu command, comes forward for a moment and your app is
  put back.
- **Go on from what you asked before**: `again` repeats the last request, and `more` or `a little more`
  scrolls on. The AI you picked is told what you said, what was done and what it told you since Otto was started, so “make that
  eleven”, “open the second one” and “what did I have you write this morning?” work.
- What you ask is your own doing: it needs no pairing, stopping the agents doesn't stop it, and it
  doesn't wait for an agent that is working in the same window. The policy file applies to it, and
  the journal lists it under “You”, without what you type into apps.
- If you use several keyboard layouts, macOS may use ⌃Space to switch between them. Pick other keys
  under **Talk**.

## The bar, on Linux

The same bar. It needs GNOME with the Otto extension, KDE Plasma or Sway, since Otto has to know which
window you're in and give it the keyboard back.

Open Otto's window (**Otto** in your app menu, or **Open Otto** from its tray icon) and press **Set up** beside **Talk to Otto**, on
**Home** or under **Talk**. It has four short steps: you send “scroll down” to a practice page, pick your
AI or none, pick the keys, and try a request. GNOME and KDE show their own dialog for the keys, where
you can pick others than Ctrl+Alt+Space. You can leave at any step, and change everything later under
**Talk**.

**To type**, press the keys in any app, type the request and press Return. Your app has the keyboard
again while the request runs, and the bar closes by itself. Press the keys again or Esc to close it
before; the stop shortcut stops a request. **Ask Otto** in the panel opens the bar too.

**To speak**, hold the keys and say it. As on the Mac, each sentence is done while you go on speaking, and
you can speak again while your AI is at work. It is off until you download what hears you, in the first step of the setup or
under **Speaking** on the page **Talk**:

- **What is downloaded**: a speech engine (sherpa-onnx) and the speech model Parakeet Ultra, about 480 MB
  from the sherpa-onnx project on GitHub. They take about 680 MB on the disk, and about 1.2 GB of memory
  while Otto listens and for 3 minutes after. Otto checks them before it uses them, and you can cancel
  at any time.
- **If you spoke to Otto before 3.1.0-alpha.11**, it needs this download once more, for the better model. Until then
  the keys open the bar for typing, and it says what is missing. The old files are removed once the new
  ones are there.
- **What it needs**: `pw-record` (package `pipewire-bin` on Debian and Ubuntu, `pipewire-utils` on
  Fedora) or `parec` (`pulseaudio-utils`), and `bzip2`. The page **Talk** says when they're missing.
- **Your voice stays on your computer**, where it becomes text. If you picked an AI, it gets that text
  for requests Otto doesn't know, as when you type. The microphone is on only while you hold the keys, or
  as long as you have it always listening; pick which one under **Speaking**.
- **“Let go of the keys to go on”** shows on GNOME and KDE when a request needs the mouse or keyboard, such
  as a new tab or typing, which the keys you hold would get into. Scrolling, switching tabs and pressing
  buttons go on while you hold them.
- **With a Bluetooth headset**, keep holding the keys until the bar says “Speak now”. While a headset plays
  music its microphone is off, and it takes a few seconds to turn on; what you say before that is lost. The
  bar says “Getting your headset ready…” meanwhile. Until about two seconds after you let go, music
  on the headset sounds worse. A built-in, USB or wired microphone hears you at once; to use one, pick it
  under **Speaking**.
- **It hears English**, one voice at a time: when somebody else talks beside you, it often mishears.
- **To remove it**, press **Remove…** beside **Speech files**. That deletes the engine and the model and
  turns speaking off.
- Speech model: [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by Moondream, from NVIDIA's
  Parakeet, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), converted by the sherpa-onnx
  project. Speech engine:
  [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), under the [Apache License
  2.0](https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.4/LICENSE).

**To speak without holding the keys**, turn on **Always listening** under **Speaking**. Press the keys once
and say one request after another; press them again to stop. It works as on the Mac, described above, and you
go on working in your app meanwhile: the bar never takes the keyboard. Three things to know:

- **Escape works here too, and your app doesn't get that one press.** Otto takes Escape only while it listens,
  and no other key. With Shift, Ctrl or Alt it still reaches your app. On GNOME this needs the Otto extension
  that comes with this version, which counts after you log out and in; until then, use the shortcut. On
  Sway, Escape stays yours in binding modes of your own, such as `resize`.
- **With a Bluetooth headset**, music plays in call quality as long as Otto listens.
- **If the microphone goes away**, listening ends and the bar says why.

**Longer answers** come on a card, as on the Mac. It never takes the keyboard by itself. Press the keys to
open the bar above it, and Tab gets you to the answer and to **Copy**; Esc closes both.

If another app has the same keys, GNOME doesn't say so, and the bar may never open. The page **Talk**
then names that app: turn **Ask Otto** off and on, and pick other keys in the dialog. `otto
doctor` says the same of the stop shortcut, and `otto permissions grant` lets you pick others for it.

**On Sway** there are no such shortcuts, so bind the keys yourself, in `~/.config/sway/config`:

```text
bindsym Ctrl+Alt+space exec otto ask
```

To speak as well, Otto has to know when you let go. Use these two lines in place of that one:

```text
bindsym --no-repeat Ctrl+Alt+space exec otto ask --pressed
bindsym --release Ctrl+Alt+space exec otto ask --released
```

`otto ask` with no request opens the bar on GNOME and KDE as well, and with **Always listening** on it starts
and stops the listening. Only you can open it that way: an
agent that tries is refused.

- **It asks nothing before it acts** unless you turn on [Ask me before](security-model.md#asking-you-first)
  on the page **Rules**. The question then comes on a card below the bar.
- **For other requests**, pick one of the providers in the table above under **Your AI** on the page
  **Talk**; it starts as **No AI**. Open one to use your own Claude Code, Codex or OpenCode, or to
  type an API key and pick a model. The note below the list says who gets what.
- **A key is kept in your desktop's keyring** (GNOME Keyring, KWallet or another Secret Service), and
  nowhere else. It is stored once the provider has taken it, sent only to the address you typed it for,
  and gone with **Forget the key**. If the keyring is locked, your desktop asks for its password when
  you open the bar. With no keyring Otto can't keep a key; use a tool or a server that needs none.
- **For a model of your own**, open **Local model**, press **Ollama** or **LM Studio** or type your
  server's address, press **Connect** and pick a model. A server outside your network has to be https.
- **Apps go by the names your menus show**, so “switch to Text Editor” finds the one that is open.
- If you go to another window while you type, the bar stays; press the keys to have it back, over the
  window you're in then. A window that an agent opens meanwhile doesn't keep the keyboard from the bar,
  though a letter may land in it.
- **Agents can't use the bar, the panel or the window**: they can't press, click or type in them. While the bar has
  your keyboard, they can't use the real mouse and keyboard at all; what an agent is typing stops, it's
  told how far it got, and it can go on once you've closed the bar.
- On Sway, an app that is full screen leaves it while you type, and goes back to it when the request runs.
