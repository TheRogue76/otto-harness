#!/usr/bin/env bash
# Runs lines in an app through the `do` tool of `otto mcp` and prints the replies; fails when a line
# does.
#
#   flows/chromium/lines.sh <otto command> <app> <line> [<line> ...]
set -euo pipefail
exec python3 - "$@" <<'PY'
import json
import subprocess
import sys

otto, app, *lines = sys.argv[1:]
hello = {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "flows", "version": "1"}}
calls = [("initialize", hello), ("tools/call", {"name": "do", "arguments": {"app": app, "lines": lines}})]
sent = "".join(json.dumps({"jsonrpc": "2.0", "id": index, "method": method, "params": params}) + "\n" for index, (method, params) in enumerate(calls))
replies = [json.loads(line) for line in subprocess.run([otto, "mcp"], input=sent, capture_output=True, text=True).stdout.splitlines()]
result = next(reply["result"] for reply in replies if reply.get("id") == 1)
print("\n".join(content.get("text", "") for content in result["content"]))
sys.exit(result.get("isError", False))
PY
