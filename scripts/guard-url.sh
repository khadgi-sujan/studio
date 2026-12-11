#!/usr/bin/env bash
# Studio guard for browser tools: owner sessions don't open the user's dev server.
# (What's there is main, or the user's own stack, not the owner's work: looking there leads to stale checks.)
# The user's server is DEV_PORT on any of DEV_HOSTS (comma-separated; default: the loopback names).
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
# shellcheck disable=SC1091
. "$(dirname "$0")/config.sh"
input=$(cat)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
[ "$(STUDIO_SESSION="$sid" "$STUDIO" role "$cwd")" = "owner" ] || exit 0
root=$("$STUDIO" root "$cwd")
read_config "$root/.team/config"
: "${DEV_PORT:=3000}" "${APPROVER:=the approver}" "${DEV_HOSTS:=localhost,127.0.0.1,0.0.0.0,[::1]}"
url=$(printf '%s' "$input" | jq -r '.tool_input.url // .tool_input.name // empty')
hit=""
IFS=',' read -ra hosts <<< "$DEV_HOSTS"
for h in ${hosts[@]+"${hosts[@]}"}; do
  h=$(printf '%s' "$h" | tr -d '[:space:]'); [ -n "$h" ] || continue
  e=$(printf '%s' "$h" | sed 's/[][\.*^$+?(){}|/]/\\&/g')
  b='(^|[^A-Za-z0-9.-])'
  if printf '%s' "$url" | grep -Eqi "$b$e:$DEV_PORT([^0-9]|\$)" \
     || { [ "$DEV_PORT" = 80 ] && printf '%s' "$url" | grep -Eqi "^http://$e([/?#]|\$)"; } \
     || { [ "$DEV_PORT" = 443 ] && printf '%s' "$url" | grep -Eqi "^https://$e([/?#]|\$)"; }; then
    hit="$h"; break
  fi
done
if [ -n "$hit" ]; then
  jq -n --arg r "Studio: $hit:$DEV_PORT is $APPROVER's server, not your branch. Check your work on your own port." \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
fi
exit 0
