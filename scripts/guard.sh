#!/usr/bin/env bash
# Studio guard: runs before every Bash command Claude makes.
# Only acts inside projects that have .team/config (projects set up with /team setup).
# These are accident-stoppers that match command text, not security: a determined session can get around
# them. Real enforcement is the host's branch protection and review rules.
#
# Direct flow (FLOW=direct, the default):
#   - owners (sessions in a git worktree) never git push, and never merge pull requests
#   - the orchestrator's push (or pull request merge) needs a fresh go recorded with `studio go` (used up by one)
#   - merges on the main checkout must quote the approver
# Pull request flow (FLOW=pr):
#   - roles come from .team/leads (session ids), not folders: a session that isn't listed is an owner
#   - any session pushes branches by name, without a go; never main or the remote's default branch,
#     and force (--force-with-lease only) only to its own branch
#   - the main folder is never changed by git: no commit, merge, stash, reset, add, …; only pull --ff-only
#   - only a lead merges, with gh pr merge: never --admin or --auto, and quoting the approver (unless APPROVAL=github)
# Both flows:
#   - nobody commits .team/; nobody approves a pull request or merges/moves refs through gh api
#   - a push hidden inside bash -c "…" or eval is refused (so the checks above can read it)
#   - owners can't use the user's dev port; with MANAGE_DEV=no nobody kills what's on it
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
# shellcheck disable=SC1091
. "$(dirname "$0")/config.sh"

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$cmd" ] || exit 0
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD

role=$(STUDIO_SESSION="$sid" "$STUDIO" role "$cwd")
[ "$role" = "none" ] && exit 0
root=$("$STUDIO" root "$cwd")
read_config "$root/.team/config"
: "${DEV_PORT:=3000}" "${APPROVER:=the approver}" "${DEV_COMMAND:=}" "${MAIN_BRANCH:=main}" "${FLOW:=direct}"
: "${APPROVAL:=quote}"
if [ "$FLOW" = pr ]; then : "${MANAGE_DEV:=no}"; else : "${MANAGE_DEV:=yes}"; fi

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
# A push the checks can't read: "git push" inside quotes (bash -c "…", eval '…') rather than as a plain command.
hidden_push() {
  ! is_git "$1" push && printf '%s' "$1" | grep -Eq '(^|[^[:alnum:]_.-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+push([[:space:]"'"'"']|$)'
}
# gh api calls that merge, or create/move/delete refs. A plain read (GET, no fields) is fine.
api_write() {
  is_gh "$1" api || return 1
  printf '%s' "$1" | grep -Eq '/merges([^a-z]|$)|/pulls/[^/[:space:]]+/merge([^a-z]|$)|/git/refs' || return 1
  printf '%s' "$1" | grep -Eq -- '(^|[[:space:]])(-X|--method)[[:space:]=]*(POST|PUT|PATCH|DELETE)|(^|[[:space:]])(-f|-F|--field|--raw-field|--input)([[:space:]=]|$)'
}
# The main folder (not a worktree)? In the pr flow git never changes it.
in_main_folder() {
  [ "$(git -C "$cwd" rev-parse --path-format=absolute --git-dir 2>/dev/null)" = \
    "$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ]
}

# FLOW=pr: git push [-u] [--force-with-lease] <remote> [+]<src>:<branch> or <branch>, one refspec, named outright.
# Never main or the remote's default branch; force only onto the session's own branch. Refused: HEAD alone,
# deleting, tags and other refs, --all, --mirror, --tags, -f/--force, git -C/-c. Prints "ok" when allowed,
# else why not (anything but "ok" refuses).
pr_push_refusal() { # pr_push_refusal <segment>
  local seg="$1" rest own remote="" spec="" t n=0 force=0 default toks src dst
  if printf '%s' "$seg" | grep -Eq '(^|[[:space:](])git[[:space:]]+-'; then
    echo "run plain git push from the checkout, without git -C or -c"; return
  fi
  own=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)
  rest=$(printf '%s' "$seg" | sed -E 's/.*(^|[[:space:](])git([[:space:]]+-[cC][[:space:]]+[^[:space:]]+)*[[:space:]]+push([[:space:]]|$)//')
  read -ra toks <<< "$rest"      # split on spaces only (no glob expansion)
  for t in ${toks[@]+"${toks[@]}"}; do
    case "$t" in
      [0-9]\>*|\>*|[0-9]\<*|\<*) continue ;;              # redirections like 2>/dev/null
      -u|--set-upstream|-q|--quiet|-v|--verbose) continue ;;
      --force-with-lease|--force-with-lease=*) force=1; continue ;;
      -f|--force) echo "use --force-with-lease, and only on your own branch"; return ;;
      -*) echo "$t isn't allowed"; return ;;
    esac
    n=$((n + 1))
    if [ "$n" = 1 ]; then remote="$t"; elif [ "$n" = 2 ]; then spec="$t"; else echo "push one branch at a time"; return; fi
  done
  [ -n "$spec" ] || { echo "name the remote and the branch"; return; }
  git -C "$cwd" remote 2>/dev/null | grep -qxF -- "$remote" || { echo "$remote isn't one of this repo's remotes"; return; }
  case "$spec" in *[\*\?\[\"\'\$\`]*) echo "name the branch plainly (no wildcards, quotes or variables)"; return ;; esac
  case "$spec" in +*) force=1; spec=${spec#+} ;; esac
  src=${spec%%:*}; dst=${spec#*:}
  [ -n "$src" ] || { echo "deleting a branch isn't allowed"; return; }
  dst=${dst#refs/heads/}
  case "$dst" in refs/*) echo "push branches only"; return ;; HEAD) echo "name the branch: git push $remote HEAD:<branch>"; return ;; esac
  default=$(git -C "$cwd" symbolic-ref --short -q "refs/remotes/$remote/HEAD" 2>/dev/null); default=${default#"$remote"/}
  if [ "$dst" = "$MAIN_BRANCH" ] || [ "$dst" = "$default" ]; then
    echo "$dst is the main line: it changes only through merged pull requests"; return
  fi
  if [ "$force" = 1 ] && [ "$dst" != "$own" ]; then echo "force-pushing is only for your own branch${own:+ ($own)}"; return; fi
  echo ok
}

while IFS= read -r seg; do
  # 0. pushes and merges the checks below can read
  if hidden_push "$seg"; then
    deny "run git push as a plain command (not inside bash -c, eval or a script), so Studio can check it."
  fi
  if api_write "$seg"; then
    deny "no merging or moving branches through gh api. $( [ "$FLOW" = pr ] && echo "Merge pull requests with gh pr merge." || echo "Push with git push, on $APPROVER's go.")"
  fi
  if is_gh "$seg" "pr[[:space:]]+review" && printf '%s' "$seg" | grep -Eq -- '(^|[[:space:]])(-a|--approve)([[:space:]]|$)'; then
    deny "approving a pull request is the human reviewer's job, never a session's."
  fi
  if is_gh "$seg" "pr[[:space:]]+merge" && has_word "$seg" "--admin"; then
    deny "never --admin: merges go through branch protection (CI and the required review)."
  fi

  if [ "$FLOW" = pr ]; then
    # 1. pushes: branches by name, never main, force only onto your own branch
    if is_git "$seg" push; then
      why=$(pr_push_refusal "$seg")
      b=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null); [ -n "$b" ] && [ "$b" != "$MAIN_BRANCH" ] || b='<branch>'
      [ "$why" = ok ] || deny "push a branch by name, like git push -u origin $b (${why:-could not check it}). Never $MAIN_BRANCH, and force (--force-with-lease) only on your own branch."
    fi
    if [ "$role" = owner ] && is_gh "$seg" "repo[[:space:]]+sync"; then
      deny "owners don't sync branches on GitHub. Sync locally with git merge $MAIN_BRANCH."
    fi
    if [ "$role" = owner ] && printf '%s' "$seg" | grep -Eq '(^|[[:space:]/])studio[[:space:]]+lead|\.team/leads' \
       && [ -s "$root/.team/leads" ]; then
      deny "only a lead changes who the leads are."
    fi
    # 2. the main folder may hold the user's local-only, uncommitted files: git never changes it
    if in_main_folder; then
      for w in commit stash reset add rm mv clean restore checkout switch rebase cherry-pick revert am apply; do
        is_git "$seg" "$w" && deny "in the pull request flow, Studio never changes the main folder with git (it may hold $APPROVER's local-only files). Work in a worktree; update the main folder only with git pull --ff-only, or leave it."
      done
      if { is_git "$seg" merge && ! printf '%s' "$seg" | grep -Eq -- '--(abort|ff-only)'; } \
         || { is_git "$seg" pull && ! printf '%s' "$seg" | grep -Eq -- '--ff-only'; }; then
        deny "the main folder is updated only by fast-forward: git pull --ff-only origin $MAIN_BRANCH (or leave it). Merges happen on GitHub."
      fi
    fi
    # 3. merging a pull request: a lead, inside branch protection, with approval
    if is_gh "$seg" "pr[[:space:]]+merge"; then
      [ "$role" = owner ] && deny "owners never merge. Hand back DONE <sha> with your pull request; a lead merges it."
      has_word "$seg" "--auto" && deny "no --auto: merge once studio check says READY, so the board follows right away."
      [ "$APPROVAL" = github ] || quotes_approver || deny "the merge subject must carry $APPROVER's approval in their words, e.g. gh pr merge <n> --merge --match-head-commit <sha> --subject \"Merge <area> #<n>: <summary> ($APPROVER: \\\"sure\\\")\". If they haven't approved it (and there's no standing approval in .team/decisions.md), ask them first."
    fi
  else
    # 1. push (and a pull request merge, which moves the remote's main just the same)
    if is_git "$seg" push || is_gh "$seg" "pr[[:space:]]+merge"; then
      if [ "$role" = "owner" ]; then
        deny "owner sessions never push or merge. Commit on your branch, run \`studio gate\`, and end your turn with DONE <sha> so the orchestrator can merge it."
      fi
      go="$root/.team/push-go"
      if [ ! -s "$go" ]; then
        deny "pushing needs $APPROVER's explicit go for this push. Ask them, then record their exact words with: studio go '$APPROVER: \"<their words>\"'"
      fi
      mkdir -p "$root/.team/logs"
      mv "$go" "$root/.team/logs/push-go.used.$(date +%Y%m%d-%H%M%S)"
    fi
    # 3. merges on the main checkout carry the approver's quoted words
    if [ "$role" = "orchestrator" ]; then
      needs_quote=0
      if is_git "$seg" merge && ! printf '%s' "$seg" | grep -Eq -- '--(abort|continue|quit|skip)'; then needs_quote=1; fi
      if is_git "$seg" commit && [ -f "$(git -C "$cwd" rev-parse --path-format=absolute --git-dir 2>/dev/null)/MERGE_HEAD" ]; then needs_quote=1; fi
      if [ "$needs_quote" = 1 ] && ! quotes_approver; then
        deny "merge messages must carry $APPROVER's approval in their words, e.g. git merge --no-ff <sha> -m \"Merge <area> <sha>: <summary> ($APPROVER: \\\"sure\\\")\". If they haven't approved this merge (and there's no standing approval in .team/decisions.md), ask them first."
      fi
    fi
  fi

  # 2b. .team must never be committed
  if is_git "$seg" add && printf '%s' "$seg" | grep -Eq '(^|[[:space:]/])\.team(/|[[:space:]]|$)'; then
    deny ".team/ is the private team board and is never committed."
  fi
  if is_git "$seg" commit; then
    if git -C "$cwd" diff --cached --name-only 2>/dev/null | grep -q '^\.team/'; then
      deny ".team/ files are staged. Unstage them (git restore --staged .team) — the board is never committed."
    fi
  fi
done <<< "$segments"

# 4. owners stay off the user's dev port; with MANAGE_DEV=no, nobody kills what's on it
p=$DEV_PORT
on_port() { printf '%s' "$cmd" | grep -Eq "(:$p([^0-9]|\$))|((--port|-p|PORT|port)[= ]+$p([^0-9]|\$))"; }
if [ "$role" = "owner" ]; then
  if on_port; then
    deny "port $p is $APPROVER's server. Use your own port, e.g. PORT=$((p + 100)), and stop it when your turn ends."
  fi
  if [ -n "$DEV_COMMAND" ] && printf '%s' "$cmd" | grep -Fq -- "$DEV_COMMAND" \
     && ! printf '%s' "$cmd" | grep -Eq '(--port|-p|PORT|port)[= ]+[0-9]+'; then
    deny "starting the dev server without a port could take $APPROVER's port $p. Pass your own, e.g. PORT=$((p + 100)) $DEV_COMMAND"
  fi
elif [ "$MANAGE_DEV" = no ] && on_port && printf '%s' "$cmd" | grep -Eq '(^|[[:space:]])(kill|pkill|killall)([[:space:]]|$)'; then
  deny "MANAGE_DEV is no: $APPROVER runs their own dev server on port $p, and Studio never stops it."
fi
exit 0
