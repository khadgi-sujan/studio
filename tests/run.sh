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

hook() { # hook <script> <cwd> <command-or-url> [field]
  local field="${4:-command}"
  jq -n --arg c "$3" --arg d "$2" --arg f "$field" '{cwd:$d, tool_input:{($f):$c}}' | bash "$PLUGIN/scripts/$1"
}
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

echo "context"
TP="$T/t.jsonl"
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":90000}}}' > "$TP"
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":250000,"cache_creation_input_tokens":1000}}}' >> "$TP"
jq -n --arg d "$R" --arg t "$TP" '{cwd:$d, transcript_path:$t}' | bash "$PLUGIN/scripts/context.sh" record
check "context recorded for orchestrator" 'grep -q "^251004" .team/context/main.tsv'
n=$(jq -n --arg d "$R" --arg t "$TP" '{cwd:$d, transcript_path:$t}' | bash "$PLUGIN/scripts/context.sh" nudge)
check "big orchestrator context gets a handoff nudge" 'printf "%s" "$n" | grep -q "handoff"'
jq -n --arg d "$W" --arg t "$TP" '{cwd:$d, transcript_path:$t}' | bash "$PLUGIN/scripts/context.sh" record
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":150000}}}' > "$TP"
echo '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":200000}}}' >> "$TP"
n=$(jq -n --arg d "$R" --arg t "$TP" '{cwd:$d, transcript_path:$t}' | bash "$PLUGIN/scripts/context.sh" nudge)
check "big starting size alone gets no nudge (only growth counts)" '[ -z "$n" ]'
s=$("$STUDIO" status)
check "status shows the owner branch with context" 'printf "%s" "$s" | grep -q "team-ui — .*251k context (+161k since start)"'
check "status shows the merge" 'printf "%s" "$s" | grep -q "Merge ui"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
