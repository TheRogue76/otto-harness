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

“Please”, “can you” and “hey Otto” make no difference. A request it doesn't know, or one that only
points at something (“click that”), does nothing and exits with 64. When nothing in the window has
the name you gave, the reply says so.

It asks nothing before it acts, as `otto do` doesn't.
