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
- It takes 1.6 to 2.1 s, and was 3.9 s once in Safari, where the first try
  didn't bring up the field.
- A panel with a type filter took a file of another type given this way, and
  the app received it.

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

[^spike]: File panel spike
