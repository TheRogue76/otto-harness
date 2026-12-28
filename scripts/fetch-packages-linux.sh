#!/usr/bin/env bash
# Fetches the Swift packages a Linux build needs, in CI: without the ones only the Mac uses, which it takes
# out of this checkout's Package.resolved, and with a second try when a fetch hangs or fails.
#
#   scripts/fetch-packages-linux.sh
set -euo pipefail
cd "$(dirname "$0")/.."

MAC_ONLY=fluidaudio
LIMIT=180

shorter=$(mktemp)
awk -v skip="\"$MAC_ONLY\"" '
  /^    \{$/ { pin = $0; inside = 1; next }
  inside && /^    \},?$/ { if (index(pin, "\"identity\" : " skip) == 0) { printf "%s%s\n    }", between, pin; between = ",\n" } inside = 0; next }
  inside { pin = pin "\n" $0; next }
  between != "" && /^  \]/ { printf "\n"; between = "" }
  { print }
' Package.resolved > "$shorter"
cat "$shorter" > Package.resolved
rm "$shorter"

fetch() { timeout --kill-after=10 "$LIMIT" swift package --disable-dependency-cache resolve; }
if ! fetch; then
  echo "The packages weren't fetched within $LIMIT s or that failed. Trying once more."
  rm -rf .build/repositories
  fetch
fi
