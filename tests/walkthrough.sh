#!/usr/bin/env bash
# Studio walkthrough: setup → add owner → owner work → merge → status → ship guard,
# following the skill files step by step on a throwaway copy of a tiny project.
# Every git/dev command is first passed through the real hook (as Claude Code would),
# and only runs if the hook allows it.
#   bash tests/walkthrough.sh <empty-or-new-folder>
set -uo pipefail
PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$PLUGIN/bin:$PATH"     # what the plugin's bin/ does for Claude
DIR="${1:?usage: walkthrough.sh <folder>}"
PORT=4310

say() { printf '\n\033[1m▸ %s\033[0m\n' "$*"; }
run() { # run <cwd> <command> — hook first, then the command if allowed
  local d="$1" c="$2" verdict
  verdict=$(jq -n --arg c "$c" --arg d "$d" '{cwd:$d, tool_input:{command:$c}}' | bash "$PLUGIN/scripts/guard.sh")
  if printf '%s' "$verdict" | grep -q '"deny"'; then
    echo "  \$ $c"; echo "  ✋ BLOCKED: $(printf '%s' "$verdict" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
    return 1
  fi
  echo "  \$ $c"; (cd "$d" && bash -c "$c" 2>&1 | sed 's/^/    /')
}

rm -rf "$DIR"; mkdir -p "$DIR/src" "$DIR/test"; DIR=$(cd "$DIR" && pwd -P); cd "$DIR" || exit 1
git init -q -b main
cat > package.json <<'EOF'
{ "name": "testbed", "private": true, "scripts": { "dev": "node server.js", "build": "node build.js", "test": "node --test" } }
EOF
cat > server.js <<'EOF'
const port = process.env.PORT || 3000;
require('http').createServer((q, r) => r.end(require('./src/greet')(' world '))).listen(port);
EOF
echo "require('./src/greet'); console.log('built')" > build.js
echo "module.exports = (name) => 'hello ' + name;" > src/greet.js
cat > test/greet.test.js <<'EOF'
const test = require('node:test'); const assert = require('assert'); const greet = require('../src/greet');
test('greets by name', () => assert.strictEqual(greet('a'), 'hello a'));
test('legacy shout mode', () => assert.strictEqual(greet('a').toUpperCase(), 'hello a'));
EOF
git add -A && git commit -qm "testbed: tiny server, build, tests"

say "/team setup — detected: dev 'npm run dev', build 'npm run build', test 'npm test'; port $PORT; approver Alex"
studio init --main main --dev "npm run dev" --build "npm run build" --test "npm test" --port $PORT --approver Alex
# (the orchestrator edits the board: its id, NOW, and the agreed team)
sed -i '' -e 's/^ORCHESTRATOR: .*/ORCHESTRATOR: Testbed orchestrator (local_walkthrough)/' \
  -e 's/^- (filled in by the orchestrator)/- A tiny Node server that says hello, a build script, and two tests./' .team/board.md
awk '/^\|---\|---\|---\|---\|$/{print; print "| core | `src/`, `server.js`, `build.js` | — | not started |"; print "| qa | `test/` | — | not started |"; next} {print}' .team/board.md > .team/b && mv .team/b .team/board.md
echo "  tests on main (to seed known failures):"; npm test 2>&1 | grep -E '^(not )?ok' | sed 's/^/    /'
echo "- legacy shout mode — fails on main since the first commit" >> .team/known-failures.md
studio gate
echo "  git sees .team? $(git status --porcelain | grep -c team) files (should be 0)"

say "/team add core — brief written from templates/owner-brief.md, then start_session (simulated: the app makes the worktree)"
sed -e 's/{{AREA}}/core/g' -e 's/{{PROJECT}}/testbed/g' -e 's/{{APPROVER}}/Alex/g' -e 's/{{MAIN}}/main/g' \
    -e "s/{{PORT}}/$PORT/g" -e "s#{{ROOT}}#$DIR#g" -e "s/{{OWNER_PORT}}/$((PORT+101))/g" \
    -e 's#{{OWNS}}#The greeting logic and server: `src/`, `server.js`, `build.js`.#' \
    -e 's#{{TASK}}#Alex: "names with spaces around them should be trimmed"#' \
    -e 's#{{PUSH_RULE}}#**Never push.** Pushing is blocked for owner sessions. The orchestrator merges your work.#' \
    -e "s#{{PUSH_STEP}}#Don't push. The orchestrator merges straight from your branch.#" \
    "$PLUGIN/skills/team/templates/owner-brief.md" > .team/briefs/core.md
echo "  brief: .team/briefs/core.md ($(wc -l < .team/briefs/core.md | tr -d ' ') lines)"
git worktree add -q .claude/worktrees/core -b team-core main
W="$DIR/.claude/worktrees/core"
sed -i '' 's/^| core | \(.*\) | — | not started |/| core | \1 | core (local_core) | working: trim names |/' .team/board.md
studio log orchestrator "started core owner: trim names"

say "core owner (in its worktree) — sync, failing test first, fix, gate, log"
echo "  role here: $(studio role "$W")"
run "$W" "git merge main"
cat >> "$W/test/greet.test.js" <<'EOF'
test('trims names', () => assert.strictEqual(greet('  sam '), 'hello sam'));
EOF
echo "  new test, before the fix:"; (cd "$W" && npm test 2>&1 | grep -E '^(not )?ok' | sed 's/^/    /')
echo "module.exports = (name) => 'hello ' + String(name).trim();" > "$W/src/greet.js"
echo "  after the fix:"; (cd "$W" && npm test 2>&1 | grep -E '^(not )?ok' | sed 's/^/    /')
run "$W" "git add -A && git commit -qm 'core: trim names (test first)'"
run "$W" "studio gate"
SHA=$(git -C "$W" rev-parse --short HEAD)
run "$W" "studio log core '$SHA ready: names are trimmed'"
echo "  owner tries things it must not do:"
run "$W" "git push origin team-core"
run "$W" "PORT=$PORT npm run dev"
run "$W" "npm run dev"
echo "  owner's final report: DONE $SHA: names with spaces around them are trimmed (test added)"

say "/team merge $SHA — Alex's words for this test: \"sure, merge it\""
run "$DIR" "git merge --no-ff $SHA -m 'Merge core $SHA: trim names'"
run "$DIR" "git merge --no-ff $SHA -m 'Merge core $SHA: names are trimmed (Alex: \"sure, merge it\")'"
run "$DIR" "studio gate"
run "$DIR" "studio dev restart"
echo "  localhost:$PORT says: $(curl -s localhost:$PORT)"
run "$DIR" "studio head"
sed -i '' 's/^| core | \(.*\) | core (local_core) | working: trim names |/| core | \1 | core (local_core) | idle: trimmed names merged |/' .team/board.md
studio log orchestrator "merged core $SHA: names are trimmed (Alex: \"sure, merge it\")"

say "/team status"
studio status

say "/team ship — without a go, the push is refused"
run "$DIR" "git push origin main"
run "$DIR" "git add .team/board.md"

say "Pull request mode — FLOW='pr' in .team/config: owners push their own branch only, the orchestrator never pushes"
sed -i '' "s/^FLOW=.*/FLOW='pr'/" .team/config
rm -rf "$DIR.origin.git"; git init -q --bare "$DIR.origin.git"; git remote add origin "$DIR.origin.git"
run "$W" "git push -q -u origin team-core"
echo "  (allowed: its own branch, now on the remote: $(git -C "$DIR.origin.git" branch --list team-core | tr -d ' '))"
run "$W" "git push origin HEAD:main"
run "$W" "git push --force origin team-core"
run "$DIR" "git push origin main"
run "$DIR" "gh pr merge 1 --admin --merge"
sed -i '' "s/^FLOW=.*/FLOW='direct'/" .team/config
git remote remove origin; rm -rf "$DIR.origin.git"

studio dev stop >/dev/null
say "Board after the walkthrough ($DIR/.team/board.md)"
cat .team/board.md
