#!/usr/bin/env bash
# Studio guard: runs before every Bash command Claude makes.
# Only acts inside projects that have .team/config (projects set up with /team setup).
#   - owners (sessions in a git worktree) can never git push
#     (FLOW=pr: only their own branch, by name, never main and never forced)
#   - owners can't use the user's dev port
#   - nobody can commit .team/
#   - merges on the main checkout must quote the approver
#   - the orchestrator's push needs a fresh go recorded with `studio go` (used up by one push)
#     (FLOW=pr: the orchestrator never pushes; it merges approved pull requests with gh pr merge)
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
: "${DEV_PORT:=3000}" "${APPROVER:=the approver}" "${DEV_COMMAND:=}" "${MAIN_BRANCH:=main}" "${FLOW:=direct}"

deny() {
  jq -n --arg r "Studio: $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# Split on ; && || | so each git call is checked on its own.
segments=$(printf '%s\n' "$cmd" | tr ';|&' '\n\n\n')

is_git() { printf '%s' "$1" | grep -Eq "(^|[[:space:](])git([[:space:]]+-[cC][[:space:]]+[^[:space:]]+)*[[:space:]]+$2([[:space:]]|\$)"; }
is_gh()  { printf '%s' "$1" | grep -Eq "(^|[[:space:](])gh[[:space:]]+$2([[:space:]]|\$)"; }
has_word() { printf '%s' "$1" | grep -Eq -- "(^|[[:space:]])$2([[:space:]=]|\$)"; }
quotes_approver() { printf '%s' "$cmd" | grep -Eq "$APPROVER: *\\\\?\"[^\"]+"; }

# FLOW=pr: an owner may push only its own branch, named outright: git push [-u] <remote> <branch>[:<branch>].
# Anything else is refused: HEAD, other branches, main, +forced refspecs, --force, --all, --mirror, --tags,
# --delete, git -C/-c, several refspecs. Prints "ok" when allowed, else why not (anything but "ok" refuses).
owner_push_refusal() { # owner_push_refusal <segment>
  local seg="$1" rest own remote="" spec="" t n=0 default toks
  if printf '%s' "$seg" | grep -Eq '(^|[[:space:](])git[[:space:]]+-'; then
    echo "run plain git push from your own worktree, without git -C or -c"; return
  fi
  own=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)
  [ -n "$own" ] || { echo "you aren't on a branch"; return; }
  default=$(git -C "$cwd" symbolic-ref --short -q refs/remotes/origin/HEAD 2>/dev/null); default=${default#origin/}
  if [ "$own" = "$MAIN_BRANCH" ] || [ "$own" = "$default" ]; then echo "$own is the main line"; return; fi
  rest=$(printf '%s' "$seg" | sed -E 's/.*(^|[[:space:](])git([[:space:]]+-[cC][[:space:]]+[^[:space:]]+)*[[:space:]]+push([[:space:]]|$)//')
  read -ra toks <<< "$rest"      # split on spaces only (no glob expansion)
  for t in ${toks[@]+"${toks[@]}"}; do
    case "$t" in
      [0-9]\>*|\>*|[0-9]\<*|\<*) continue ;;              # redirections like 2>/dev/null
      -u|--set-upstream|-q|--quiet|-v|--verbose) continue ;;
      -*) echo "$t isn't allowed"; return ;;
    esac
    n=$((n + 1))
    if [ "$n" = 1 ]; then remote="$t"; elif [ "$n" = 2 ]; then spec="$t"; else echo "push one branch at a time"; return; fi
  done
  [ -n "$spec" ] || { echo "name the remote and your branch"; return; }
  git -C "$cwd" remote 2>/dev/null | grep -qxF -- "$remote" || { echo "$remote isn't one of this repo's remotes"; return; }
  [ "$spec" = "$own" ] || [ "$spec" = "$own:$own" ] || { echo "$spec isn't your branch ($own)"; return; }
  echo ok
}

while IFS= read -r seg; do
  # 0. FLOW=pr: an owner's push must be a plain git push the checks below can read (not inside bash -c "…", eval, …)
  if [ "$FLOW" = pr ] && [ "$role" = owner ] && ! is_git "$seg" push \
     && printf '%s' "$seg" | grep -Eq '(^|[^[:alnum:]_.-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+push([[:space:]"'"'"']|$)'; then
    deny "run git push as a plain command (git push -u origin <your branch>), so Studio can check it."
  fi
  if [ "$FLOW" = pr ] && [ "$role" = owner ] && is_gh "$seg" "repo[[:space:]]+sync"; then
    deny "owners don't sync branches on GitHub. Sync locally with git merge $MAIN_BRANCH."
  fi

  # 1. push
  if is_git "$seg" push && [ "$FLOW" = pr ]; then
    if [ "$role" = "owner" ]; then
      why=$(owner_push_refusal "$seg")
      [ "$why" = ok ] || deny "owners push only their own branch, by name: git push -u origin $(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null || echo '<your branch>') (${why:-could not check it}). Never $MAIN_BRANCH, never another branch, never forced."
    else
      deny "this repo ships through pull requests (FLOW=pr), so the orchestrator never pushes. Owners push their branches; you merge approved pull requests with gh pr merge."
    fi
  elif is_git "$seg" push; then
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
  if [ "$role" = "orchestrator" ] && [ "$FLOW" = pr ]; then
    if is_git "$seg" merge && ! printf '%s' "$seg" | grep -Eq -- '--(abort|continue|quit|skip|ff-only)'; then
      deny "this repo ships through pull requests (FLOW=pr): merge the approved pull request with gh pr merge, then git pull --ff-only."
    fi
  elif [ "$role" = "orchestrator" ]; then
    needs_quote=0
    if is_git "$seg" merge && ! printf '%s' "$seg" | grep -Eq -- '--(abort|continue|quit|skip)'; then needs_quote=1; fi
    if is_git "$seg" commit && [ -f "$(git -C "$cwd" rev-parse --path-format=absolute --git-dir 2>/dev/null)/MERGE_HEAD" ]; then needs_quote=1; fi
    if [ "$needs_quote" = 1 ] && ! quotes_approver; then
      deny "merge messages must carry $APPROVER's approval in their words, e.g. git merge --no-ff <sha> -m \"Merge <area> <sha>: <summary> ($APPROVER: \\\"sure\\\")\". If they haven't approved this merge (and there's no standing approval in .team/decisions.md), ask them first."
    fi
  fi

  # 3b. pull requests (FLOW=pr): approval comes from the human reviewer, and only the orchestrator merges,
  #     inside branch protection, quoting the approver.
  if [ "$FLOW" = pr ]; then
    if is_gh "$seg" "pr[[:space:]]+review" && printf '%s' "$seg" | grep -Eq -- '(^|[[:space:]])(-a|--approve)([[:space:]]|$)'; then
      deny "approving a pull request is the human reviewer's job, never a session's."
    fi
    if is_gh "$seg" "pr[[:space:]]+merge"; then
      [ "$role" = owner ] && deny "owners never merge. Hand back DONE <sha> with your pull request; the orchestrator merges it."
      has_word "$seg" "--admin" && deny "never --admin: merges go through branch protection (CI and the required review)."
      has_word "$seg" "--auto" && deny "no --auto: merge once studio check says READY, so the main checkout and the dev server follow right away."
      quotes_approver || deny "the merge subject must carry $APPROVER's approval in their words, e.g. gh pr merge <n> --merge --match-head-commit <sha> --subject \"Merge <area> #<n>: <summary> ($APPROVER: \\\"sure\\\")\". If they haven't approved it (and there's no standing approval in .team/decisions.md), ask them first."
    fi
    if is_gh "$seg" "api" && printf '%s' "$seg" | grep -Eq '/(merges|merge)([^a-z]|$)|/git/refs'; then
      deny "merge through gh pr merge, not the API."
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
