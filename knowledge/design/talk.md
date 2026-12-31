---
type: Design
title: "Talking to Otto"
description: "The design of the parts that serve a person directly, of which the requests Otto knows, as `otto ask`, and a bar to type or say them in are built: such a request runs as lines with no model, anything else goes to a model loop that reads the window as text and writes lines that run as they arrive, powered by a coding agent, an API key or a local model; the app window, the setup and the bar; and what the Mac's speech framework and a coding agent's command line offer for it."
tags: [design, voice, talk, model-loop, app, speech, draft]
status: draft
generated: { by: claude-code/claude-fable-5-2, at: 2026-12-26T21:30:00Z }
stale_after: 2027-06-26T00:00:00Z
sources:
  - id: canvas
    resource: a private design canvas, December 2026
    title: "Otto for people: app window, setup and talk bar (design canvas, private)"
    author: claude-code/claude-fable-5-2
  - id: speech
    resource: "The Speech framework's Swift interface in the macOS 27.2 SDK, read on 26 December 2026"
    title: Speech.framework, arm64e-apple-macos.swiftinterface
    author: Apple
  - id: cli
    resource: "`claude --help`, Claude Code 2.1.354, read on 26 December 2026"
    title: Claude Code's command line options
    author: Anthropic
  - id: heard
    resource: "`SpeechTranscriber` (en-US, volatile and fast results) given twelve phrases of the `say` voice in pieces of 100 ms, on the development Mac (M3 Pro), macOS 27.2, 26 December 2026"
    title: Speech to text on the Mac, timed
    author: claude-code/claude-opus-5-6
  - id: talks
    resource: "Conversations of 10 to 22 sentences given as text to the talk model and Claude Code's Haiku 5.5 in made-up windows of four apps, 31 December 2026; Claude Code asked for one answer to each step"
    title: Conversations with the shared history, tried
    author: claude-code/claude-opus-5-6
  - id: codex
    resource: "Codex 0.180.0 (`codex app-server`) against a stand-in for its model, without a network, in an ordinary conversation and an isolated one, and behind the bar in a private Sway desktop, 31 December 2026"
    title: Codex without its tools, tried
    author: claude-code/claude-opus-5-6
  - id: codex-readme
    resource: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/app-server/README.md
    title: Codex app server, isolated dynamic tools
    author: team:openai
  - id: live
    resource: "Five requests (press three times, set two controls, open and close a sheet, set a slider to about a third, a question) twice through the bar, each checked in the fixture, on the development Mac (M3 Pro), macOS 27.2, Claude Code 2.1.354, 27 December 2026"
    title: The bar with Claude Code, timed
    author: claude-code/claude-opus-5-6
---

The decisions behind this are in [Otto for people](/plan/otto-for-people.md).
Built so far: [the requests Otto knows](#the-requests-otto-knows), as
`otto ask`, and [the bar](#the-bar) for typing and speaking, off by default. What is marked as to be measured may change the rest.

# The loop

```mermaid
flowchart TD
    you["You speak or type"] --> sentence["Each sentence goes on as soon as it has ended"]
    sentence --> who{"Always listening, or is the AI at work or waiting for you?"}
    who -- yes --> brain["The thinking you chose, in a new conversation"]
    who -- no --> known{"Does Otto know all of it?"}
    known -- no --> brain
    known -- yes --> lines["Lines of do"]
    lines -- "it didn't work" --> brain
    brain -- "lines, as a stream" --> run["Runs each"]
    run -- "what changed" --> brain
    sentence -. "said while it works: with its next answer" .-> brain
    history[("The history: what was said, done and told")] --> brain
    lines --> history
    run --> history
```

- **A request Otto knows** is matched to [lines](/design/lines.md) and
  run. The lines already cover what the other tools' fixed commands do
  (`scroll`, `key`, `launch`, `menu`) and more, since `press "Save"`
  finds a control by its name with no model.
- **Anything else** goes to the thinking the user chose, with the
  request and the window's listing as text. It answers in lines, and
  each line runs when it is complete, while the next is still being
  written. A line's reply says what changed, which goes back, so a
  second question about whether the step worked is often not needed.
  When a line made something new appear, such as a sheet, the window is
  shown to the model again even if it said it was done: a small model often
  says so too soon ([measured](/research/talk-loop-timings.md)).
- **A picture is sent when it is asked for**, as an agent does with `see`, and
  by itself when a window lists next to nothing.
- **Each path a request can take is drawn** in
  [how talking to Otto works](../../docs/how-talking-works.md), with what is
  passed to the thinker in each round. A change to either belongs there too.
- While the user speaks, the window can be read, so the listing is
  ready when the speech ends. To be measured.

# The requests Otto knows

`SpokenRequest` in `HarnessClient` gives the lines for a request, or
nothing; `otto ask` runs them as `do` would. The bar will use the same.

- **Whole requests only.** Each form has to match from the first word to
  the last. A request that is half known is not known: “open Safari and go
  to example.com” goes to the thinking, since doing its first half and
  dropping the rest is worse than waiting.
- **What only points at something isn't known**: “click that”, “the first
  result”. Nor is a request with “then” in it.
- **Typed text is kept as it was given**, down to its full stop, and only
  “and press return” after it is read as more than text. “Type … into …”
  and “type … in the … field” set a field; a plain “in” doesn't, or “type
  the plan is in the old barn” would.
- **“Press delete” presses what is called Delete**; “press the delete key”
  is the key. Return, escape, tab, space and the arrows are always keys.
- **A control is named by its label alone**, without the kind of control
  said after it: people say button for a link. Several that fit are refused
  by the line, which lists them.
- **Tabs go through `tab next` and `tab previous`**, lines made for this:
  Safari in the background ignores all of ctrl+tab, cmd+shift+] and
  cmd+opt+right, which Chrome takes, while pressing the tab works in both.
- **`scroll down` with no element** was made for this too: the pointer over
  the middle of the window, which the session finds by reading its root.
- **English only so far.**

# The bar

`TalkModel` and `TalkSession` in `HarnessClient` hold what the bar does,
without a view, so a Linux bar can use them; `TalkBarController` in the
helper app holds the shortcut and the panel.

- **The helper calls itself over its own socket.** So a request goes
  through the parser, the policy and the journal like any other.
- **The caller is the person.** The kernel says which process a connection
  comes from, and one from the helper itself is `CallerIdentity.person`: no
  pairing, never stopped with the agents, no claim held or waited for, and
  nothing in the panel's activity, since orange means an agent.
- **No agent can ask as the person.** Otto already refuses to act in its own
  windows. Real keys were a way round it, ⌃Space and then the request: they
  are refused while a window of Otto's has the keyboard, and the bar drops
  key events that this process sent.
- **The panel takes the keyboard without activating Otto**, so the app in
  front stays there and is the one the request is for. While the request runs
  the panel gives the keyboard back.
- **A request that fails or isn't known stays in the bar** to be put right;
  one that worked closes it after 1.6 s.
- `otto spike talk-demo <request>` tries the bar in the test app, and in no
  other.
- Not yet: choosing the shortcut. ⌃Space is also the system's for the next
  input source, for people with several.

- **Holding the shortcut speaks.** The microphone starts with the press, so
  that no word is lost, and a quarter of a second later the bar shows that it
  listens. A shorter press drops the sound and leaves the bar to type in.
- **The microphone starts before the recognizer is asked for.** What it
  hears meanwhile is kept and passed on. Asking first took 250 ms the first
  time and lost the start of the first word. On letting go it stays on 60 ms
  for the piece it is filling, and the engine stops before its tap is
  removed: the other way round can crash Core Audio, which Freefall
  found.
- **Words before a request are skipped**: a greeting, “can you”, “um”,
  “okay, so”, “go ahead and”, and after it “please”, “for me”, “thanks”.
  Freefall and Opensky skip only their own name, “please” and “can you”,
  match the whole of what is left as Otto does, and give anything else to
  their model. Opensky, which can listen without a key, also keeps the last
  0.56 s from before speech is noticed, so that a soft first word stays.
- **The microphone is a second setting**, off as well, and macOS is asked for
  it only when that is turned on. The app is signed with the audio input
  entitlement, without which the hardened runtime refuses the microphone.
- **What is heard is read as typed** without its last full stop and, unless
  it is a text to type, without commas, which the recognizer puts where the
  speaker paused (“Press, command, shift, T.”).
- `otto spike talk-recording <file>` plays a recording to the bar, in the
  test app only, so all but the microphone can be checked without one.

Speech to text took 46 to 127 ms after the end of the sound for twelve short
phrases of a computer voice fed at the speed of speech, with the first words
shown about a second in. Eleven came out right; “Put Ada in” was heard as
“For data in”.[^heard] A name is easily misheard: giving the recognizer the
labels in the window first is worth trying.

Measured on the fixture, a request took 0.14 to 0.31 s in the helper. A scroll
to the top took 9 s, since it was sent as 500 wheel events, one a screen frame;
40 are enough however far it goes.

# Which app is meant

`KnownApp` in `HarnessClient` finds an app by what people call it, with no
model: its name, words of it (Chrome), its first words by their letters (VS
Code), or one letter wrong in a name of five or more.

- **One match opens; several are asked about**, even when one of them is
  called exactly what was said, since a beta or development copy beside an app
  is just when it isn't clear. The answer can be said, typed or clicked: a
  number or a place, the name, the words only one has, or “the normal one”.
  Another known request in its place is done instead; “never mind” drops it.
- **Quitting looks only among the apps that run.**
- **“Quit” alone waits until the user has finished**, or goes on with “and”:
  it quits the app in front, and words come in bursts, so “quit” can be heard
  half a second before the name of the app. “Quit.” and then a name isn't it
  either, since an engine that writes punctuation may put a full stop there.
- **This is the bar's and not the helper's.** Agents still have to give an
  app's whole name: a rule in the policy blocks an app by its name or bundle
  ID, and a looser name in the helper could get past it. The bar gives the
  helper the bundle ID it found.
- A model that writes `app <name>` gets the only match, or the one called
  exactly that; otherwise it is told which there are.
- The Mac's apps are read from the application folders and the folders in
  them, at the start and each time the bar opens. A request waits for the
  first read.

# What comes to the front

- **What the user asks to open or go to comes to the front**, since they
  are there to see it. That is the opposite of an agent's request, whose
  apps stay behind.
- **“In the background”, said before or after a request, keeps it behind.**
  In a text to type it counts only before.
- **Finishing the request comes first.** A step with no way to work behind,
  such as a menu command, comes forward even then; right after it the app the
  user was in is put back in front, unless they have gone to another. In
  Safari a menu command was in front for under a second.
- Opensky always works in front. Freefall's usual mode stays behind and
  brings an app forward only when opening it was the whole request.
- **A known request that finds nothing goes to the thinking**, if there is
  one: “choose New Window from Safari's File menu” reads as a known form and
  names nothing in the window. Nothing has been done by then.

A person's own request waits only 0.2 s for them to pause, where an agent's
waits up to 1.5 s (`UserActivity.pause`): the last thing they did was to ask,
and the wait is only for that Return to be over.

# The history

`TalkHistory` keeps what was said, each step with the app and what it answered,
and what the thinker told, asked or waited for, since Otto was started.

- **Otto keeps it, not the thinker.** Every request is a new conversation, for
  every provider. Tools differ in how long one conversation can go on, and
  OpenCode and a model at an address had begun a new one each time anyway. An
  open conversation that is reused was left out: it answers about half a second
  sooner, but it also behaves otherwise than a new one, which nobody can see.
- **Claude Code clears its own conversation** with `/clear`, which takes 0.2 s at
  most and is done after each request. It answers with a `conversation_reset`
  event; without that, another process is started.
- **The newest 300 entries are told**, up to 40,000 characters. Older ones are
  looked up with `earlier <words>`. No model writes a summary.
- **What it is waiting for is said beside the request.** Without “you were
  waiting for what they say now”, a text that sounds like small talk was
  taken for that.
- It is in memory only.

# While something is being worked out

- **It keeps going.** Nothing the user says holds a step back, and no pause is waited for. The first beta of 3.1 held every
  step from the first sound of a voice until they were quiet, and asked the thinker anew; somebody who kept talking, or a video
  that played, kept it from doing anything. What Otto may do is for the user's rules to say, also when a step turns out to be
  the wrong one: “ask me before” is the safeguard, not the loop.
- **What was said comes with the next message**, beside what the last answer's lines did. The thinker judges whether it
  is a correction, the rest of a sentence, more to do or nothing of its
  business. Otto has no word that means one of these.
- **The lines of an answer are all run first**, so a correction can come after a step it was about. Asking again after each
  line would slow down whoever talks about something else.
- **One stretch of talk is one conversation.** When an answer ends a part with nothing to tell the user, the loop waits for what
  they go on to say (`SaidMeanwhile.next`) and passes it on there. Each part as a conversation of its own lost half of a
  dictated letter: the thinker waited at a comma and the next one knew nothing of it, or took “if that helps” for small talk.
  It is told each time whether they are still speaking; without that it waited for more after the last word too. After 80
  answers the next part begins another conversation.
- **An answer with something to tell ends the conversation**, so that it is shown and not lost under the next one. It
  stays in sight for as long as it takes to read (`TalkModel.told`).
- **A request is for the app in front.** With the history the thinker went back to the app that was used before as soon as the one
  in front had no window it could work in. It is told so beside the window now. Of the requests Otto knows, one that fails since
  the app has no window, or since a scroll is at its end, is told to the user and doesn't go to the thinker; one that
  names something that isn't found still does.
- **What they say is new, also when it was said and done before.** Told never to do anything of the history again, the thinker did
  nothing at a second “scroll down”.
- **What is said while Otto does something by itself waits**, for the fraction of
  a second that takes.

# While the user is still speaking

- **A part ends at a full stop, a question or exclamation mark, or a comma, with two more words after it**
  (`SpokenPart.handable`), since the recognizer puts marks in and takes them back. A pause or letting go of the keys ends the
  last one. Commas count because Parakeet writes them between requests that are said in one go: “press it twice, then turn on
  the switch, and scroll down” was one sentence of seven seconds, and nothing happened before its end. A part that ends at a comma
  has three words at least or is known to Otto, so “no wait,” goes on with what follows. “Close this tab, no wait, not this one”
  closes it, which is accepted: the user's rules are the safeguard.
- **Words may be heard otherwise later.** What is left after the sentences that were handed on is found by the last letters
  before it (`SpokenPart.rest`), and what was handed on isn't given again: the speech model rewrites some earlier word in most
  long talks, and a thinker that got all of it once more could do things twice.
- **A question of Otto's own, such as which of two apps, holds nobody up.** What is no answer to it goes to the thinker as the next
  request.
- **Otto does all of a request or none of it.** `SpokenPart.known` takes what was
  said apart and gives nothing when a part is unknown; the thinker then gets the
  whole. With no thinker, what is known is done up to the first part that isn't.
- **A text to type goes to the thinker** when there is one, since “write an email
  to Sam saying I'll be late” is no text.
- **How far to scroll may come after the scroll has begun**, as in “scroll down
  two pages”: then only the rest of the way is left to go. A distance the
  scroll has gone already, as in “a bit”, adds nothing; scrolling back to it
  would look like a mistake.
- **Changes of mind are the thinker's to work out.** Otto has no code for
  “no, Safari”. Nor for words that were acted on and are heard otherwise
  later: those go to the thinker too.
- **The next part is for the app that was opened**, not the one the user was
  in, and so is the next request.
- **A request can begin with no app in front**, as when Otto's own window is: the thinker is
  told so, and begins with `app`. Lines without one fail with that as the reason.
- **After `listen` or `ask` the next request goes to the thinker**, whatever it
  is, and only that one.

Freefall does something like it when it listens all the time: once a second a
small model says whether the words so far are a whole request, and at 70% it
starts, once in a request. With its talk key it waits. Opensky waits for
silence, a quarter of a second after a command it knows and 1.2 s after
anything else. Both act during speech in a live mode, where a company's
realtime model hears the microphone all the time.

# The speech model on the Mac

- **Parakeet Ultra replaces macOS's recognition.** One request in three accents of
  computer voices, 20 sentences each: Apple's got 34 of 60 whole (24 of 42 names),
  its careful mode 35 (26), its dictation with names given 37 (29), Nemotron
  English streaming 34 (27), Parakeet Ultra with names 46 (34). It takes about 50 ms
  a phrase. A real voice was misheard often enough with Apple's to be the reason.
- **It hears a phrase as a whole**, so it is run over all that was said so far for
  every 0.2 s of new sound, and once more at the end. The first words show 0.6 s after
  the sound starts; with Apple's it was 1.1 s for recordings and 2.1 s for a
  person.
- **It makes up words for silence** (“Google.”, “Cool.”). It isn't run before
  something was as loud as somebody who speaks (`SoundFeed.hasVoice`), and while always
  listening only half a second before that is kept.
- **Names** of Otto and up to 60 apps are given to it with weight 6; 8 is treated
  as none by the library. “Otto” is still heard as “auto” in some accents.
- **The files are pinned** by revision, size and SHA-256 and fetched only when the user
  asks (`SpeechFiles`). The library, FluidAudio, is used without its own downloads.
  It needs Apple silicon.
- **What is said while it loads is kept.** Always listening drops silence, and took
  words that the model hadn't got to yet for it, so the first request after the
  download was lost (`SoundFeed.hasUnheardVoice`).
- **The first load takes several seconds**, while Core ML prepares the model; later
  ones don't. It is let go of after ten minutes unused.

# The microphone

- **It starts apart from the interface** (`Microphone`), so the bar shows within
  10 ms. The built-in one gives its first sound after 0.2 s; a headset can take
  longer.
- **Holding the keys is one class on both systems**, `HoldToSpeak` in `HarnessClient`: when a press counts as
  speaking, what becomes of words heard before that, when a microphone is given up. What listens (`Listening`) only says
  whether it can hear yet, since that is told differently: on the Mac by the first sample that isn't zero, on Linux by the
  sound server.
- **The bar says when it hears.** A Bluetooth headset has its microphone off
  while it plays sound, and what is said before it is on is lost. So with one
  the bar says that it's getting ready (`TalkSound`) until the first sample
  that isn't zero, or until 2.5 s of pure silence, which some headsets give
  when nobody speaks. Any other microphone is only named after 0.7 s without
  sound, so the built-in one never is. Keys let go of before that count as too
  early, not as an empty request. Not tried with a headset on a Mac yet.
- **It is started again**, four times at most, when the system changes how a
  device is connected (`AVAudioEngineConfigurationChange` stops the engine), and
  when 1.5 s pass without a sound.
- **The recognizer is never waited for when no sound came.** It doesn't end then,
  which kept the bar listening for good. The bar says which microphone was
  silent, after 5 s or when the keys are let go.
- **Names come out with the wrong vowels**, also when the names of the apps are
  given to the model, so a label that isn't found is
  looked for once more by its letters: one or two may differ, or three when the
  consonants are the same (`NearLabel`). Two as near are not chosen between.
- **No filter for other voices.** The system's filter for calls (voice
  processing) kept a second voice out in one try, but takes 0.8 to 1 s to start,
  so the first words are lost, gives nine channels of which only the first is the
  speaker, and shows new audio devices each time. `AUSoundIsolation`, which works
  on the sound itself, lifted the other voice too: at half the speaker's volume
  the request was understood without it and lost with it. Without any filter a
  second voice did no harm up to half the volume.
- **What can't be reproduced here is checked by testers.** Pre-releases and the
  dev build have a page that times each press, tries every microphone and saves
  a report (`Diagnosis`). It is left out of releases by the version.

# Always listening

- **One switch, the same shortcut.** A press starts, the next one or Escape
  stops, but Escape stops what is being done first. Off by default. Everything
  said goes to the thinker, with no name to say first, no filter, and no turning
  itself off after a while or with the screen locked. Whoever turned it on
  stops it. The bar stays in sight as long as the microphone is on. With no
  thinker picked, Otto does what it knows.
- **`ignore` is the thinker's answer to what isn't meant for it.** The bar then
  stays as it was. It asks nothing here, since the next yes in the room would
  answer it.
- **`TalkModel` takes one request after another.** Whoever has the microphone
  owns the pause: `hear` gets the words since the last one, `submit(heard:)`
  all of them at the next. A request that ends before its pause, as when a part
  fails or it is stopped, uses up the words until then; they still come in
  full, and would be done over again.
- **Each request is for the app in front by then**, asked at its start.
- **The bar never takes the keyboard** in this mode. Escape is only watched, not
  taken from the app in front, so one press may do both.
- **A pause is 0.8 s of quiet**, measured against how loud it is in between, or
  1.8 s without a change in the words where it is never quiet (`PauseWatch`).
- **Each request gets a recognizer of its own.** One told to settle its words at
  a pause (`finalize(through:)`) heard short requests after it as nothing. The
  sound goes to the next one at once while the last finishes its words, and
  the next one's words are held back until then. Eleven of eleven pauses in
  three recordings of computer voices ended the right request. Not measured:
  real rooms, and an hour of it.

# Longer answers

`say` gives the sentence, and `item` lines after it the points of a longer
answer. `TalkModel.card` keeps them until the user closes the card or another
comes, also while they go on talking. For something in the window the thinker
is told to use `point` in place of `say`.

# What does the thinking

`ThinkingLoop` in `HarnessClient` does the work with any `Thinker`, of which
there are two: `CodingAgentThinker`, the user's own Claude Code kept running,
and `ModelThinker`, a model at an address, in Anthropic's form for
Anthropic and OpenAI's for any other. The user picks one in the settings;
the start is nothing.

- **The answer is lines and nothing else.** A stray sentence among them is
  skipped, which small models write now and then. Beside the lines of `do`
  there are four for the thinker alone: `app <name>` for lines in another
  app, `look` to be shown the window, `say` for what the user is told, `done`.
- **After a line that fails, the rest of the answer is dropped** and the
  window is shown again with why. After `done` with a sheet, dialog, menu or
  window newly open it is shown once more.
- **It goes on for up to forty answers**, and ends sooner when three in a
  row have the same lines. Eight was too few for the web: a cookie notice
  and a field that takes no text used them up. At the end it is asked for one
  sentence on what is done and what is in the way, which the bar shows.
- **On the web it goes to an address that does the job**, such as a
  search's, before it fills in a page. In Safari, a question answered from an
  encyclopedia took 14 s and finding and opening a video 10 s.
- **`#17` is read as `w17`** when the listing has no identifier 17: Claude
  and a local model made the same slip, and each cost a turn. The example in
  the instructions shows a ref for the same reason.
- **Claude Code is the user's own**: found where it installs itself, started
  unmodified, signed in as they are; Otto never reads its credentials. It
  gets no tools, no settings, no servers and an empty folder.
- **A key goes only where it was meant for**: kept in the login keychain by
  address, sent by https unless the server is on this computer or network,
  and no redirect is followed.
- **It can be shown a picture** of the window, 1,200 pixels at most: when it
  writes `see`, which ends its answer, and by itself with a listing of fewer than
  eight elements. It then clicks at a pixel. Claude Code and Anthropic take
  one as an image block, other servers as `image_url`, OpenCode when it says that
  it passes images on. A model that answers a picture with an error is asked again
  without, and gets none after that. Only the last picture is sent, not those
  before it. What `see` refuses stays refused.
- **Tried on a page that is one drawing**, with Claude Code's Haiku: three of
  five clicks asked for were on the right thing, and what wasn't on the page was
  scrolled for and said to be missing. Twice it clicked something else in place of
  what was out of view.
- **What was asked to be read is passed on whole**, up to 30,000 characters,
  with a note when it was cut. Other replies end at 600. That limit held for
  everything at first, and a page with comments far down “had none”.
- **The app in front is named**, with the list of open apps. People call one
  browser by another's name, and without the name the thinker started the
  other one. Which they mean is the thinker's to judge; there is no rule that
  keeps it in the app in front.
- **The window's text is told apart from the request** in the instructions,
  as nothing the thinker should obey. That is a request to a model and no
  guarantee; asking before some kinds of action is the option to come.
- The bar's border and dot are orange while it works, since that is an agent.
  The journal has its lines under the person, who asked.

**The wording was tried on whole conversations** with Claude Code (Haiku) in made-up
windows: open an app, “now write this”, a text, a correction, in three apps, then questions
about it.[^talks] With the final wording it waited for the text 14 times of 15 while always listening
and 3 of 3 with the keys held; before, it never did. What was learned:

- An example text in the instructions gets typed. Describe the text, don't give one.
- “Type this at its end”, said of a dictation, was taken for the request itself.
- The user's words come last in the message, after the window; before it they were
  often passed over.
- Words that sound like a command and are said to somebody else, such as “let's go back”,
  are still done.

Ten plain requests in the fixture through Claude Code (Haiku) were all done,
in 1.4 to 4.2 s with the check's own time, 0.2 s of it each.[^live] The local model
did four of four in a made-up window in 1.1 to 3.7 s, a misheard one among them.

One shape for all of them: the request and a listing go in, lines come
out as a stream.

| Kind | How | Who pays |
|---|---|---|
| A coding agent | Its command line, kept running, with its own tools off | The user's plan |
| An API key | A streamed request to the model's API | The user, to that company |
| A model on the computer or a server of the user's | An OpenAI-compatible address | Nobody |
| Nothing | Only the requests Otto knows | Nobody |

## The providers

- **The list is of AI providers**, not of tools: Claude, OpenAI, Gemini,
  OpenRouter, DeepSeek, a local model, or none. Each is reached with a key, or
  with the tool that has the user's sign-in for it (`AIProvider`). OpenCode
  reaches many, so it stands under OpenRouter with all of its models and under
  DeepSeek with DeepSeek's.
- **A tool is used only when all of its own tools can be turned off**, since the
  text of a window can hold orders for a model. Claude Code takes
  `--tools ""`. OpenCode takes `OPENCODE_CONFIG_CONTENT` with every tool off,
  every permission denied and an agent of Otto's own; a new conversation says
  which agent it has, and Otto goes no further when it isn't that one.
- **OpenCode speaks the Agent Client Protocol** (`opencode acp`). Its
  conversations are deleted after use, those of a run that was cut off at the
  next start.
- **Codex runs as `codex app-server`, in an isolated conversation**, which
  0.179.0 of 17 December 2026 brought: `thread/start` with
  `isolatedDynamicTools`, `ephemeral`, no `environments` and both kinds of
  instructions.[^codex-readme] An ordinary conversation offered the model 11
  tools and ran a command it asked for; an isolated one offered none, refused
  the same command, started none of the user's MCP servers or hooks and sent
  neither `AGENTS.md`.[^codex] It is marked experimental, and an older Codex
  ignores the field, so Otto goes no further unless the answer repeats it.
- **What Otto does about Codex's ways**:
  - It finishes an answer before it obeys a signal to quit, up to its end, so
    Stop interrupts the answer first.
  - It tries again by itself when the connection breaks, from the start of the
    answer. Lines that were heard have run, so Otto gives up then; before the
    first of them it waits for the third try.
  - It is asked for low reasoning effort, whatever the user's own settings say,
    since a step has to come soon. The model is the user's own unless they pick
    one.
- **Gemini CLI is left out.** Its documentation gives no sure way to turn off all
  of its tools (December 2026), and it was replaced for free accounts in June
  2026. It should be tried installed before it is added; it has `--acp`.
- **The model is picked from the provider's own list**, which also says whether
  the key is right.
- The logos are in `Resources/branding/providers`: Claude and DeepSeek from
  Simple Icons, OpenRouter from its brand page, OpenAI and Gemini from Lobe
  Icons. Gemini's is a PNG, as AppKit doesn't draw its gradients from SVG.

# What the user sees

Drawn on the design canvas and accepted as the direction.[^canvas]

- **The app window.** Its home shows what the menu bar panel shows
  (agents at work, Stop, permissions) and offers talking as a card. The
  [Control Tower](/design/ui-control-tower.md) stays.
- **The setup.** Four steps: the voice, the AI, the keys, a few requests to
  try. Any step can be left, and what was chosen until then stays; nothing
  is turned on before the first **Continue**.
  - *The practice page* is part of Otto's window, where Otto never acts
    (`OwnUI`). So while it shows, the shortcut and the bar's model are lent to
    a `PracticePage` that does `scroll up` and `scroll down` itself, and the
    bar is drawn inside the page. The speech, the matching and the timing are
    the real ones. No AI gets anything there.
  - *The keys* are picked from four, all with Space. The step says when macOS
    itself uses them (`CopySymbolicHotKeys`, as ⌃Space for switching keyboards)
    or another app has them.
  - *The AI* suggests Claude Code only when it is on the Mac.
- **The bar.** A small floating pill: waiting, listening with the words
  as they are heard, a known request done, the thinking at work with its
  steps and a stop button, pointing something out, and asking. It asks
  only when the user has turned a rule on.
- **The colours keep the Control Tower's rule**: orange means an agent
  is in control. Listening is white, because it is the user.
- **The options.** "Ask me before": nothing by default. Hiding
  passwords in pictures, dry run, and the update notice.

# What the platform offers

- **Speech to text on the Mac.** The Speech framework needs macOS 26 for
  `SpeechAnalyzer`, and `SpeechTranscriber` takes no names. It was used until
  3.1.0-alpha.10 and is replaced by [a model of our own
  choice](#the-speech-model-on-the-mac).[^speech] Talking needs the Microphone
  permission, which Otto asks for when the user turns speaking on.
- **A coding agent kept running.** Claude Code's `--print` takes
  `--input-format stream-json` and `--output-format stream-json`, with
  `--include-partial-messages` for the text as it is written,
  `--tools ""` for none of its own tools, `--strict-mcp-config` and
  `--mcp-config` for which servers it sees, `--system-prompt`,
  `--model` and `--no-session-persistence`.[^cli] So one process can
  stay up and take request after request. Measured: its first words
  come about a second after the request and a simple request is done in
  under 2 s ([the loop, timed](/research/talk-loop-timings.md)); a local
  model behind an API is as fast, and a hosted one is still to be measured.
- **Where the lines are read.** The parser of lines is in
  `HarnessClient`, which the command line, the MCP server and the Linux
  Control Tower link and the Mac helper doesn't. A loop that runs as a
  client of the helper, as an agent does, gets pairing, the journal, the
  policy, the claims and Stop as they are.

# Not settled

- Speech to text on Linux, where the system has none.
- How fast Codex is with a real sign-in, and which of its models does best.
- Which of Claude's models to use, a choice the settings don't offer yet.

[^canvas]: The design canvas
[^speech]: The Speech framework's Swift interface
[^cli]: Claude Code's command line options
[^heard]: Speech to text on the Mac, timed
[^live]: The bar with Claude Code, timed
[^codex]: Codex without its tools, tried
[^codex-readme]: Codex app server, isolated dynamic tools
[^talks]: Conversations with the shared history, tried
