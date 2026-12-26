#!/usr/bin/env bash
# M10 acceptance: several agent sessions at once, the others played by the helper's review
# commands (made-up sessions) next to the session running this script. Real-input steps move
# your cursor and bring the fixture and TextEdit to the front, so keep your hands off the mouse
# and keyboard while it runs. It makes two TextEdit documents in ~/macos-harness-sandbox and
# deletes them at the end. Run: scripts/acceptance-m10.sh
set -uo pipefail
H="${OTTO:-otto-dev}"
FIXTURE="Harness Fixture"
SANDBOX="$HOME/macos-harness-sandbox"
MINE="$SANDBOX/m10-mine.txt"
THEIRS="$SANDBOX/m10-theirs.txt"
OUT="$(mktemp -d)"
failures=0
# check <name> <condition command…>: prints PASS or FAIL for the condition.
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; failures=$((failures + 1)); fi
}
# now: seconds since the epoch, with fractions.
now() { python3 -c 'import time; print(time.time())'; }
# between <low> <high> <seconds>: whether low <= seconds <= high.
between() { python3 -c "import sys; sys.exit(0 if $1 <= $3 <= $2 else 1)"; }
# run <app> <line…>: runs the lines in the app, quietly.
run() { local app="$1"; shift; $H do -a "$app" "$@" >/dev/null 2>&1; }
# window <app> <title>: the ID of the app's window with this in its title, or of its first.
window() {
  $H do -a "$1" windows --json | python3 -c '
import json, sys
windows = json.load(sys.stdin)[0]["result"]["windows"]
print(next((w["id"] for w in windows if sys.argv[1] in w["title"]), ""))' "${2:-}"
}
# need <what> <value>: ends the run when a lookup gave nothing, since a line without its window or
# element would act in whatever window is in front.
need() { [[ -n "$2" ]] || { echo "Stopped: $1 wasn't found, so nothing more is done. Close m10-mine.txt and m10-theirs.txt yourself if they are open." >&2; exit 1; }; }
pgrep -x TextEdit >/dev/null && textedit_was_running=1 || textedit_was_running=0

echo "== Sessions told apart"
check "doctor names this session by its folder" bash -c "$H doctor | grep -q 'Caller: .* · '"
check "a made-up second session of this agent joins the panel" $H spike session-demo

echo "== Window claims"
run "$FIXTURE" quit
open -g "$HOME/Applications/$FIXTURE.app"
sleep 2
run "$FIXTURE" 'wait #increment-button'
fixture=$(window "$FIXTURE")
need "the fixture's window" "$fixture"
claimed=$(now)
$H spike claim-demo "$fixture" >/dev/null
check "windows marks the window another session holds" bash -c "$H do -a '$FIXTURE' windows | grep -q 'in use by Demo Agent · demo-project'"
check "reading that window still works" $H look -a "$FIXTURE"
started=$(now)
$H do -a "$FIXTURE" 'press #increment-button' --json > "$OUT/claimed.json" 2>&1
waited=$(python3 -c "print($(now) - $started)")
check "acting there is refused with error 1006" grep -q '"code" : 1006' "$OUT/claimed.json"
check "…after waiting about 5 s for the claim to end" between 4 9 "$waited"
check "…naming who works there" grep -q 'Demo Agent · demo-project is working in' "$OUT/claimed.json"
sleep "$(python3 -c "print(max(0, 31 - ($(now) - $claimed)))")"
check "once the claim lapses, acting works" run "$FIXTURE" 'press #increment-button'
check "and this session's claim now refuses the made-up one" bash -c "! $H spike claim-demo $fixture"

echo "== Keys and menu commands in another session's window"
printf 'Mine\n' > "$MINE"
printf 'Theirs\n' > "$THEIRS"
open -g -a TextEdit "$MINE"
sleep 2
open -g -a TextEdit "$THEIRS"
sleep 2
mine=$(window TextEdit m10-mine.txt)
theirs=$(window TextEdit m10-theirs.txt)
need "the window of m10-mine.txt" "$mine"
need "the window of m10-theirs.txt" "$theirs"
field=$($H do -a TextEdit -w "$mine" 'expect textarea' | grep -oE '^= [a-z]+[0-9]+' | cut -c3-)
need "the text of m10-mine.txt" "$field"
$H do -a TextEdit -w "$theirs" 'window activate' >/dev/null 2>&1
sleep 31
$H spike claim-demo "$theirs" >/dev/null
$H do -a TextEdit 'key cmd+a' > "$OUT/key.txt" 2>&1
check "a key for the app, which would land in their focused window, is refused" grep -q 'demo-project is working in' "$OUT/key.txt"
check "a menu command acting on their focused window is refused" bash -c "! $H do -a TextEdit 'menu Edit > Select All'"
check "setting a field of this session's own window works" $H do -a TextEdit -w "$mine" "set $field Mine ok"
check "…and their document is untouched" $H do -a TextEdit -w "$theirs" 'expect textarea "Theirs"'

echo "== Taking turns with the mouse and keyboard"
$H spike turn-demo >/dev/null
started=$(now)
$H do -a "$FIXTURE" 'click real #increment-button' > "$OUT/turn.txt" 2>&1
waited=$(python3 -c "print($(now) - $started)")
check "a real click waits its turn behind another session" grep -q 'Waited .* for Demo Agent · demo-project' "$OUT/turn.txt"
check "…for most of that session's 10 s" between 6 25 "$waited"
check "…and then clicks" grep -q '^= ' "$OUT/turn.txt"
check "the front goes back to the app that had it" bash -c "apps=\$($H look) && ! grep -q '^$FIXTURE.*in front' <<< \"\$apps\""

echo "== A context menu stays open and keeps the turn"
run_mine() { $H do -a TextEdit -w "$mine" "$@"; }
run_mine "set $field Word" "focus $field" 'key cmd+a' >/dev/null 2>&1
run_mine "click right $field" > "$OUT/menu.txt" 2>&1
copy=$(grep -oE '[a-z]+[0-9]+ menuItem "Copy"' "$OUT/menu.txt" | head -1 | cut -d' ' -f1)
check "right-click lists the context menu as refs" test -n "$copy"
sleep 5
[[ -n "$copy" ]] && check "an item can still be chosen 5 s later" $H do -a TextEdit -w "$mine" "press $copy"
started=$(now)
$H do -a "$FIXTURE" 'click #increment-button' >/dev/null 2>&1
check "once the menu closed, the next click didn't wait for it" between 0 8 "$(python3 -c "print($(now) - $started)")"

echo "== Cleaning up"
for id in "$theirs" "$mine"; do
  $H do -a TextEdit -w "$id" 'window close' >/dev/null 2>&1
  sleep 1
  $H do -a TextEdit -w "$id" 'press #DontSaveButton' >/dev/null 2>&1
done
[[ "$textedit_was_running" == 0 ]] && run TextEdit quit
rm -f "$MINE" "$THEIRS"
run "$FIXTURE" quit
rm -rf "${OUT:?}"

echo
if [[ $failures -eq 0 ]]; then echo "All M10 checks passed."; else echo "$failures M10 checks failed."; fi
exit $failures
