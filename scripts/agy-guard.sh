#!/bin/sh
# Outside expo worker runs, leave agy's permission flow alone.
[ "${EXPO_WORKER:-}" = 1 ] || exit 0

# agy treats hook errors as no decision. Handle Python startup and parser
# failures in the shell so the hook still returns a denial.
if decision=$(python3 -I -c '
import json
import re
import sys

def invalid_constant(value):
    raise ValueError(f"invalid JSON constant: {value}")

payload = json.load(sys.stdin, parse_constant=invalid_constant)
call = payload.get("toolCall") if isinstance(payload, dict) else None
name = call.get("name") if isinstance(call, dict) else None
args = call.get("args", {}) if isinstance(call, dict) else {}

if not isinstance(name, str) or not name:
    reason = "expo: missing or invalid toolCall.name"
elif name == "run_command" and not isinstance(args, dict):
    reason = "expo: invalid run_command arguments"
elif name == "run_command" and args.get("BypassSandbox") is True:
    reason = "expo: commands must stay inside the sandbox"
elif re.fullmatch(r"search_web|read_url.*|browser_.*|.*_browser_.*|click_browser_pixel|call_mcp_tool|.*subagent.*|search_marketplace",
                  name, flags=re.DOTALL):
    reason = "expo: tool not allowed for a worker: " + name
else:
    reason = None

print(json.dumps({"decision": "deny", "reason": reason} if reason else {"decision": "allow"}))
' 2>/dev/null) && [ -n "$decision" ]; then
    printf '%s\n' "$decision"
else
    printf '%s\n' '{"decision":"deny","reason":"expo: could not read the hook payload with python3"}'
fi
