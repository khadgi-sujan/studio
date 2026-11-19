#!/usr/bin/env bash
# Studio guard: runs before every Bash command Claude makes.
# Only acts inside projects that have .team/config (projects set up with /team setup).
#   - owners (sessions in a git worktree) can never git push
#   - owners can't use the user's dev port
#   - nobody can commit .team/
#   - merges on the main checkout must quote the approver
#   - the orchestrator's push needs a fresh go recorded with `studio go` (used up by one push)
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
[ -n "$cmd" ] || exit 0
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD

role=$("$STUDIO" role "$cwd")
[ "$role" = "none" ] && exit 0
root=$("$STUDIO" root "$cwd")
# shellcheck disable=SC1091
. "$root/.team/config"
: "${DEV_PORT:=3000}" "${APPROVER:=the approver}" "${DEV_COMMAND:=}"

deny() {
  jq -n --arg r "Studio: $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# Split on ; && || | so each git call is checked on its own.
segments=$(printf '%s\n' "$cmd" | tr ';|&' '\n\n\n')

is_git() { printf '%s' "$1" | grep -Eq "(^|[[:space:](])git([[:space:]]+-[cC][[:space:]]+[^[:space:]]+)*[[:space:]]+$2([[:space:]]|\$)"; }

while IFS= read -r seg; do
  # 1. push
  if is_git "$seg" push; then
    if [ "$role" = "owner" ]; then
      deny "owner sessions never push. Commit on your branch, run \`studio gate\`, and end your turn with DONE <sha> so the orchestrator can merge it."
    fi
    go="$root/.team/push-go"
    if [ ! -s "$go" ]; then
      deny "pushing needs $APPROVER's explicit go for this push. Ask them, then record their exact words with: studio go '$APPROVER: \"<their words>\"'"
    fi
    mkdir -p "$root/.team/logs"
    mv "$go" "$root/.team/logs/push-go.used.$(date +%Y%m%d-%H%M%S)"
  fi

  # 2. .team must never be committed
  if is_git "$seg" add && printf '%s' "$seg" | grep -Eq '(^|[[:space:]/])\.team(/|[[:space:]]|$)'; then
    deny ".team/ is the private team board and is never committed."
  fi
  if is_git "$seg" commit; then
    if git -C "$cwd" diff --cached --name-only 2>/dev/null | grep -q '^\.team/'; then
      deny ".team/ files are staged. Unstage them (git restore --staged .team) — the board is never committed."
    fi
  fi

  # 3. merges on the main checkout carry the approver's quoted words
  if [ "$role" = "orchestrator" ]; then
    needs_quote=0
    if is_git "$seg" merge && ! printf '%s' "$seg" | grep -Eq -- '--(abort|continue|quit|skip)'; then needs_quote=1; fi
    if is_git "$seg" commit && [ -f "$(git -C "$cwd" rev-parse --path-format=absolute --git-dir 2>/dev/null)/MERGE_HEAD" ]; then needs_quote=1; fi
    if [ "$needs_quote" = 1 ] && ! printf '%s' "$cmd" | grep -Eq "$APPROVER: *\\\\?\"[^\"]+"; then
      deny "merge messages must carry $APPROVER's approval in their words, e.g. git merge --no-ff <sha> -m \"Merge <area> <sha>: <summary> ($APPROVER: \\\"sure\\\")\". If they haven't approved this merge (and there's no standing approval in .team/decisions.md), ask them first."
    fi
  fi
done <<< "$segments"

# 4. owners stay off the user's dev port
if [ "$role" = "owner" ]; then
  p=$DEV_PORT
  if printf '%s' "$cmd" | grep -Eq "(:$p([^0-9]|\$))|((--port|-p|PORT|port)[= ]+$p([^0-9]|\$))"; then
    deny "port $p is $APPROVER's server (main checkout only). Use your own port, e.g. PORT=$((p + 100)), and stop it when your turn ends."
  fi
  if [ -n "$DEV_COMMAND" ] && printf '%s' "$cmd" | grep -Fq -- "$DEV_COMMAND" \
     && ! printf '%s' "$cmd" | grep -Eq '(--port|-p|PORT|port)[= ]+[0-9]+'; then
    deny "starting the dev server without a port could take $APPROVER's port $p. Pass your own, e.g. PORT=$((p + 100)) $DEV_COMMAND"
  fi
fi
exit 0
