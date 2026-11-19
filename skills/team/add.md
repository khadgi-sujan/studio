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

The model stays Opus (inherited). Don't pass `model`.

If the app refuses the start (for example on a turn another session started), propose it with `initiation: "own_initiative"` and the same brief, so the user can start it with one click.

**Terminal fallback (not built yet):** if `start_session` doesn't exist, you're in the terminal CLI. Stop and tell the user that Studio's `add` needs the desktop app for now. A later version will create the worktree with `git worktree add .claude/worktrees/<area> -b team-<area> <main>` and print the command to start `claude` there with the brief.

## 4. Record it
- Update the area's OWNERSHIP row: set session to `<name> (<session id>)` and status to `working: <task, a few words>`.
- Run `studio log orchestrator "started <area> owner: <task>"`.
- Tell the user in one line, linking the session as `[<title>](#<session id>)`.
