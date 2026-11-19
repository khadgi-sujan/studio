#!/usr/bin/env bash
# Studio context watcher.
#   record  (Stop hook)             save this session's context size to .team/context/ for /team status
#   nudge   (UserPromptSubmit hook) past HANDOFF_AT tokens, remind the session to hand off to a fresh one
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
mode="${1:-record}"
input=$(cat)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
role=$("$STUDIO" role "$cwd")
[ "$role" = "none" ] && exit 0
root=$("$STUDIO" root "$cwd")
# shellcheck disable=SC1091
. "$root/.team/config"
: "${HANDOFF_AT:=200000}"

tokens=0
if [ -n "$tp" ] && [ -f "$tp" ]; then
  tokens=$(tail -n 300 "$tp" 2>/dev/null \
    | jq -r 'select(.isSidechain != true) | .message.usage? // empty
             | ((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0))' 2>/dev/null \
    | tail -1)
  tokens=${tokens:-0}
fi

if [ "$role" = "orchestrator" ]; then key=main; else key=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null | tr '/' '_'); fi

case "$mode" in
  record)
    mkdir -p "$root/.team/context"
    printf '%s\t%s\n' "$tokens" "$(date '+%Y-%m-%d %H:%M')" > "$root/.team/context/$key.tsv"
    ;;
  nudge)
    [ "$tokens" -gt "$HANDOFF_AT" ] 2>/dev/null || exit 0
    k=$((tokens / 1000))
    if [ "$role" = "orchestrator" ]; then
      msg="Studio: this orchestrator session's context is ${k}k tokens (limit ${HANDOFF_AT}). Every wake-up re-reads all of it, which is what burns the weekly limit. After the current step, follow the handoff steps in the /team skill (handoff.md): write .team/handoffs/orchestrator-<date>.md, start a fresh orchestrator, then tell the user in one line."
    else
      msg="Studio: this owner session's context is ${k}k tokens (limit ${HANDOFF_AT}). Finish the current piece, write .team/handoffs/<your area>.md (what you own, where things stand, open threads), and end your turn with a first line of 'RETIRE: handoff written' so the orchestrator can start a fresh owner."
    fi
    jq -n --arg c "$msg" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
    ;;
esac
exit 0
