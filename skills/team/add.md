# /team add <area>

Goal: a new owner session in its own worktree, briefed with what it owns, the rules, where the board is, and how to hand work back.

## 1. Settle the area
- `studio root` gives ROOT. Read `ROOT/.team/config` and the OWNERSHIP table in `ROOT/.team/board.md`.
- **Known area** (it's in the table, `not started` or retired): reuse its purpose and paths. If `.team/handoffs/<area>.md` exists, the new owner starts from it.
- **New area:** propose a one-line purpose and the paths it owns. The paths must not overlap another owner's. Ask the user one question: "Add <area> owning <paths>?" Then add the row.
- **First task:** take it from the user's words. If they gave none, use "read the board and the code you own, then wait". Quote their words in the brief.

## 2. Write the brief
Fill in `templates/owner-brief.md` from this skill's base directory, replacing each `{{…}}`:
- `AREA` is the area name.
- `PROJECT` is the PROJECT value from config.
- `APPROVER` is the APPROVER value from config.
- `MAIN` is MAIN_BRANCH from config.
- `PORT` is DEV_PORT from config.
- `ROOT` is the absolute path of the main checkout.
- `OWNS` is the purpose plus a bullet list of paths/topics.
- `OWNER_PORT` is DEV_PORT + 100 + the area's row number in OWNERSHIP, so each owner gets its own port.
- `TASK` is the first task, with the user's words quoted. If a handoff note exists, add "Start by reading `ROOT/.team/handoffs/<area>.md`."
- `PUSH_RULE` and `PUSH_STEP` depend on FLOW in config:
  - **direct** (or no FLOW):
    - `PUSH_RULE`: `**Never push.** Pushing is blocked for owner sessions. The orchestrator merges your work.`
    - `PUSH_STEP`: `Don't push. The orchestrator merges straight from your branch.`
  - **pr**:
    - `PUSH_RULE`: `**Push your branch, never {{MAIN}}.** This repo ships through pull requests. Push your own branch by name (no go needed) and open its pull request. Never push {{MAIN}}. Force only with \`--force-with-lease\`, and only on your own branch. Never merge or approve a pull request: a lead merges it once CI is green and the reviewer approves.`
    - `PUSH_STEP`: `Push your branch and open its pull request: \`git push -u origin <your branch>\` (\`git branch --show-current\` names it), then \`gh pr create --base {{MAIN}} --head <your branch> --fill\` the first time. Later pushes update the same pull request. Put its link in your DONE report. If the reviewer asks for changes, the orchestrator forwards them: fix, push, and report DONE again. CI on the pull request is the gate.`

If `ROOT/.team/brief-extra.md` exists, add its text at the end of the brief under a `## Project rules` heading. It's where the user keeps rules for this project that every owner needs.

Save the filled brief to `ROOT/.team/briefs/<area>.md`.

## 3. Start the session (desktop app)
Before the call, write a bold title line and one sentence. Then call `start_session`:
- `initiation`: `"user_asked"`, because the user asked for this owner
- `context`: `"fresh"`
- `use_worktree`: `true`
- `source_branch`: MAIN_BRANCH
- `branch_name`: `team-<area>`
- `name`: `<area>`
- `title`: `<Area> owner`
- `prompt`: the full brief text
- `background`: two or three sentences on what the project is and that this is one owner in a Studio team. Don't paste the whole board, since the owner reads it itself.

The model is inherited from the orchestrator. Don't pass `model`.

**Set its effort level.** Once the check below shows the owner running, call `set_session_effort` (load it with ToolSearch `select:mcp__ccd_session_mgmt__set_session_effort` if it's deferred) with its session id:
- `medium` for a building owner (most areas).
- `high` for a security or review owner, where a miss is expensive.

Owners start at medium and move to high only when they slip (see "Keeping usage down" in SKILL.md). If the user has set another level for this project in `.team/decisions.md`, use theirs.

**Make sure it really started.** A "Started session" reply isn't proof: in testing, the app once accepted a start and then never made the worktree. Right after the call:
- `git worktree list` must show a new worktree on a `team-<area>` branch (the app adds its own prefix/suffix to the name), and
- `get_session <id>` must show it running (or its first turn done), with its `cwd` in that worktree.

Check with this loop (plain `sleep` on its own is blocked, but a loop is fine):
```bash
for i in $(seq 1 18); do git worktree list | grep -q 'team-<area>' && break; sleep 5; done; git worktree list
```
(`get_session` may need loading first: ToolSearch `select:mcp__ccd_session_mgmt__get_session`.)

If either check fails, don't record the owner as working. Tell the user in one plain line that the app didn't start the owner, and ask if you should try again. Don't retry on your own. In testing, this happened every time the orchestrator had itself been started by another session, in a folder never opened as a project in the app. The fix is for the user to open the project folder as their own session in the app and run `/team` there.

**If the app refuses the start.** It only lets a session start other sessions on the user's own turn, not on a turn woken by another session. In that case, propose it with `initiation: "own_initiative"` and the same brief. Tell the user one click on the card starts it, and record the owner as `proposed`, not `working`.

**Terminal fallback (not built yet):** if `start_session` doesn't exist, you're in the terminal CLI. Stop and tell the user that Studio's `add` needs the desktop app for now. A later version will create the worktree with `git worktree add .claude/worktrees/<area> -b team-<area> <main>` and print the command to start `claude` there with the brief.

## 4. Record it (only once the checks above pass)
- Update the area's OWNERSHIP row: set session to `<name> (<session id>)` and status to `working: <task, a few words>`.
- Run `studio log orchestrator "started <area> owner: <task>"`.
- Add its first task to the list: `studio task add <id> "<task>" --owner <area>` (with `--waits` if it can't land without another task or a review).
- Tell the user in one line, linking the session as `[<title>](#<session id>)`.
