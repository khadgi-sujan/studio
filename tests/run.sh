#!/usr/bin/env bash
# Studio self-test: builds a throwaway repo and checks the helper and every hook.
# Usage: bash tests/run.sh      (needs git, jq, node)
set -uo pipefail
PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
STUDIO="$PLUGIN/bin/studio"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok   $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

hook() { # hook <script> <cwd> <command-or-url> [field]   (the session id is $SID, empty by default)
  local field="${4:-command}"
  jq -n --arg c "$3" --arg d "$2" --arg f "$field" --arg s "${SID:-}" '{cwd:$d, session_id:$s, tool_input:{($f):$c}}' \
    | bash "$PLUGIN/scripts/$1"
}
unset CLAUDE_CODE_SESSION_ID STUDIO_SESSION   # the tests may run inside a Claude Code session
denied() { hook "$@" | grep -q '"permissionDecision": *"deny"'; }

T=$(cd "$(mktemp -d)" && pwd -P); trap 'lsof -ti tcp:4311 -sTCP:LISTEN 2>/dev/null | xargs kill -9 2>/dev/null; rm -rf "$T"' EXIT
R="$T/proj"; mkdir -p "$R/src" "$R/test"; cd "$R" || exit 1
git init -q -b main
cat > package.json <<'EOF'
{ "name": "t", "private": true, "scripts": { "dev": "node server.js", "build": "node build.js", "test": "node --test" } }
EOF
echo "require('http').createServer((q,r)=>r.end('hi')).listen(process.env.PORT||3000)" > server.js
echo "require('./src/greet'); console.log('built')" > build.js
echo "module.exports = n => 'hello ' + n" > src/greet.js
cat > test/greet.test.js <<'EOF'
const test = require('node:test'); const assert = require('assert'); const g = require('../src/greet');
test('greets by name', () => assert.strictEqual(g('a'), 'hello a'));
test('legacy shout mode', () => assert.strictEqual(g('a').toUpperCase(), 'hello a'));
EOF
git add -A && git commit -qm init

echo "helper"
check "role is none before setup" '[ "$("$STUDIO" role "$R")" = none ]'
check "hooks ignore non-Studio projects" '! denied guard.sh "$R" "git push origin main"'
"$STUDIO" init --main main --dev "npm run dev" --build "npm run build" --test "npm test" --port 4311 --approver Alex >/dev/null
check "init sets FLOW=direct by default" 'grep -q "^FLOW='"'"'direct'"'"'" "$R/.team/config"'
check "init creates the board" '[ -f "$R/.team/board.md" ] && [ -f "$R/.team/config" ] && [ -f "$R/.team/decisions.md" ]'
check ".team is git-ignored" '[ -z "$(git status --porcelain)" ]'
check "role is orchestrator in main checkout" '[ "$("$STUDIO" role "$R")" = orchestrator ]'
git worktree add -q "$R/.claude/worktrees/ui" -b team-ui main
W="$R/.claude/worktrees/ui"
check "role is owner in a worktree" '[ "$("$STUDIO" role "$W")" = owner ]'
check "root from a worktree is the main checkout" '[ "$("$STUDIO" root "$W")" = "$R" ]'
for i in $(seq 1 45); do "$STUDIO" log test "line $i" >/dev/null; done
check "board keeps only the newest 40 log lines" '[ "$(grep -c "^- .* · test · line" .team/board.md)" = 40 ] && grep -q "line 1$" .team/log-archive.md'

echo "hook: push"
check "owner push is blocked" 'denied guard.sh "$W" "git push origin team-ui"'
check "owner push via -C is blocked" 'denied guard.sh "$W" "git -C $R push"'
check "owner push after && is blocked" 'denied guard.sh "$W" "git add -A && git commit -m x && git push"'
check "orchestrator push without a go is blocked" 'denied guard.sh "$R" "git push origin main"'
check "go without quoting Alex is refused" '! "$STUDIO" go "yes push" 2>/dev/null'
"$STUDIO" go 'Alex: "yes, push it"' >/dev/null
check "orchestrator push with a go is allowed" '! denied guard.sh "$R" "git push origin main"'
check "the go is used up by one push" 'denied guard.sh "$R" "git push origin main"'
check "git status is never blocked" '! denied guard.sh "$W" "git status"'

echo "hook: dev port"
check "owner using :4311 is blocked" 'denied guard.sh "$W" "curl -s localhost:4311/"'
check "owner killing port 4311 is blocked" 'denied guard.sh "$W" "lsof -ti:4311 | xargs kill -9"'
check "owner PORT=4311 is blocked" 'denied guard.sh "$W" "PORT=4311 npm run dev"'
check "owner dev server without a port is blocked" 'denied guard.sh "$W" "npm run dev"'
check "owner dev server on own port is allowed" '! denied guard.sh "$W" "PORT=4412 npm run dev"'
check "orchestrator may use :4311" '! denied guard.sh "$R" "curl -s localhost:4311/"'
check "owner browser to localhost:4311 is blocked" 'denied guard-url.sh "$W" "http://localhost:4311/" url'
check "owner browser to own port is allowed" '! denied guard-url.sh "$W" "http://localhost:4412/" url'

echo "hook: .team never committed"
check "git add .team is blocked" 'denied guard.sh "$R" "git add .team/board.md"'
check "git add -f .team/ is blocked" 'denied guard.sh "$R" "git add -f .team/"'
git add -f .team/config
check "commit with .team staged is blocked" 'denied guard.sh "$R" "git commit -m oops"'
git restore --staged .team/config
check "normal commit is allowed" '! denied guard.sh "$R" "git commit -m fine"'

echo "hook: merge quotes"
check "merge without a quote is blocked" 'denied guard.sh "$R" "git merge --no-ff team-ui -m \"Merge ui\""'
check "merge with Alex quote is allowed" '! denied guard.sh "$R" "git merge --no-ff team-ui -m \"Merge ui abc: x (Alex: \\\"sure\\\")\""'
check "merge --abort is allowed" '! denied guard.sh "$R" "git merge --abort"'
check "owner syncing main needs no quote" '! denied guard.sh "$W" "git merge main"'
check "git merge-base is not a merge" '! denied guard.sh "$R" "git merge-base main team-ui"'

echo "gate"
cd "$R"
out=$("$STUDIO" gate 2>&1)
check "gate fails on an unknown test failure" 'printf "%s" "$out" | grep -q "^FAIL — new test failures"'
echo "- legacy shout mode — broken since day one" >> .team/known-failures.md
out=$("$STUDIO" gate 2>&1)
check "gate passes when only known failures fail" 'printf "%s" "$out" | grep -q "^PASS — build ok, tests ok apart from known failures"'
out=$("$STUDIO" gate 2>&1)
check "gate skips code that already passed" 'printf "%s" "$out" | grep -q "^SKIP"'
out=$("$STUDIO" gate --force 2>&1)
check "gate --force always re-runs" 'printf "%s" "$out" | grep -q "^PASS"'
cd "$W"
echo "module.exports = n => 'hello ' + n + ''" > src/greet.js
check "gate refuses uncommitted code" '! "$STUDIO" gate >/dev/null 2>&1'
git commit -qam "ui: tweak greet"
out=$("$STUDIO" gate 2>&1)
check "owner gate passes" 'printf "%s" "$out" | grep -q "^PASS"'
cd "$R"
git merge -q --no-ff team-ui -m 'Merge ui (Alex: "sure")'
out=$("$STUDIO" gate 2>&1)
check "merged result skips (owner passed the same code)" 'printf "%s" "$out" | grep -q "^SKIP"'
echo "module.exports = n => { throw new Error() }" > src/greet.js; echo "require('./src/greet')('x')" > build.js
git commit -qam "break build"
out=$("$STUDIO" gate 2>&1)
check "gate fails on a broken build" 'printf "%s" "$out" | grep -q "^FAIL — build failed"'
git reset -q --hard HEAD~1

echo "dev server"
check "owner can't run Alex's server" '! (cd "$W" && "$STUDIO" dev restart >/dev/null 2>&1)'
out=$("$STUDIO" dev restart 2>&1)
check "orchestrator restarts the dev server" 'printf "%s" "$out" | grep -q "Running: http://localhost:4311" && curl -s localhost:4311 | grep -q hi'
"$STUDIO" dev stop >/dev/null
check "dev stop frees the port and forgets the pid" '! lsof -ti tcp:4311 -sTCP:LISTEN >/dev/null && [ ! -f .team/logs/dev.pid ]'
node -e "require('http').createServer((q,r)=>r.end('other')).listen(4311)" & FOREIGN=$!
for i in $(seq 1 20); do lsof -ti tcp:4311 -sTCP:LISTEN >/dev/null && break; sleep 0.3; done
out=$("$STUDIO" dev stop 2>&1); rc=$?
check "dev stop leaves a server Studio didn't start alone" '[ $rc != 0 ] && printf "%s" "$out" | grep -q "didn.t start" && kill -0 $FOREIGN && curl -s localhost:4311 | grep -q other'
out=$("$STUDIO" dev restart 2>&1); rc=$?
check "dev restart won't take the port from it either" '[ $rc != 0 ] && kill -0 $FOREIGN && curl -s localhost:4311 | grep -q other'
kill $FOREIGN; wait $FOREIGN 2>/dev/null
printf '%s\n%s\n' "$$" "not the real start time" > .team/logs/dev.pid
check "a reused pid isn't taken for Studio's server" '"$STUDIO" dev stop >/dev/null && kill -0 $$'

echo "context and compaction"
TP="$T/t.jsonl"
ctx() { # ctx <mode> <cwd> [extra jq fields] ; runs context.sh with the window set like Claude Code does
  local x="${3:-}"; [ -n "$x" ] || x='{}'
  jq -n --arg d "$2" --arg t "$TP" --argjson x "$x" '{cwd:$d, transcript_path:$t, session_id:"s1"} + $x' \
    | CLAUDE_CODE_AUTO_COMPACT_WINDOW=270000 bash "$PLUGIN/scripts/context.sh" "$1"
}
check "init writes the auto-compact window to local settings" '[ "$(jq -r .env.CLAUDE_CODE_AUTO_COMPACT_WINDOW .claude/settings.local.json)" = 270000 ]'
check "local settings stay out of git" 'git check-ignore -q .claude/settings.local.json'
check "config has COMPACT_AT, not HANDOFF_AFTER" 'grep -q "^COMPACT_AT=270000" .team/config && ! grep -q HANDOFF_AFTER .team/config'
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":90000}}}' > "$TP"
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":250000,"cache_creation_input_tokens":1000}}}' >> "$TP"
ctx record "$R"
check "context recorded for orchestrator" 'grep -q "^251004" .team/context/main.tsv'
n=$(ctx nudge "$R")
check "orchestrator near COMPACT_AT gets a compaction reminder" 'printf "%s" "$n" | grep -q "compact automatically at 270k" && printf "%s" "$n" | grep -q "handoffs/orchestrator.md"'
check "the reminder no longer starts a new session" '! printf "%s" "$n" | grep -qi "fresh orchestrator\|start_session"'
check "the reminder comes once per session" '[ -z "$(ctx nudge "$R")" ]'
n=$(ctx nudge "$R" '{"session_id":"s2"}')
check "another session gets its own reminder" 'printf "%s" "$n" | grep -q "compact automatically"'
n=$(jq -n --arg d "$R" --arg t "$TP" '{cwd:$d, transcript_path:$t, session_id:"s3"}' | env -u CLAUDE_CODE_AUTO_COMPACT_WINDOW bash "$PLUGIN/scripts/context.sh" nudge)
check "without the window set, the orchestrator is told to run studio upgrade" 'printf "%s" "$n" | grep -q "studio upgrade"'
ctx record "$W"
n=$(ctx nudge "$W")
check "owner reminder: compact, don't retire, update the note" 'printf "%s" "$n" | grep -q "don.t retire" && printf "%s" "$n" | grep -q "studio note ui"'
p=$(ctx precompact "$R")
check "precompact keeps the orchestrator role, questions and approvals" 'printf "%s" "$p" | grep -q "ORCHESTRATOR session" && printf "%s" "$p" | grep -q "open question to Alex, word for word" && printf "%s" "$p" | grep -q "approval Alex gave"'
check "precompact ends with re-reading the board" 'printf "%s" "$p" | grep -q "After compacting, re-read $R/.team/board.md"'
check "precompact stays under 10,000 characters" '[ "$(printf "%s" "$p" | wc -c)" -lt 10000 ]'
p=$(ctx precompact "$W")
check "owner precompact names its area and brief" 'printf "%s" "$p" | grep -q "ui OWNER session" && printf "%s" "$p" | grep -q ".team/briefs/ui.md"'
ctx postcompact "$R" '{"trigger":"auto","compact_summary":"SUMMARY-TEXT"}'
check "postcompact saves the summary" 'grep -q SUMMARY-TEXT .team/context/main-summary.md'
a=$(ctx aftercompact "$R")
check "after compacting, the session is told to re-read the board" 'printf "%s" "$a" | jq -e ".hookSpecificOutput.hookEventName == \"SessionStart\"" >/dev/null && printf "%s" "$a" | grep -q "just compacted"'
check "after compacting, the reminder can come again" '[ -n "$(ctx nudge "$R")" ]'
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":115000}}}' > "$TP"
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":200000}}}' >> "$TP"
check "below the reminder line, no reminder" '[ -z "$(ctx nudge "$R" "{\"session_id\":\"s9\"}")" ]'
s=$("$STUDIO" status)
check "status shows the owner branch with context" 'printf "%s" "$s" | grep -q "team-ui — .*251k context, active"'
check "status shows compactions and the window" 'printf "%s" "$s" | grep -q "Orchestrator: .*compacted 1x" && printf "%s" "$s" | grep -q "compact in place at 270k"'
echo "a note" | (cd "$W" && "$STUDIO" note ui >/dev/null)
check "studio note from a worktree writes the main checkout's handoff" 'grep -q "a note" "$R/.team/handoffs/ui.md"'

echo "tasks, reviews and studio check"
Q="$T/tasks"; mkdir -p "$Q"; cd "$Q" || exit 1
git init -q -b main
cat > package.json <<'EOF'
{ "name": "q", "private": true, "scripts": { "build": "node -e 0", "typecheck": "node tc.js" } }
EOF
# A stand-in typecheck: one error per file named bad*.ts
echo "const b=require('fs').readdirSync('.').filter(f=>/^bad.*\.ts$/.test(f)); b.forEach(f=>console.log(f+'(1,1): error TS2322: nope')); process.exit(b.length?2:0)" > tc.js
echo base > app.txt; git add -A && git commit -qm init
"$STUDIO" init --main main --build "node -e 0" --port 4777 --approver Alex >/dev/null
check "init creates the task list and the board points to it" '[ -f .team/tasks.md ] && grep -q "^## TASKS" .team/board.md && grep -q "tasks.md" .team/board.md'
check "config has TYPECHECK_COMMAND" 'grep -q "^TYPECHECK_COMMAND=" .team/config'
"$STUDIO" task add cart-api "cart API step" --owner cart >/dev/null
out=$("$STUDIO" task add checkout "merge checkout | part C" --owner payments --waits "cart-api + security, design" 2>&1)
check "task add records owner and waits" 'printf "%s" "$out" | grep -q "waits on cart-api, security, design"'
check "a | in a title doesn't break the table" 'grep -q "| checkout | merge checkout / part C | payments | pending | cart-api, security, design | — |" .team/tasks.md'
out=$("$STUDIO" task add ship "ship it" --waits "checkout, nosuch" 2>&1)
check "waiting on an unknown task warns" 'printf "%s" "$out" | grep -q "no task called nosuch"'
"$STUDIO" task unwait ship nosuch >/dev/null
check "task ids can't be review names or repeats" '! "$STUDIO" task add security "x" 2>/dev/null && ! "$STUDIO" task add checkout "again" 2>/dev/null'
check "a task can't wait on itself" '! "$STUDIO" task wait ship ship 2>/dev/null'
for i in 1 2 3 4 5; do "$STUDIO" task add "p$i" "parallel $i" >/dev/null & done; wait
check "five sessions adding at once all land" '[ "$("$STUDIO" task list | grep -c "parallel ")" = 5 ]'
for i in 1 2 3 4 5; do "$STUDIO" task rm "p$i" >/dev/null; done
# the lock: a slow but live holder is waited for, never broken; only a dead holder's lock is
LK="$Q/.team/.tasks.lock"
sleep 30 & HOLDER=$!
mkdir "$LK" && echo "$HOLDER" > "$LK/pid"
"$STUDIO" task add slow "added after a slow writer" >/dev/null 2>&1 & WAITER=$!
sleep 7
check "a live writer's lock isn't broken, even after 7s" '[ "$(cat "$LK/pid" 2>/dev/null)" = "$HOLDER" ] && kill -0 $WAITER 2>/dev/null && ! grep -q "| slow |" .team/tasks.md'
rm -rf "$LK"; kill $HOLDER 2>/dev/null; wait $WAITER
check "the waiting writer lands once the lock is free" 'grep -q "| slow |" .team/tasks.md && [ ! -e "$LK" ]'
sh -c 'exit 0' & DEAD=$!; wait $DEAD
mkdir "$LK" && echo "$DEAD" > "$LK/pid"
s0=$(date +%s); "$STUDIO" task add crashed "after a crashed writer" >/dev/null 2>&1; s1=$(date +%s)
check "a crashed writer's lock is cleared at once" 'grep -q "| crashed |" .team/tasks.md && [ $((s1 - s0)) -le 2 ] && [ ! -e "$LK" ]'
mkdir "$LK" && touch -t "$(date -v-5M +%Y%m%d%H%M 2>/dev/null || date -d '5 min ago' +%Y%m%d%H%M)" "$LK"
"$STUDIO" task add old "after an old lock with no pid" >/dev/null 2>&1
check "an old lock with no holder recorded is cleared" 'grep -q "| old |" .team/tasks.md && [ ! -e "$LK" ]'
for t in slow crashed old; do "$STUDIO" task rm "$t" >/dev/null; done
l=$("$STUDIO" task list)
check "list: blocked tasks say what they wait on" 'printf "%s" "$l" | grep -q "blocked: checkout .* waits on: task cart-api (cart, pending); security PASS; design PASS"'
check "list: a task with nothing to wait on is ready to start" 'printf "%s" "$l" | grep -q "ready to start: cart-api"'

git worktree add -q "$Q/wt/cart" -b team-cart main
git worktree add -q "$Q/wt/payments" -b team-payments main
WS="$Q/wt/cart"; WA="$Q/wt/payments"
cd "$WS" && "$STUDIO" task start cart-api >/dev/null
check "an owner starting a task needs no name" 'grep -q "| cart-api | cart API step | cart | in progress |" "$Q/.team/tasks.md"'
echo api > api.txt && git add api.txt && git commit -qm "cart: API step" && "$STUDIO" gate >/dev/null
"$STUDIO" task ready cart-api >/dev/null
cd "$WA" && "$STUDIO" task start checkout >/dev/null
echo checkout > checkout.txt && git add checkout.txt && git commit -qm "payments: checkout C"
A1=$(git rev-parse HEAD)
"$STUDIO" task ready checkout >/dev/null
out=$("$STUDIO" check); rc=$?
check "check: no gate pass is a fix-first" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "FIX      no gate pass for this exact code" && printf "%s" "$out" | grep -q "^NOT READY — fix first: gate pass"'
check "check finds the task from the commit" 'printf "%s" "$out" | grep -q "^Task: checkout"'
check "check ran the typecheck in the worktree" 'printf "%s" "$out" | grep -q "ok       typecheck: 0 errors"'
"$STUDIO" gate >/dev/null
out=$("$STUDIO" check); rc=$?
check "check: only waiting on others gives WAITING (exit 2)" '[ $rc = 2 ] && printf "%s" "$out" | grep -q "^WAITING — .*security PASS; design PASS; cart-api"'

# security reviews the payments commit and re-pins tests on its own branch
git -C "$Q" branch security-checkout-pins "$A1"
git -C "$Q" worktree add -q "$Q/wt/security" security-checkout-pins
SE="$Q/wt/security"
(cd "$SE" && echo pin > checkout.pins.test && git add checkout.pins.test && git commit -qm "security: pins for checkout" \
  && "$STUDIO" review security pass "$A1" --task checkout --pins security-checkout-pins "sec12" >/dev/null)
check "review lands on the board's log" 'grep -q "security · security PASS ${A1:0:8} (task checkout), pins security-checkout-pins" "$Q/.team/board.md"'
out=$("$STUDIO" check); rc=$?
check "check: missing the latest pins is a fix-first" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "does not contain security.s latest pins security-checkout-pins" && printf "%s" "$out" | grep -q "git merge security-checkout-pins"'
check "check: the security PASS counts" 'printf "%s" "$out" | grep -q "ok       security PASS on ${A1:0:8} (sec12)"'
git merge -q --no-edit security-checkout-pins
out=$("$STUDIO" check); rc=$?
check "check: new code needs its own gate pass" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "no gate pass"'
# the reviewer adds to its pins branch after naming it: the branch's tip is what counts
(cd "$SE" && echo pin2 >> checkout.pins.test && git commit -qam "security: re-pin")
"$STUDIO" gate >/dev/null
out=$("$STUDIO" check)
check "check: a pins branch that moved on must be synced again" 'printf "%s" "$out" | grep -q "does not contain security.s latest pins"'
git merge -q --no-edit security-checkout-pins
git merge -q --no-edit team-cart
echo bad > bad1.ts && git add bad1.ts && git commit -qm "payments: oops" && "$STUDIO" gate >/dev/null
out=$("$STUDIO" check); rc=$?
check "check: typecheck errors are a fix-first" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "FIX      typecheck: 1 error(s)"'
check "check: the pins and a task inside this commit count" 'printf "%s" "$out" | grep -q "ok       contains security.s latest pins" && printf "%s" "$out" | grep -q "task cart-api .* is inside this commit"'
check "check: commits since a review are pointed out" 'printf "%s" "$out" | grep -q "security PASS on ${A1:0:8} (sec12) — [0-9]* commit(s) since"'
git rm -q bad1.ts && git commit -qm "payments: fix" && "$STUDIO" gate >/dev/null
A2=$(git rev-parse HEAD); "$STUDIO" task ready checkout >/dev/null
out=$("$STUDIO" check --quick); rc=$?
check "check --quick doesn't run the typecheck" '[ $rc = 2 ] && printf "%s" "$out" | grep -q "typecheck not run on this exact code yet"'
(cd "$SE" && "$STUDIO" review design pass "$A2" "wording ok" >/dev/null)
out=$(cd "$Q" && "$STUDIO" check "$A2"); rc=$?
check "check from the main checkout: READY TO MERGE" '[ $rc = 0 ] && printf "%s" "$out" | grep -q "^READY TO MERGE — ${A2:0:8} (task checkout). After merging: studio task done checkout cart-api"'
check "check from the main checkout runs the typecheck in the owner's worktree" 'printf "%s" "$out" | grep -q "running typecheck .* in $WA"'
st=$(cd "$Q" && "$STUDIO" status)
check "status shows the task ready to merge" 'printf "%s" "$st" | grep -q "ready to merge (run studio check ${A2:0:10}): checkout"'
(cd "$SE" && "$STUDIO" review security fail "$A2" --task checkout "R2: path not checked" >/dev/null)
out=$(cd "$Q" && "$STUDIO" check "$A2"); rc=$?
check "a later FAIL beats an earlier PASS" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "FIX      security FAIL on ${A2:0:8}: R2: path not checked"'
(cd "$SE" && "$STUDIO" review security pass "$A2" --task checkout "R2 fixed" >/dev/null)

# the hook on an owner's DONE
stop() { jq -n --arg d "$1" --arg m "$2" --argjson a "${3:-false}" '{cwd:$d, last_assistant_message:$m, stop_hook_active:$a}' | bash "$PLUGIN/scripts/done-check.sh"; }
check "DONE hook: a ready commit passes quietly" '[ -z "$(stop "$WA" "**DONE ${A2:0:8}**: checkout C")" ]'
(cd "$WA" && echo more >> checkout.txt && git commit -qam "payments: more")
A3=$(git -C "$WA" rev-parse HEAD)
h=$(stop "$WA" "DONE ${A3:0:8}: checkout C, now with more")
check "DONE hook: no gate pass sends the owner back" 'printf "%s" "$h" | jq -e ".decision == \"block\"" >/dev/null && printf "%s" "$h" | grep -q "no gate pass"'
check "DONE hook: never twice in a row" '[ -z "$(stop "$WA" "DONE ${A3:0:8}: x" true)" ]'
check "DONE hook: only for DONE reports" '[ -z "$(stop "$WA" "BLOCKED: which colour?")" ]'
check "DONE hook: not for the orchestrator" '[ -z "$(stop "$Q" "DONE ${A3:0:8}: x")" ]'
check "DONE hook: a sha from elsewhere is ignored" '[ -z "$(stop "$WA" "DONE abcdef1234: x")" ]'
TPD="$T/done.jsonl"
jq -nc --arg t "DONE ${A3:0:8}: from the transcript" '{type:"assistant", message:{content:[{type:"text", text:$t}]}}' > "$TPD"
h=$(jq -n --arg d "$WA" --arg t "$TPD" '{cwd:$d, transcript_path:$t}' | bash "$PLUGIN/scripts/done-check.sh")
check "DONE hook: reads the report from the transcript too" 'printf "%s" "$h" | grep -q "\"block\""'

# merged: a repeat DONE is caught
cd "$Q" && git merge -q --no-ff "$A2" -m 'Merge checkout (Alex: "sure")'
"$STUDIO" task done checkout cart-api >/dev/null
out=$("$STUDIO" check "$A2"); rc=$?
check "check: work already merged is NOT NEEDED" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "^NOT NEEDED — ${A2:0:8} is already merged into main"'
git -C "$WS" merge -q main && (cd "$WS" && git commit -q --allow-empty -m "cart: nothing new")
E=$(git -C "$WS" rev-parse HEAD)
out=$("$STUDIO" check "$E"); rc=$?
check "check: the same code as main is NOT NEEDED" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "same code is already on main"'
h=$(stop "$WS" "DONE ${E:0:8}: again")
check "DONE hook: a repeat DONE sends the owner back" 'printf "%s" "$h" | grep -q "already on main"'
l=$("$STUDIO" task list)
check "list: done tasks drop off and what waited on them is ready" '! printf "%s" "$l" | grep -q "checkout —" && printf "%s" "$l" | grep -q "ready to start: ship"'
check "list --all shows done tasks" '"$STUDIO" task list --all | grep -q "done: checkout"'
check "check leaves git status clean" '[ -z "$(git status --porcelain --untracked-files=no)" ]'

echo "upgrade an older .team/"
U="$T/old"; mkdir -p "$U"; cd "$U" || exit 1
git init -q -b main && echo x > f && git add f && git commit -qm init
"$STUDIO" init --main main --port 4999 --approver Alex >/dev/null
rm -rf .claude
awk '/^# Sessions compact in place/{print "# When a session'"'"'s context has grown this many tokens past its starting size, Studio nudges it to"; next}
     /^# Sessions start around/{print "# hand off to a fresh session. (Sessions start big with many tools installed; only growth counts.)"; next}
     /^COMPACT_AT=/{print "HANDOFF_AFTER=150000"; next} /^FLOW=/ || /^# How work reaches/ || /^# pr: owners push/ {next} {print}' .team/config > c.tmp && mv c.tmp .team/config
check "old-style config has HANDOFF_AFTER and no FLOW" 'grep -q "^HANDOFF_AFTER=" .team/config && ! grep -q "FLOW" .team/config'
rm .team/tasks.md
awk '/^## TASKS/{skip=1; next} skip && /^## /{skip=0} !skip' .team/board.md > b.tmp && mv b.tmp .team/board.md
check "old-style board has no task list" '! grep -q "^## TASKS" .team/board.md'
"$STUDIO" upgrade >/dev/null
check "upgrade adds the task list and a TASKS section before WAITING ON" '[ -f .team/tasks.md ] && awk "/^## TASKS/{t=NR} /^## WAITING ON/{w=NR} END{exit !(t && w && t < w)}" .team/board.md'
"$STUDIO" task add first "first task" >/dev/null
"$STUDIO" upgrade >/dev/null
check "re-running upgrade keeps tasks and adds no second section" 'grep -q "| first |" .team/tasks.md && [ "$(grep -c "^## TASKS" .team/board.md)" = 1 ]'
check "upgrade adds FLOW=direct, once" '[ "$(grep -c "^FLOW=" .team/config)" = 1 ] && grep -q "^FLOW='"'"'direct'"'"'" .team/config'
check "upgrade swaps HANDOFF_AFTER for COMPACT_AT" 'grep -q "^COMPACT_AT=270000" .team/config && ! grep -q "HANDOFF_AFTER\|hand off to a fresh" .team/config'
check "upgrade writes the window, keeping other local settings" '[ "$(jq -r .env.CLAUDE_CODE_AUTO_COMPACT_WINDOW .claude/settings.local.json)" = 270000 ]'
echo '{"permissions":{"allow":["Bash(ls)"]}}' > .claude/settings.local.json
sed -i "" "s/^COMPACT_AT=.*/COMPACT_AT=300000/" .team/config
"$STUDIO" upgrade >/dev/null
check "re-running upgrade applies a new COMPACT_AT and keeps permissions" '[ "$(jq -r .env.CLAUDE_CODE_AUTO_COMPACT_WINDOW .claude/settings.local.json)" = 300000 ] && jq -e ".permissions.allow[0]" .claude/settings.local.json >/dev/null'
check "upgrade leaves git status clean" '[ -z "$(git status --porcelain)" ]'
sed -i "" "s/^COMPACT_AT=.*/COMPACT_AT=50000/" .team/config
check "COMPACT_AT under 100k is refused" '! "$STUDIO" upgrade >/dev/null 2>&1'
cd "$R" || exit 1
check "status shows the merge" 'printf "%s" "$s" | grep -q "Merge ui"'

echo "pull request flow (FLOW=pr)"
P="$T/prflow"; mkdir -p "$P"; cd "$P" || exit 1
git init -q -b main && echo x > f && git add f && git commit -qm init
git init -q --bare "$T/origin.git" && git remote add origin "$T/origin.git" && git push -q origin main 2>/dev/null
git remote set-head origin main
check "init refuses an unknown flow" '! "$STUDIO" init --main main --port 4888 --approver Alex --flow sometimes >/dev/null 2>&1'
CLAUDE_CODE_SESSION_ID=lead-1 "$STUDIO" init --main main --build "node -e 0" --dev "node -e 0" --port 4888 --approver Alex --flow pr >/dev/null
check "init --flow pr: FLOW=pr, local gate off, dev server left to the user" 'grep -q "^FLOW='"'"'pr'"'"'" .team/config && grep -q "^LOCAL_GATE='"'"'off'"'"'" .team/config && grep -q "^MANAGE_DEV='"'"'no'"'"'" .team/config'
check "init records the session that set up as the lead" '[ "$(cat .team/leads)" = lead-1 ]'
git worktree add -q "$P/wt/ui" -b team-ui main; git worktree add -q "$P/wt/api" -b team-api main
WP="$P/wt/ui"
role_of() { STUDIO_SESSION="$1" "$STUDIO" role "$2"; }
check "pr roles: a lead is a lead in the main folder and in a worktree" '[ "$(role_of lead-1 "$P")" = orchestrator ] && [ "$(role_of lead-1 "$WP")" = orchestrator ]'
check "pr roles: any other session is an owner, even in the main folder" '[ "$(role_of someone "$P")" = owner ] && [ "$(role_of "" "$P")" = owner ]'
check "pr roles: studio role reads the session id from the environment" '[ "$(cd "$P" && CLAUDE_CODE_SESSION_ID=lead-1 "$STUDIO" role)" = orchestrator ]'
pushok() { ! SID=own-ui denied guard.sh "$WP" "$1"; }
pushno() { SID=own-ui denied guard.sh "$WP" "$1"; }
leadok() { ! SID=lead-1 denied guard.sh "$P" "$1"; }
leadno() { SID=lead-1 denied guard.sh "$P" "$1"; }
check "pr push: own branch by name, no go needed" 'pushok "git push -u origin team-ui" && pushok "git push origin team-ui:team-ui" && pushok "git push origin HEAD:team-ui" && pushok "git push --set-upstream origin team-ui 2>&1 | tail -3"'
check "pr push: the lead pushes branches too, without a go" '[ ! -e .team/push-go ] && leadok "git push -u origin team-api"'
check "pr push: a plain push to another branch is fine" 'pushok "git push origin team-api"'
check "pr push: never main" 'pushno "git push origin main" && pushno "git push -u origin main" && leadno "git push origin main" && leadno "git push origin main:main"'
check "pr push: never HEAD:main or a branch onto main" 'pushno "git push origin HEAD:main" && pushno "git push origin team-ui:main" && pushno "git push origin refs/heads/team-ui:refs/heads/main" && pushno "git push origin team-ui:refs/heads/main"'
check "pr push: HEAD alone must name its branch" 'pushno "git push origin HEAD" && leadno "git push origin HEAD"'
check "pr push: force only onto your own branch, only with lease" 'pushok "git push --force-with-lease origin team-ui" && pushok "git push origin +team-ui" && pushno "git push -f origin team-ui" && pushno "git push --force origin team-ui"'
check "pr push: never force another branch or main" 'pushno "git push --force-with-lease origin team-api" && pushno "git push origin +team-api" && pushno "git push origin +team-ui:main" && pushno "git push --force-with-lease origin team-ui:main"'
check "pr push: no --all, --mirror, --tags, --delete, tags" 'pushno "git push --all origin" && pushno "git push --mirror origin" && pushno "git push --tags origin" && pushno "git push origin --delete team-ui" && pushno "git push origin :team-ui" && pushno "git push origin v1:refs/tags/v1"'
check "pr push: one plain refspec, on a known remote" 'pushno "git push" && pushno "git push origin" && pushno "git push origin team-ui main" && pushno "git push $T/origin.git team-ui" && pushno "git push origin \"*\"" && pushno "git push origin refs/heads/*:refs/heads/*" && pushno "git push origin \$B"'
check "pr push: no git -C or -c tricks" 'pushno "git -C $P push origin main" && pushno "git -C $WP push origin team-ui" && pushno "git -c remote.origin.mirror=true push origin team-ui"'
check "pr push: a second push in the same command is checked too" 'pushno "git push origin team-ui && git push origin main" && pushno "git push origin team-ui; git push origin HEAD:main"'
check "pr push: a push hidden in bash -c or eval is refused" 'pushno "bash -c \"git push origin main\"" && pushno "eval '"'"'git push origin main'"'"'" && leadno "sh -c \"git push origin team-ui\""'
check "pr push: a commit message that mentions push is fine" 'pushok "git commit -m \"fix push button\""'
git -C "$P" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/team-ui
check "pr push: never the remote's default branch, whatever its name" 'pushno "git push origin team-ui"'
git -C "$P" remote set-head origin main
check "pr main folder: git never changes it" 'leadno "git commit -m x" && leadno "git stash" && leadno "git reset --hard" && leadno "git add -A" && leadno "git checkout -- f" && leadno "git clean -fd" && leadno "git pull origin main"'
check "pr main folder: no local merges, even quoted" 'leadno "git merge --no-ff team-ui -m \"Merge ui (Alex: \\\"sure\\\")\""'
check "pr main folder: fast-forward updates and reads are fine" 'leadok "git pull --ff-only origin main" && leadok "git merge --ff-only origin/main" && leadok "git status" && leadok "git fetch origin"'
check "pr main folder: an owner there is held to it too" 'SID=someone denied guard.sh "$P" "git commit -m x"'
check "pr worktrees: owners commit and sync as usual" 'pushok "git commit -m x" && pushok "git merge main"'
check "pr leads: only a lead changes the lead list" 'pushno "studio lead add own-ui" && pushno "echo own-ui >> $P/.team/leads" && leadok "studio lead add lead-2"'
check "pr gh: owners open pull requests but never merge or approve" 'pushok "gh pr create --base main --head team-ui --fill" && pushno "gh pr merge 7 --merge" && SID=someone denied guard.sh "$P" "gh pr merge 7 --merge" && pushno "gh pr review 7 --approve" && pushno "gh repo sync"'
check "pr gh: a lead's merge needs the approver's quote" 'leadno "gh pr merge 7 --merge" && leadok "gh pr merge 7 --merge --match-head-commit abc --subject \"Merge ui #7: x (Alex: \\\"sure\\\")\""'
check "pr gh: never --admin or --auto" 'leadno "gh pr merge 7 --merge --admin --subject \"Merge ui #7 (Alex: \\\"sure\\\")\"" && leadno "gh pr merge 7 --auto --merge --subject \"Merge ui #7 (Alex: \\\"sure\\\")\""'
check "pr gh: no approving, no merging or moving refs through the API" 'leadno "gh pr review 7 -a" && leadno "gh api -X PUT repos/o/r/pulls/7/merge" && leadno "gh api repos/o/r/merges -f base=main -f head=x" && leadno "gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc"'
check "pr gh: reading refs through the API is fine" 'leadok "gh api repos/o/r/git/refs/heads/main"'
sed -i "" "s/^APPROVAL=.*/APPROVAL='github'/" .team/config
check "pr APPROVAL=github: an approved review is enough, no quote needed" 'leadok "gh pr merge 7 --merge --match-head-commit abc"'
sed -i "" "s/^APPROVAL=.*/APPROVAL='quote'/" .team/config
check "pr MANAGE_DEV=no: Studio never stops or kills the user's server" '! (CLAUDE_CODE_SESSION_ID=lead-1 "$STUDIO" dev restart >/dev/null 2>&1) && leadno "lsof -ti:4888 | xargs kill -9"'
sed -i "" "s/^DEV_HOSTS=.*/DEV_HOSTS='localhost, dev.example.test'/" .team/config
check "DEV_HOSTS: owners stay off the user's server on any of its hosts" 'SID=own-ui denied guard-url.sh "$WP" "http://dev.example.test:4888/app" url && SID=own-ui denied guard-url.sh "$WP" "localhost:4888" url'
check "DEV_HOSTS: other ports, other hosts and leads are fine" '! SID=own-ui denied guard-url.sh "$WP" "http://dev.example.test:4990/" url && ! SID=own-ui denied guard-url.sh "$WP" "http://127.0.0.1:4888/" url && ! SID=lead-1 denied guard-url.sh "$P" "http://dev.example.test:4888/" url'

# studio check reads the pull request through gh (a stand-in here)
mkdir -p "$T/bin"
cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2" = "pr view" ] && [ -f "$FAKE_PR" ] && { cat "$FAKE_PR"; exit 0; }
[ "$1 $2" = "pr list" ] && { printf '12\tfeature-a\tAdd a thing\n15\tfix-b\tFix | the other\n'; exit 0; }
echo "no pull requests found" >&2; exit 1
EOF
chmod +x "$T/bin/gh"
export FAKE_PR="$T/pr.json"
cd "$WP" && echo ui > ui.txt && git add ui.txt && git commit -qm "ui: thing"
C=$(git rev-parse HEAD)
pr() { # pr <head> <state> <review decision> <check-rollup json>
  jq -n --arg h "$1" --arg s "$2" --arg d "$3" --argjson r "$4" \
    '{number:7, url:"https://example.test/pull/7", state:$s, baseRefName:"main", headRefOid:$h, mergeable:"MERGEABLE", reviewDecision:$d, latestReviews:[], statusCheckRollup:$r}' > "$FAKE_PR"
}
pcheck() { PATH="$T/bin:$PATH" STUDIO_SESSION=own-ui "$STUDIO" check "$@"; }
rm -f "$FAKE_PR"; out=$(pcheck); rc=$?
check "pr check: no pull request is a fix-first" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "no pull request for team-ui"'
pr 0000000000000000000000000000000000000000 OPEN APPROVED '[]'; out=$(pcheck); rc=$?
check "pr check: a pull request behind the commit says push" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "Push the branch (git push origin team-ui)"'
pr "$C" OPEN "" '[{"name":"build","status":"IN_PROGRESS","conclusion":""}]'; out=$(pcheck); rc=$?
check "pr check: CI running and no review yet is WAITING" '[ $rc = 2 ] && printf "%s" "$out" | grep -q "CI still running on #7" && printf "%s" "$out" | grep -q "^WAITING — .*review approval"'
pr "$C" OPEN APPROVED '[{"name":"build","status":"COMPLETED","conclusion":"FAILURE"},{"context":"lint","state":"SUCCESS"}]'; out=$(pcheck); rc=$?
check "pr check: failed CI is a fix-first, by name" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "CI failed on #7: build$"'
pr "$C" OPEN CHANGES_REQUESTED '[{"name":"build","status":"COMPLETED","conclusion":"SUCCESS"}]'; out=$(pcheck); rc=$?
check "pr check: requested changes are a fix-first" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "the reviewer asked for changes on #7"'
pr "$C" MERGED APPROVED '[]'; out=$(pcheck); rc=$?
check "pr check: a closed or merged pull request isn't ready" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "#7 is MERGED, not open"'
pr "$C" OPEN APPROVED '[{"name":"build","status":"COMPLETED","conclusion":"SUCCESS"},{"context":"ci/x","state":"SUCCESS"}]'; out=$(pcheck); rc=$?
check "pr check: green CI and an approved review is READY, with no local gate" '[ $rc = 0 ] && printf "%s" "$out" | grep -q "local gate off" && printf "%s" "$out" | grep -q "ok       CI green on #7 (2 check(s))" && printf "%s" "$out" | grep -q "^READY TO MERGE — .*gh pr merge 7 --match-head-commit $C"'
out=$(cd "$P" && STUDIO_SESSION=lead-1 PATH="$T/bin:$PATH" "$STUDIO" check "$C"); rc=$?
check "pr check: the lead gets the same verdict from the main folder" '[ $rc = 0 ] && printf "%s" "$out" | grep -q "^READY TO MERGE"'
sed -i "" "s/^LOCAL_GATE=.*/LOCAL_GATE='on'/" "$P/.team/config"
out=$(pcheck); rc=$?
check "pr check: LOCAL_GATE=on still needs a local gate pass" '[ $rc = 1 ] && printf "%s" "$out" | grep -q "no gate pass for this exact code"'
sed -i "" "s/^LOCAL_GATE=.*/LOCAL_GATE='off'/" "$P/.team/config"
h=$(jq -n --arg d "$WP" '{cwd:$d, session_id:"own-ui", last_assistant_message:"DONE: audit written to docs/audit.md"}' | bash "$PLUGIN/scripts/done-check.sh")
check "DONE with no sha (nothing to merge) passes quietly" '[ -z "$h" ]'
(cd "$P" && PATH="$T/bin:$PATH" "$STUDIO" import-prs >/dev/null && PATH="$T/bin:$PATH" "$STUDIO" import-prs >/dev/null)
check "import-prs adds each open pull request once" '[ "$(grep -c "^| pr-1[25] |" "$P/.team/tasks.md")" = 2 ] && grep -q "| pr-15 | #15 Fix / the other (fix-b) |" "$P/.team/tasks.md"'
unset FAKE_PR

# direct flow is unchanged: roles come from folders, owners never push, even their own branch
sed -i "" "s/^FLOW=.*/FLOW='direct'/" "$P/.team/config"
check "direct: a lead's session id doesn't matter, the folder does" '[ "$(role_of lead-1 "$WP")" = owner ] && [ "$(role_of nobody "$P")" = orchestrator ]'
check "direct: owner push of its own branch is still blocked" 'SID=lead-1 denied guard.sh "$WP" "git push -u origin team-ui"'
check "direct: studio check doesn't look for a pull request" '! (cd "$P" && "$STUDIO" check "$C") | grep -q "pull request"'
check "direct: an owner never merges a pull request" 'denied guard.sh "$WP" "gh pr merge 7 --merge"'
check "direct: a pull request merge needs a go, like a push, and uses it up" 'denied guard.sh "$P" "gh pr merge 7 --merge" && (cd "$P" && "$STUDIO" go '"'"'Alex: "yes"'"'"' >/dev/null) && ! denied guard.sh "$P" "gh pr merge 7 --merge" && [ ! -e "$P/.team/push-go" ]'
check "direct: a push hidden in bash -c is refused, even with a go" '(cd "$P" && "$STUDIO" go '"'"'Alex: "yes"'"'"' >/dev/null) && denied guard.sh "$P" "bash -c \"git push origin main\""'
check "direct: no approving and no API merges" 'denied guard.sh "$P" "gh pr review 7 --approve" && denied guard.sh "$P" "gh api -X PUT repos/o/r/pulls/7/merge"'
rm -f "$P/.team/push-go"

echo "security: .team/config is data, never code"
X="$T/cfg"; mkdir -p "$X"; cd "$X" || exit 1
git init -q -b main && echo x > f && git add f && git commit -qm init
"$STUDIO" init --main main --port 4555 --approver "Sam O'Neil" >/dev/null
check "a value with a quote reads back as written" '[ "$(. "$PLUGIN/scripts/config.sh"; read_config .team/config; printf "%s" "$APPROVER")" = "Sam O'"'"'Neil" ]'
cat >> .team/config <<EOF
PROJECT=\$(touch $T/pwn1)
APPROVER=\`touch $T/pwn2\`
DEV_PORT=4555; touch $T/pwn3
touch $T/pwn4
PATH=/nowhere
MAIN_BRANCH="main"\$(touch $T/pwn5)
EOF
git worktree add -q "$X/wt" -b team-x main
hook guard.sh "$X/wt" "git push origin main" >/dev/null; hook guard-url.sh "$X/wt" "http://localhost:4555/" url >/dev/null
jq -n --arg d "$X" '{cwd:$d, session_id:"s"}' | bash "$PLUGIN/scripts/context.sh" record >/dev/null
"$STUDIO" status >/dev/null 2>&1; "$STUDIO" log t "x" >/dev/null 2>&1
check "commands in config values never run, in hooks or the helper" '! ls "$T"/pwn* >/dev/null 2>&1'
check "values are taken literally" '[ "$(. "$PLUGIN/scripts/config.sh"; read_config .team/config; printf "%s" "$PROJECT")" = "\$(touch $T/pwn1)" ]'
check "unknown keys are ignored (PATH stays as it was)" '[ "$(. "$PLUGIN/scripts/config.sh"; read_config .team/config; printf "%s" "$PATH")" = "$PATH" ]'

echo "security: secrets are masked in printed logs"
M="$T/mask"; mkdir -p "$M"; cd "$M" || exit 1
git init -q -b main
cat > build.js <<'EOF'
console.log('API_KEY=sk_live_abc123'); console.log('Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload');
console.log('password: hunter2'); console.log('commit ' + 'deadbeef'.repeat(5));
console.log('aws ' + 'AKIAxyz0123456789ABCDEFghijklmnopqrstuvw'); console.log('src/components/very/long/path/that/is/just/a/path.js');
process.exit(1)
EOF
git add -A && git commit -qm init
"$STUDIO" init --main main --build "node build.js" --port 4556 --approver Alex >/dev/null
out=$("$STUDIO" gate 2>&1)
check "gate output hides KEY=, Bearer, password:, long hex and base64-like runs" '! printf "%s" "$out" | grep -Eq "sk_live|eyJhbG|hunter2|deadbeefdeadbeef|AKIAxyz" && printf "%s" "$out" | grep -q "API_KEY=\*\*\*"'
check "ordinary paths are left readable" 'printf "%s" "$out" | grep -q "src/components/very/long/path/that/is/just/a/path.js"'
check "the raw log keeps the real text locally" 'grep -q hunter2 .team/logs/gate-*-build.log'

echo "compaction can be turned off"
sed -i "" "s/^COMPACT_AT=.*/COMPACT_AT=off/" .team/config
"$STUDIO" upgrade >/dev/null
check "COMPACT_AT=off removes Studio's window" '[ "$(jq -r ".env.CLAUDE_CODE_AUTO_COMPACT_WINDOW // \"none\"" .claude/settings.local.json)" = none ]'
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":300000}}}' > "$T/big.jsonl"
n=$(jq -n --arg d "$M" --arg t "$T/big.jsonl" '{cwd:$d, transcript_path:$t, session_id:"s9"}' | bash "$PLUGIN/scripts/context.sh" nudge)
check "COMPACT_AT=off: no compaction reminders" '[ -z "$n" ]'
cd "$R" || exit 1

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
