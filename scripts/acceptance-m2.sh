#!/usr/bin/env bash
# M2 acceptance: the four roadmap tasks, done without real input. Files go to
# ~/macos-harness-sandbox only. Weather needs London among its cities.
set -uo pipefail
H="${OTTO:-${MACOS_HARNESS:-otto-dev}}"
SANDBOX="$HOME/macos-harness-sandbox"
mkdir -p "$SANDBOX"
[[ -f "$SANDBOX/spike.pdf" ]] || printf 'Page one.\n\fPage two.\n\fPage three.\n' | /usr/sbin/cupsfilter -i text/plain /dev/stdin > "$SANDBOX/spike.pdf" 2>/dev/null
failures=0
# check <name> <condition command…>: prints PASS or FAIL for the condition.
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; failures=$((failures + 1)); fi
}

# run <app> <line…>: runs the lines in the app, quietly.
run() { local app="$1"; shift; $H do -a "$app" "$@" >/dev/null; }

echo "== Calculator: 12 × 34"
run Calculator launch
for _ in 1 2; do run Calculator 'press button "Clear"'; done
run Calculator 'press #One' 'press #Two' 'press #Multiply' 'press #Three' 'press #Four' 'press #Equals'
check "Calculator shows 408" $H do -a Calculator 'expect text "408"'

echo "== TextEdit: write, bold, save to the sandbox"
name="m2-acceptance-$(date +%H%M%S)"
run TextEdit launch 'menu File > New' 'wait 1' 'expect textarea' \
  'type Written by an agent through macos-harness, without touching the mouse.' 'menu Edit > Select All'
$H do -a TextEdit 'expect checkbox "bold" on within 1' >/dev/null || run TextEdit 'menu Format > Font > Bold'
check "Text is bold" $H do -a TextEdit 'expect checkbox "bold" on'
run TextEdit 'menu File > Save…' 'key cmd+shift+g' 'wait #PathTextField within 5' "set #PathTextField $SANDBOX/" 'key return' 'wait 0.5' \
  "set #saveAsNameTextField $name" 'press #OKButton' 'wait gone #save-panel within 5'
check "Saved $name.rtf in the sandbox" test -f "$SANDBOX/$name.rtf"
check "Saved file is bold" grep -q "Helvetica-Bold" "$SANDBOX/$name.rtf"
[[ -f "$SANDBOX/$name.rtf" ]] && run TextEdit 'window close'

echo "== Preview: page through a PDF"
run Preview "launch \"$SANDBOX/spike.pdf\"" 'wait window "spike.pdf"' 'menu Go > Down' 'menu Go > Down'
check "Preview moved past page 1" bash -c "$H do -a Preview windows | grep -q 'spike.pdf – Page [23] of'"

echo "== Weather: switch cities"
run Weather launch 'press button "London"'
check "Weather shows London" $H do -a Weather 'expect window "London"'
run Weather 'press button "My Location"'

echo
if [[ $failures -eq 0 ]]; then echo "All M2 acceptance checks passed."; else echo "$failures check(s) failed."; fi
exit $failures
