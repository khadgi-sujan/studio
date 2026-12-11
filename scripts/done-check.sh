#!/usr/bin/env bash
# Studio DONE check (Stop hook). When an owner session ends its turn with "DONE <sha>", run
# `studio check --quick <sha>`. If something must be fixed first (no gate pass for that exact code,
# missing pins, typecheck errors, or the work is already on main), send the owner back once with what's
# wrong, so a stale or repeat DONE never reaches the orchestrator. Missing reviews and other tasks are
# the orchestrator's to wait on, so they never block. Never blocks twice in a row (stop_hook_active).
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
input=$(cat)
[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = true ] && exit 0
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ "$(STUDIO_SESSION="$sid" "$STUDIO" role "$cwd")" = owner ] || exit 0

msg=$(printf '%s' "$input" | jq -r '.last_assistant_message // empty')
if [ -z "$msg" ]; then
  tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
  [ -n "$tp" ] && [ -f "$tp" ] || exit 0
  msg=$(tail -n 200 "$tp" | jq -rs '[.[] | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text] | last // empty' 2>/dev/null)
fi
# The report's first non-empty line, without markdown decoration: "DONE <sha>: …".
# "DONE: …" with no sha (a design, an audit, an exploration: nothing to merge) is left alone.
first=$(printf '%s\n' "$msg" | sed -n '/[^[:space:]]/{p;q;}' | sed -E 's/^[[:space:]*_`#>]+//')
sha=$(printf '%s' "$first" | sed -nE 's/^DONE[[:space:]:]+([0-9a-f]{7,40})([^0-9a-f].*)?$/\1/p')
[ -n "$sha" ] || exit 0
git -C "$cwd" rev-parse -q --verify "$sha^{commit}" >/dev/null 2>&1 || exit 0

out=$(cd "$cwd" && STUDIO_SESSION="$sid" "$STUDIO" check --quick "$sha" 2>&1); rc=$?
[ "$rc" = 1 ] || exit 0
jq -n --arg r "Studio: you reported DONE $sha, but studio check found something to fix first:

$out

Fix it and report DONE with the new sha. If you can't, report BLOCKED with the one question instead." \
  '{decision: "block", reason: $r}'
exit 0
