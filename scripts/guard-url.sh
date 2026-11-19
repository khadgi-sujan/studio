#!/usr/bin/env bash
# Studio guard for browser tools: owner sessions don't open the user's dev port.
# (What's on that port is main, not the owner's work — looking there leads to stale checks.)
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
input=$(cat)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
[ "$("$STUDIO" role "$cwd")" = "owner" ] || exit 0
root=$("$STUDIO" root "$cwd")
# shellcheck disable=SC1091
. "$root/.team/config"
: "${DEV_PORT:=3000}" "${APPROVER:=the approver}"
url=$(printf '%s' "$input" | jq -r '.tool_input.url // .tool_input.name // empty')
if printf '%s' "$url" | grep -Eq "(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]):$DEV_PORT([^0-9]|\$)"; then
  jq -n --arg r "Studio: localhost:$DEV_PORT is $APPROVER's server showing main, not your branch. Check your work on your own port." \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
fi
exit 0
