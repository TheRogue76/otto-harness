#!/usr/bin/env bash
# M3 acceptance: real input on the fixture and in Finder, then the stop hotkey. It moves your
# cursor and brings apps to the front, so keep your hands off the mouse and keyboard while it
# runs. It ends with every agent stopped; resume them from the menu bar panel.
set -uo pipefail
H="${OTTO:-${MACOS_HARNESS:-otto-dev}}"
FIXTURE="Harness Fixture"
FINDER_TEST="$HOME/macos-harness-sandbox/finder-test"
OUT="$(mktemp -d)"
failures=0
# check <name> <condition command…>: prints PASS or FAIL for the condition.
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; failures=$((failures + 1)); fi
}

# run <app> <line…>: runs the lines in the app, quietly.
run() { local app="$1"; shift; $H do -a "$app" "$@" >/dev/null; }
# expect <what> <line>: checks a line in the fixture.
expect() { check "$1" $H do -a "$FIXTURE" "$2"; }

echo "== Fixture: click, drag, hover, right-click, scroll, real typing"
run "$FIXTURE" quit 2>&1
open "$HOME/Applications/$FIXTURE.app"
sleep 2
run "$FIXTURE" 'wait #click-canvas' 'click #click-canvas'
check "Click lands on the canvas center (y 35 of 70)" bash -c "$H do -a '$FIXTURE' 'read #click-result' | grep -Eq 'Clicked at [0-9]+,3[45]'"
run "$FIXTURE" 'drag #drag-source to #drop-target'
expect "Drag and drop delivers the token" 'expect #drop-target holds "Dropped: token"'
run "$FIXTURE" 'hover #hover-target'
expect "Hover is seen" 'expect #hover-target holds "Hovering: yes"'
$H do -a "$FIXTURE" 'click right #context-target' > "$OUT/menu.txt" 2>&1
item=$(grep -oE '[a-z]+[0-9]+ menuItem "Mark as done"' "$OUT/menu.txt" | head -1 | cut -d' ' -f1)
check "Right-click lists the context menu as refs" test -n "$item"
[[ -n "$item" ]] && run "$FIXTURE" "press $item"
expect "Context menu item works" 'expect #context-result holds "Chosen: done"'
expect "Row 1 starts in view" 'expect #row-1 visible'
run "$FIXTURE" 'scroll #rows-scroll down 200'
expect "Scrolling moves the rows" 'expect #row-1 not visible'
run "$FIXTURE" 'focus #name-field' 'type real "first"' 'key real cmd+a' 'type real "Real keys"'
expect "Real typing replaces a ⌘A selection" 'expect #name-field "Real keys"'

echo "== Finder: move a file between sandbox folders by dragging"
mkdir -p "$FINDER_TEST/done"
rm -f "$FINDER_TEST/done/move-me.txt" "$FINDER_TEST/inbox/move-me.txt"
echo "moved by macos-harness" > "$FINDER_TEST/move-me.txt"
run Finder "launch \"$FINDER_TEST\"" 'wait 1' 'menu View > as List' 'wait "move-me.txt" within 5' 'drag textfield "move-me.txt" to textfield "done"'
sleep 0.5
check "move-me.txt is in done/" test -f "$FINDER_TEST/done/move-me.txt"
check "…and no longer at the top level" test ! -f "$FINDER_TEST/move-me.txt"
$H do -a Finder 'click right textfield "done"' > "$OUT/finder-menu.txt" 2>&1
check "Finder's context menu lists Get Info" grep -q 'menuItem "Get Info"' "$OUT/finder-menu.txt"
check "…without separators or ⌥ alternates" bash -c "! grep -Eq 'menuItem disabled|Paste Item Exactly' '$OUT/finder-menu.txt'"
run Finder 'key real escape' 'window close'

echo "== Stop hotkey halts a gesture partway (leaves all agents stopped)"
open "$HOME/Applications/$FIXTURE.app"
run "$FIXTURE" 'wait #drag-source within 5'
$H do -a "$FIXTURE" 'drag #drag-source to #drop-target hold 4' > "$OUT/stop.txt" 2>&1 &
drag=$!
sleep 1.5
$H spike press-stop-hotkey >/dev/null
wait $drag
check "The drag stopped partway" grep -q "stopped this agent partway" "$OUT/stop.txt"

echo
echo "Every agent is stopped now: resume from the Otto menu bar panel."
if [[ $failures -eq 0 ]]; then echo "All M3 acceptance checks passed."; else echo "$failures check(s) failed."; fi
rm -rf "$OUT"
exit $failures
