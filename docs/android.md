# Android emulators and phones

With the Android SDK installed (adb), `android:<device>` goes wherever an app does: an adb
serial, an emulator's name, a phone's model, or `android:booted` for the only running device.

```bash
otto do -a android:Medium_Phone 'device boot'
otto do -a android:booted 'device install app-debug.apk' 'device launch com.example.app'
otto look -a android:booted
otto do -a android:booted 'focus #email' 'type ada@example.com' 'press #sign_in' look
otto do -a android:booted 'device button back'
```

MCP agents use the same three tools with `app: android:<device>`.

## How it works

Everything goes through adb: nothing is installed on the device, no macOS permission is
involved, and your cursor never moves. The helper finds adb in `ANDROID_HOME`,
`ANDROID_SDK_ROOT` or `~/Library/Android/sdk`, then on Homebrew's path; it doesn't see
your shell's environment.

The tree comes from `uiautomator`: Android classes become the usual roles (`Button`,
`EditText` a text field, `Switch`, `SeekBar` a slider, `RecyclerView` a list), labels come
from the content description or the text, and identifiers are the resource ID's name
(`sign_in` for `com.example:id/sign_in`). Pictures show the screen's pixels.

| You ask for | On Android |
|---|---|
| `press`, `select`, `focus`, `click` | A tap |
| `set` | Text fields: tap, select all, delete, type. Switches and checkboxes: tap if needed |
| `type` | Plain ASCII text, typed into the focused field |
| `key` | Android key codes: `enter`, `back`, `ctrl+a`, or any `KEYCODE_…` |
| `long-press`, `swipe`, `scroll`, `drag` | Swipes and drag-and-drop through `input` |
| `hover` | Not available |
| `click right <el>` | A long press |

A selector that matches nothing swipes the screen's main scrolling list down, then up,
looking for it.

## The `device` line

`device` works on the device named as the app: `list`, `boot`, `shutdown`, `install`, `uninstall`,
`launch`, `quit`, `open`, `button`, `permission`, `location`, `appearance`, `rotate` and
`status-bar`. `otto do 'help device'` says what each takes. `device boot` starts
an emulator (`device boot headless` for no window) and waits until it has booted; phones are never
started or stopped. `location` works on emulators only. Creating, wiping and deleting emulators
stays with you.

Pictures and films come from the device (`screencap`, `screenrecord`, three
minutes at most).

## Speed

Each read of the screen takes 2–3 s, so a tap takes about 5 s end to end and scrolling to
a far element 20–30 s. Send the lines you have already decided on together, and look
once at the end.

More: [Android targets](../knowledge/design/android.md) and
[known limitations](limitations.md#android).
