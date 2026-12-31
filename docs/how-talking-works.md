# How talking to Otto works

What happens between your words and the apps, for each way a request can go. How to turn it on and use it
is in [Asking in plain words](ask.md).

- **What you say goes on part by part**, while you go on speaking: at the end of a sentence, or at a comma. You don't have to
  pause or let go of the keys first; that only ends the last part.
- **Otto does by itself what it knows**, with no AI: scrolling, tabs, opening apps, pressing something by its
  name. It does so when you hold the keys or type, and only when it knows all of that part. Anything else
  goes to the AI you picked, as a whole, and so does everything you say while it's always listening.
- **A request is for the app in front of you**, whatever you did in others before. Your AI goes to another one when you name it,
  or when what you ask plainly needs one. When the app in front can't do it, you are told so.
- **There is one history.** What you said, what was done and in which app, and what your AI told you is kept as
  long as Otto runs, by Otto itself. Your AI gets it with every request.
- **You can go on talking while your AI works.** It doesn't stop for that. It hears what you said with its next answer.
- **Only your rules hold a step back**, and [they are off](security-model.md#asking-you-first) until you turn
  them on.

## What your AI gets

| When | What is passed along |
|---|---|
| **First round** | What was said, done and told before, the newest 300 entries of the history |
| | The names of the open apps, and which one is in front |
| | The list of what is in its window |
| | What you said now, and what Otto already did of it |
| | A picture of the window, when it lists fewer than eight things |
| **Each round after that** | What each of its steps answered, with up to 30,000 characters of what it asked to read |
| | The window again, as it is by then |
| | What you said in the meantime |
| | Older entries of the history with some words in them, when it asked for them |
| | A picture, when it asked for one or the window has next to nothing to read |

It answers with steps, one to a line, and Otto runs each as it comes. As long as you go on speaking it stays one conversation,
so a text you dictate is written once it's complete. After that the next request is a new one, which
knows what the history says and nothing else, whichever AI you use. With an AI that takes no pictures, none is sent.
The history is gone when Otto quits.

## A request Otto knows

“Scroll down.”

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant Apps
    You->>Speech: “scroll down”
    Speech->>Otto: the words, as they come
    Note over Otto: Known. Your rules allow it.
    Otto->>Apps: scrolls, while you still hold the keys. Anything else starts once the sentence has ended.
    Apps-->>Otto: what changed
    You->>Speech: let go
    Speech->>Otto: finished
    Otto-->>You: done
```

## Something for your AI

“Open Chrome, no, Safari, and find a cat video.” Otto knows how to open Chrome, but not all of this, so it does none of it by
itself. It has no code for a change of mind either: your AI works that out.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “open Chrome, no, Safari, and find a cat video”
    You->>Speech: let go
    Speech->>Otto: finished
    Note over Otto: Not all of it is known
    Otto->>AI: first round: the history, the window, what you said
    loop Until it says done
        AI-->>Otto: steps, one by one
        Otto->>Apps: runs each, if your rules allow it
        Apps-->>Otto: what changed
        Otto->>AI: next round: the answers, the window now
    end
    AI-->>Otto: the answer, done
    Otto-->>You: the answer
```

## Speaking while it works

“Archive all the newsletters. No wait, keep the one from Trail News.” Hold the keys again to say more, or just say it
while it's always listening.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “archive all the newsletters.”
    Speech->>Otto: that sentence, as you begin the next
    Otto->>AI: first round
    You->>Speech: “no wait, keep the one from Trail News.”
    AI-->>Otto: archive this one and that one, then look
    Otto->>Apps: archives both, while you speak
    Apps-->>Otto: what changed
    Speech->>Otto: that sentence
    Otto->>AI: next round: what was done, the window now, what you said
    Note over AI: A correction, something more to do, or not for me?
    AI-->>Otto: put one back, archive the others, done
    Otto->>Apps: runs each step
    Otto-->>You: done
```

A correction can come after the step it was about. Then your AI puts that right if it can. For steps that can't be taken back,
turn on [Ask me before](security-model.md#asking-you-first). What you say just as a request ends becomes the next one.

## A text you announce

“Okay, now write this.” Then: “The meeting is moved to Friday.”

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “okay, now write this”
    Otto->>AI: first round
    AI-->>Otto: listen
    Otto-->>You: Go on.
    You->>Otto: “the meeting is moved to Friday”
    Note over Otto: Your AI waits for this, so it gets it even if Otto knows it
    Otto->>AI: first round, with the history: it was waiting for a text, in this app
    AI-->>Otto: type it, done
    Otto->>Apps: types it
    Otto-->>You: done
```

## A question about a page

“What do the comments say?”

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “what do the comments say?”
    Speech->>Otto: the question
    Note over Otto: Not one it knows
    Otto->>AI: first round
    AI-->>Otto: read page
    Otto->>Apps: reads all of it
    Apps-->>Otto: the text
    Otto->>AI: next round: the whole page
    AI-->>Otto: a sentence, and the points of a longer answer, done
    Otto-->>You: in the bar, or on a card that stays until you close it
```

## A window with nothing to read

“Click on the dog”, in a drawing, a video, or a browser that shares nothing.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “click on the dog”
    Speech->>Otto: the request
    Otto->>Apps: presses “the dog”
    Apps-->>Otto: nothing has that name
    Otto->>AI: first round, with a picture if the window lists next to nothing
    opt It has no picture yet
        AI-->>Otto: see
        Otto->>Apps: takes a picture of the window
        Apps-->>Otto: the picture
        Otto->>AI: next round, with the picture
    end
    AI-->>Otto: click at a point of the picture, done
    Otto->>Apps: clicks there
    Apps-->>Otto: what changed
    Otto-->>You: done
```

## Names

A name may be misheard.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “press save”
    Otto->>Apps: presses what has that name
    alt There is one
        Apps-->>Otto: what changed
    else Only something that sounds alike
        Otto->>Apps: presses that
        Apps-->>Otto: what changed
    else Nothing
        Otto->>AI: first round
        AI-->>Otto: steps, done
        Otto->>Apps: runs each step
    end
    Otto-->>You: done
```

Or it belongs to two apps. You can answer in the same breath.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant Apps
    You->>Speech: “open Trails”
    Speech->>Otto: that part
    Note over Otto: Two are called that
    Otto-->>You: Which one?
    You->>Speech: “the dev one”
    Speech->>Otto: the answer
    Otto->>Apps: opens Trails Dev
    Apps-->>Otto: opened
    Otto-->>You: done
```

## Going on from the last request

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “open the second one”, after a search
    Speech->>Otto: the request
    Note over Otto: Not one it knows
    Otto->>AI: first round, with the history
    AI-->>Otto: steps, done
    Otto->>Apps: opens it
    Apps-->>Otto: what changed
    Otto-->>You: done
    You->>Speech: “scroll down”
    Speech->>Otto: the request
    Otto->>Apps: scrolls
    Apps-->>Otto: what changed
    Otto-->>You: done
    You->>Speech: “some more”
    Speech->>Otto: the request
    Note over Otto: Known, after a scroll
    Otto->>Apps: scrolls on
    Apps-->>Otto: what changed
    Otto-->>You: done
```

## Always listening

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: press the keys once
    Otto->>Speech: turns the microphone on
    You->>Speech: “scroll down”
    Speech->>Otto: a short pause: the request has ended
    Otto->>AI: first round
    AI-->>Otto: scroll down, done
    Otto->>Apps: scrolls
    Otto-->>You: done, still listening
    You->>Speech: “are you coming to lunch?”, to somebody else
    Speech->>Otto: the words, then the pause
    Otto->>AI: first round
    AI-->>Otto: ignore
    Note over Otto: Goes on listening
    You->>Otto: Escape
    alt Something is being done
        Otto-->>You: stopped, still listening
    else Nothing is
        Otto->>Speech: turns the microphone off
    end
```

Your AI leaves no question open here, or the next “yes” said to somebody else would answer it. It says what it lacks, and
you say it if you like. If you picked no AI, Otto does the requests it knows.

## A Bluetooth headset

Its microphone is off while it plays sound.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant Headset
    participant Apps
    You->>Otto: hold the keys
    Otto->>Headset: turns its microphone on
    Otto-->>You: Getting your headset ready…
    alt You wait
        Headset-->>Otto: the first real sound
        Otto-->>You: Speak now
        You->>Headset: “scroll up”
        Headset->>Speech: the sound
        Speech->>Otto: the words
        Otto->>Apps: scrolls
        Apps-->>Otto: what changed
        Otto-->>You: done
    else You let go before that
        Otto-->>You: That was too early
    end
```

## Asking you first

Only when you turned on **Ask me before**.

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant Apps
    You->>Speech: “press send”
    Speech->>Otto: the request
    Note over Otto: Your rules: ask
    Otto-->>You: what it is about to do
    alt Yes
        You->>Otto: Go ahead
        Otto->>Apps: does it
        Apps-->>Otto: what changed
        Otto-->>You: done
    else No, or no answer
        You->>Otto: Don't
        Otto-->>You: it stopped there
    end
```
