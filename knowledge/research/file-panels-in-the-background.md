---
type: Analysis
title: "Answering a file panel in the background"
description: "A key sent to the open panel's service opens Go to Folder only when the panel's window is its app's key window, which two private SkyLight records arrange without bringing the app forward; the field is then filled and confirmed through accessibility and one Return, in AppKit apps, Chrome and Safari alike."
tags: [accessibility, open-panel, file-dialog, background-input, skylight, chrome, safari, 3.0]
status: stable
generated: { by: claude-code/claude-opus-5-6, at: 2026-12-26T02:50:00Z }
verified: { by: claude-code/claude-opus-5-6, at: 2026-12-26T02:50:00Z }
stale_after: 2027-12-26T00:00:00Z
sources:
  - id: spike
    resource: "A spike in the dev helper against the test app's open panels (a sheet, a window of its own, folders, a type filter), then `choose-file` there, in a throwaway Chrome and in Safari, macOS 27.2, 2026-12-26"
    title: File panel spike
    author: claude-code/claude-opus-5-6
---

# Question

`choose-file` needs a path typed into the panel's Go to Folder field, which
only ⇧⌘G brings up. Can that be done while another app is in front? Earlier
runs found that Chrome's dialog ignored background keys.

# What was tried

All with the test app behind another app and its open panel showing.[^spike]

| Way | Go to Folder |
|---|---|
| ⇧⌘G posted to the panel's service, or to the app | no |
| the same after the window was focused without raising it (as a background click does) | no |
| the same after focusing the sheet's own window, or through SkyLight | no |
| ⇧⌘G to the service after focusing the window without raising it *and* the two "make key" records window managers send | **yes** |
| the file list through accessibility | no: in column view the columns list no items |

The records are `SLPSPostEventRecordTo` with type 1, then 2, the window's
number and a point off the window, which its app takes for a click that makes
it key. The front app stays in front and keeps the keyboard:
`SLPSGetKeyFocusProcess` named it before and after.

# The rest of the way

- The field (`PathTextField` in the sheet `GoToWindow`) takes its value
  through accessibility, and its suggestions follow.
- Neither its `AXConfirm` nor a Return alone goes on. Setting its `AXFocused`
  first, then Return to the service, does.
- The panel then shows the file's folder in its "Where" pop-up and enables
  Open (`OKButton`), which a press answers. With a folder it goes into the
  folder, and Open chooses it.
- It takes 1 to 2 s, and was 3.9 s once in Safari, where the first try
  didn't bring up the field.
- When another window of the same app has the keys, making the panel's window
  key isn't enough: the sheet's own window has to be made key too, and
  `AXMain` set on the window. Before that the real keyboard was needed there.

# What is selected

The list in the panel's column view isn't among the browser's children, but it
is what the service's `AXFocusedUIElement` gives, in every view.

- Its `AXSelectedChildren` (columns, icons) or `AXSelectedRows` (list) hold the
  selected files, whose `AXURL` is a file reference URL: the file itself, not
  its name.
- Go to Folder selects a file that the panel isn't there to choose, Open is
  enabled, and the app receives it: a folder panel gave a file, and a panel for
  pictures a text file. Such files are drawn dimmed: in columns and list the
  name's `AXForegroundColor` has an alpha of 0.25 instead of 0.85, and in
  icon view the file's `AXEnabled` is false.
- Going to the folder the panel is in keeps the file that was selected there,
  and Open then chooses that. An empty list for `AXSelectedChildren` or
  `AXSelectedRows` deselects it.
- A folder that is entered shows nothing selected in list and icon view. Its
  files' URLs say which folder it is. An empty one is selected in its parent
  instead.

It worked the same in the test app, in Chrome and in Safari, so the real
keyboard is only a fallback. That was tried by turning the background way off:
the app came to the front, the file was chosen and the front went back.

# Finding the service

Every copy of an app has its own "Open and Save Panel Service (<app>)", all
with the same name for two copies of Chrome. macOS holds the app responsible
for its service (`responsibility_get_pid_responsible_for_pid`), which tells
them apart. Going by the name sent keys to whichever came first.

# Panels in other places

An open panel shown on its own is a window with the identifier `open-panel`
in its app's `AXWindows`, as a sheet has it. A save panel is `save-panel`.
This answers what [S6](/research/s6-out-of-process-panels.md) left untested.

# On GitHub's Intel runners

On `macos-26-intel` an app that opens a file panel hangs: the press on its
button takes 9 s, no panel shows within 45 s and the app then doesn't quit,
while its window can still be read. `macos-26` and `macos-15` on Apple
silicon show the panel at once. So `flows/fixture/file-panels.yaml` is a flow
of its own, and the UI workflow leaves it out on Intel.

[^spike]: File panel spike
