# How talking to Otto works

What happens between your words and the apps, for each way a request can go. How to turn it on and use it
is in [Asking in plain words](ask.md).

- **There is one way it acts.** Each part of what you say is done as soon as you have said it. Letting go of
  the keys only says that you have finished.
- **Otto does what it knows by itself**, with no AI: scrolling, tabs, opening apps, pressing something by its
  name. From the first part it doesn't know, the AI you picked gets all of it and does the rest too.
- **Only your rules hold a step back**, and [they are off](security-model.md#asking-you-first) until you turn
  them on.

## What your AI gets

| When | What is passed along |
|---|---|
| **First round** | What you said so far, and whether you are still speaking |
| | What Otto already did for it, and what came of that |
| | The names of the open apps, and which one is in front |
| | The list of what is in its window |
| | Your last three requests of the past ten minutes, with what was done and what you were told |
| | A picture of the window, when it lists fewer than eight things |
| **Each round after that** | What each of its steps answered, with up to 30,000 characters of what it asked to read |
| | The window again, as it is by then |
| | What you said in the meantime |
| | A picture, when it asked for one or the window has next to nothing to read |

It answers with steps, one to a line, and Otto runs each as it comes. Claude Code also keeps up to 20 requests
in its own conversation, so what it did itself isn't listed for it again. With an AI that takes no pictures,
none is sent.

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
    Otto->>Apps: scrolls, while you still hold the keys
    Apps-->>Otto: what changed
    You->>Speech: let go: finished
    Otto-->>You: done
```

## Known first, then your AI

“Open Chrome, go to YouTube and find a cat video.”

```mermaid
sequenceDiagram
    actor You
    participant Speech
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Speech: “open Chrome,”
    Speech->>Otto: that part
    Otto->>Apps: opens Chrome at once
    You->>Speech: “go to YouTube and …”
    Speech->>Otto: that part
    Note over Otto: Not one it knows
    Otto->>AI: first round: all you said, what was done, the window
    You->>Speech: “… find a cat video”
    Speech->>Otto: more words
    loop Until it says done
        AI-->>Otto: steps, one by one
        Otto->>Apps: runs each, if your rules allow it
        Apps-->>Otto: what changed
        Otto->>AI: next round: the answers, the window now, more words
    end
    Otto-->>You: the answer
```

## A change of mind

“Open Chrome … no, Safari.” Otto has no code for this. Your AI sees what you said and what was done, and puts it
right.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “open Chrome”
    Otto->>Apps: opens Chrome at once
    You->>Otto: “no, Safari”
    Otto->>AI: all you said, and that Chrome was opened
    Note over AI: You meant Safari
    AI-->>Otto: close the one, open the other
    Otto->>Apps: runs each step
```

## A question about a page

“What do the comments say?”

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: the question
    Otto->>AI: first round
    AI-->>Otto: read page
    Otto->>Apps: reads all of it
    Apps-->>Otto: the text
    Otto->>AI: next round: the whole page
    AI-->>Otto: a sentence, and the points of a longer answer
    Otto-->>You: in the bar, or on a card that stays until you close it
```

## A window with nothing to read

“Click on the dog”, in a drawing, a video, or a browser that shares nothing.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “click on the dog”
    Note over Otto: Nothing there has that name
    Otto->>AI: first round, with a picture if the window lists next to nothing
    opt It has no picture yet
        AI-->>Otto: see
        Otto->>Apps: takes a picture of the window
        Otto->>AI: next round, with the picture
    end
    AI-->>Otto: click at a point of the picture
    Otto->>Apps: clicks there
```

## Names

A name may go on, as in “press save … as”, or be misheard, or belong to two apps.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “press save”
    Otto->>Apps: what is there by that name?
    alt Only Save
        Otto->>Apps: presses Save at once
    else Save and Save As
        Note over Otto: Waits for more, or for you to let go
        You->>Otto: “as”
        Otto->>Apps: presses Save As
    else Only something that sounds alike, once you have finished
        Otto->>Apps: presses that
    else Nothing
        Otto->>AI: first round
    end
    You->>Otto: “open Trails”, and there are two
    Otto-->>You: Which one?
    You->>Otto: “the dev one”
    Otto->>Apps: opens Trails Dev
```

## Going on from the last request

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: “open the second one”, after a search
    Otto->>AI: first round, with your last three requests
    AI-->>Otto: steps
    Otto->>Apps: opens it
    You->>Otto: “scroll down”
    Otto->>Apps: scrolls
    You->>Otto: “some more”
    Note over Otto: Known, after a scroll
    Otto->>Apps: scrolls on
```

## Always listening

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant AI as Your AI
    participant Apps
    You->>Otto: press the keys once
    You->>Otto: “scroll down”
    Otto->>Apps: scrolls at once
    Note over You,Otto: A short pause ends a request
    You->>Otto: a question
    Otto->>AI: first round
    You->>Otto: “next tab”, meanwhile
    Note over Otto: Waits its turn
    AI-->>Otto: the answer
    Otto-->>You: the answer
    Otto->>Apps: next tab
    You->>Otto: press the keys again, or Escape
    Note over Otto: The microphone is off
```

“Stop”, said by itself, ends what is being done and drops what waits. The listening goes on.

## A Bluetooth headset

Its microphone is off while it plays sound.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant Headset
    You->>Otto: hold the keys
    Otto->>Headset: turns its microphone on
    Otto-->>You: Getting your headset ready…
    alt You wait
        Headset-->>Otto: the first real sound
        Otto-->>You: Speak now
        You->>Otto: “scroll up”
    else You let go before that
        Otto-->>You: That was too early
    end
```

## Asking you first

Only when you turned on **Ask me before**.

```mermaid
sequenceDiagram
    actor You
    participant Otto
    participant Apps
    You->>Otto: “send it”
    Note over Otto: Your rules: ask
    Otto-->>You: what it is about to do
    alt Yes
        Otto->>Apps: does it
    else No, or no answer
        Otto-->>You: stops there
    end
```
