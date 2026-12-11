#!/usr/bin/env bash
# Studio context watcher. Long-lived sessions (orchestrator and owners) compact in place instead of
# handing off to a new session. `studio init` / `studio upgrade` set the auto-compact window to
# COMPACT_AT through the project's .claude/settings.local.json, and these hooks keep compaction safe:
#   record       (Stop)                   save this session's context size to .team/context/ for /team status
#   nudge        (UserPromptSubmit)       once, when the context gets near COMPACT_AT, remind the session to
#                                         put everything on disk (board, handoff note) before it compacts
#   precompact   (PreCompact)             tell the summary what it must keep (role, owners, questions, approvals)
#   postcompact  (PostCompact)            save the summary to .team/context/ and count the compaction
#   aftercompact (SessionStart: compact)  tell the compacted session to re-read the board before acting
set -uo pipefail
STUDIO="$(cd "$(dirname "$0")/.." && pwd)/bin/studio"
# shellcheck disable=SC1091
. "$(dirname "$0")/config.sh"
mode="${1:-record}"
input=$(cat)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty')
tp=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
role=$(STUDIO_SESSION="$sid" "$STUDIO" role "$cwd")
[ "$role" = "none" ] && exit 0
root=$("$STUDIO" root "$cwd")
read_config "$root/.team/config"
: "${COMPACT_AT:=270000}" "${APPROVER:=the approver}" "${PROJECT:=$(basename "$root")}"
NOTE_BEFORE=40000   # how long before COMPACT_AT the one-time reminder comes

# The window Claude Code really uses: settings `env` entries are written into Claude Code's process
# environment, so hooks see them. Empty means this project hasn't run `studio upgrade` yet.
to_tokens() {
  case "$1" in
    *[kK]) echo $(( ${1%[kK]} * 1000 )) ;;
    *[mM]) echo $(( ${1%[mM]} * 1000000 )) ;;
    ''|*[!0-9]*) echo "" ;;
    *) echo "$1" ;;
  esac
}
window=$(to_tokens "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}")
# COMPACT_AT=off: the user turned Studio's window off. Record sizes for /team status, but never remind.
if [ "$COMPACT_AT" = off ]; then
  [ "$mode" = nudge ] && exit 0
  COMPACT_AT=270000
fi

if [ "$role" = "orchestrator" ]; then
  key=main; who=orchestrator; note="$root/.team/handoffs/orchestrator.md"; brief=""
else
  branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)
  key=$(printf '%s' "$branch" | tr '/' '_')
  # claude/team-demo-c04fdc -> demo ; team-ui -> ui
  who=$(printf '%s' "${branch##*/}" | sed -E 's/^team-//; s/-[0-9a-f]{6}$//')
  note="$root/.team/handoffs/$who.md"; brief="$root/.team/briefs/$who.md"
fi
ctxdir="$root/.team/context"; mkdir -p "$ctxdir"
flag="$ctxdir/$key.nudged"

usage_sum='select(.isSidechain != true) | .message.usage? // empty
  | ((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0))'
tokens=0; start=0
if [ -n "$tp" ] && [ -f "$tp" ]; then
  tokens=$(tail -n 300 "$tp" 2>/dev/null | jq -r "$usage_sum" 2>/dev/null | tail -1)
  start=$(head -n 300 "$tp" 2>/dev/null | jq -r "$usage_sum" 2>/dev/null | head -1)
fi
tokens=${tokens:-0}; start=${start:-0}
grown=$((tokens - start))
at=${window:-$COMPACT_AT}

reread() {
  if [ "$role" = "orchestrator" ]; then
    echo "re-read $root/.team/board.md, $root/.team/decisions.md and your handoff note $note before acting"
  else
    echo "re-read $root/.team/board.md, $root/.team/decisions.md, your brief $brief and your handoff note $note before acting"
  fi
}

case "$mode" in
  record)
    printf '%s\t%s\t%s\n' "$tokens" "$(date '+%Y-%m-%d %H:%M')" "$grown" > "$ctxdir/$key.tsv"
    # Below the reminder line again (it compacted): the next approach gets a fresh reminder.
    [ "$tokens" -lt $((at - NOTE_BEFORE)) ] 2>/dev/null && rm -f "$flag"
    ;;

  nudge)
    [ "$tokens" -ge $((at - NOTE_BEFORE)) ] 2>/dev/null || exit 0
    [ -n "$sid" ] && [ "$(cat "$flag" 2>/dev/null)" = "$sid" ] && exit 0
    printf '%s' "$sid" > "$flag"
    k=$((tokens / 1000)); lim=$((at / 1000))
    if [ -z "$window" ]; then
      if [ "$role" = "orchestrator" ]; then
        msg="Studio: this session's context is ${k}k tokens, but this project's auto-compact window isn't set yet, so it will keep growing. Run \`studio upgrade\` in the main checkout (it sets the window to COMPACT_AT, ${lim}k), then tell $APPROVER in one line that sessions now compact in place."
      else
        msg="Studio: this session's context is ${k}k tokens and this project's auto-compact window isn't set yet. Add one line to your next report: 'orchestrator: please run studio upgrade'. Keep your handoff note current meanwhile (\`studio note $who\`)."
      fi
    elif [ "$role" = "orchestrator" ]; then
      msg="Studio: this session's context is ${k}k tokens. It will compact automatically at ${lim}k and carry on in this same session (no new orchestrator). Before then, after the current step: make sure .team/board.md is true (NOW, OWNERSHIP with session ids, WAITING ON with $APPROVER's open questions word for word), put lasting decisions in .team/decisions.md, and update .team/handoffs/orchestrator.md (in-flight owners, their quoted approvals that still apply, gotchas), so nothing lives only in this conversation. If $APPROVER wants it sooner, they can type /compact."
    else
      msg="Studio: this session's context is ${k}k tokens. It will compact automatically at ${lim}k and you carry on in this same session (don't retire for this). Before then, after the current piece: commit, and update your handoff note with \`studio note $who\` (what you own, where things stand, open threads, $APPROVER's open questions and approvals word for word, gotchas), so nothing lives only in this conversation."
    fi
    jq -n --arg c "$msg" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
    ;;

  precompact)
    # Plain stdout becomes instructions for the compaction summary (kept well under 10,000 chars).
    if [ "$role" = "orchestrator" ]; then
      cat <<EOF
Studio: this is the ORCHESTRATOR session of the Studio team for $PROJECT (main checkout: $root). It keeps going after this summary, so the summary is its memory. Keep:
- Its role: the Studio orchestrator. It briefs owner sessions, merges their finished work, keeps .team/board.md true and $APPROVER's dev server current, does no feature work, and never pushes without $APPROVER's fresh go.
- Every owner in flight: area, session id, current task, last report (DONE <sha> / BLOCKED / working), and commits waiting to merge.
- Every open question to $APPROVER, word for word, and which ones they have answered.
- Every approval $APPROVER gave in this conversation, quoted word for word, with what it covers and whether it was used up (a push go covers one push).
- Anything decided or promised that isn't yet in .team/board.md or .team/decisions.md.
- Gotchas learned in this session.
Drop file contents, tool output and finished back-and-forth.
End the summary with: "After compacting, $(reread)."
EOF
      own=$(awk '/^## OWNERSHIP/{f=1; next} /^## /{f=0} f && /^\|/' "$root/.team/board.md" 2>/dev/null | head -c 3000)
      [ -n "$own" ] && printf '\nFor reference, the board'"'"'s ownership table right now:\n%s\n' "$own"
    else
      cat <<EOF
Studio: this is the $who OWNER session of the Studio team for $PROJECT (worktree: $cwd, branch: ${branch:-?}). It keeps going after this summary, so the summary is its memory. Keep:
- Its role: owner of the "$who" area only (paths are in its brief). It never pushes, never uses $APPROVER's dev port, and reports to the orchestrator with DONE / BLOCKED.
- The task in hand: $APPROVER's words for it quoted, what's done (commit shas, gate results), what's left, and the next step.
- Every open question to $APPROVER, word for word, and every approval they gave, quoted word for word.
- Messages from other sessions still to act on (who sent them, session id, what they asked).
- Gotchas learned in this session.
Drop file contents, tool output and finished back-and-forth.
End the summary with: "After compacting, $(reread)."
EOF
    fi
    ;;

  postcompact)
    printf '%s' "$input" | jq -r '.compact_summary // empty' > "$ctxdir/$key-summary.md"
    printf '%s\t%s\n' "$(date '+%Y-%m-%d %H:%M')" "$(printf '%s' "$input" | jq -r '.trigger // "?"')" >> "$ctxdir/$key.compactions"
    rm -f "$flag"
    ;;

  aftercompact)
    rm -f "$flag"
    if [ "$role" = "orchestrator" ]; then r="the Studio orchestrator for $PROJECT"; else r="the $who owner on $PROJECT"; fi
    msg="Studio: this session was just compacted. You are still $r, in the same session. Before doing anything else, $(reread). The board and those files win over the summary wherever they disagree. (The summary is also saved at $ctxdir/$key-summary.md.)"
    jq -n --arg c "$msg" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$c}}'
    ;;
esac
exit 0
