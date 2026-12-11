# /team upgrade (a `.team/` made by an older Studio)

Use this in a project set up before Studio 0.3.0: its `.team/config` has `HANDOFF_AFTER` (not `COMPACT_AT`), or `.team/tasks.md` is missing, or the config has no `FLOW` (before 0.4.0). Run it from the orchestrator in the main checkout. It's safe to run again, and it skips what's already done.

1. Run `studio upgrade`. It:
   - adds the task list, `.team/tasks.md`, and a short TASKS section on the board that points to it (nothing else on the board changes);
   - swaps `HANDOFF_AFTER` in `.team/config` for `COMPACT_AT=270000`;
   - adds `FLOW='direct'` to `.team/config` if it's missing (merge locally, push on a go: same as before);
   - removes Studio's window again if `COMPACT_AT=off`;
   - writes `CLAUDE_CODE_AUTO_COMPACT_WINDOW` into the main checkout's `.claude/settings.local.json` (this project only, kept out of git; other settings in that file stay);
   - logs it on the board.

   It's safe to run again. Run it again after changing `COMPACT_AT` too.
2. Running sessions pick up the new window as soon as the settings file is saved. The compaction hooks come with the plugin itself. A session started before the plugin update may still show the old "hand off" reminder: ignore it.
3. **Task list.** Fill `.team/tasks.md` from the board, a few commands, not by hand: one `studio task add <id> "<title>" --owner <session> --waits "<task>, security"` per piece of work in flight or queued, then `studio task start` / `studio task ready <id> <sha>` to match where each stands. Then send each **working** owner this one line:
   > Studio update: there's a task list (`.team/tasks.md`). Use `studio task start <id>` when you start, and before every DONE: `studio task ready <id>`, then `studio check`, fixing every FIX line. Reviewers: record verdicts with `studio review <kind> pass|fail <sha> [--task <id>] [--pins <branch>] "<note>"`.

   Then add the same to each brief in `.team/briefs/` (see "The board", "Handing work back" and "If you review others' work" in `templates/owner-brief.md`).
4. **Only if the config had `HANDOFF_AFTER`:** owners' briefs in `.team/briefs/` still say "retire when big". Send each **working** owner this one line (SendMessage, its session id from the board):
   > Studio update: when your context gets big, don't retire. Your session compacts in place. Keep your handoff note current with `studio note <area> <<'EOF' … EOF`. After a compaction, re-read the board, decisions, your brief and your note. Only RETIRE when I ask.

   Then update the "Retiring" part of each brief in `.team/briefs/` to match `templates/owner-brief.md`.
5. If several orchestrator notes exist (`.team/handoffs/orchestrator-*.md`), fold what still matters into `.team/handoffs/orchestrator.md`. That's the one note from now on.
6. **Only if the user wants the pull request flow** (Studio 0.4.0): set `FLOW='pr'` in `.team/config`, then run `studio lead add` in this session (roles now come from `.team/leads`, so until then every session counts as an owner). The settings `LOCAL_GATE`, `MANAGE_DEV`, `DEV_HOSTS` and `APPROVAL` default by flow; add them to the config only to change them (see `setup.md`). Then send each **working** owner this one line:
   > Studio update: this repo now ships through pull requests. Push your own branch by name (`git push -u origin <your branch>`), open its pull request (`gh pr create --base <main> --fill`), and put the link in your DONE report. Never push main, force only with --force-with-lease on your own branch, never merge or approve a pull request.

   Then update rule 3 and "Handing work back" in each brief in `.team/briefs/` to the pr text in `add.md` (`PUSH_RULE`, `PUSH_STEP`).
7. Tell the user in one or two plain lines what changed: there's now one task list showing what waits on what, and every merge gets one automatic check first. (If compaction was new too: sessions now summarize themselves and carry on at 270k; they can type `/compact` in any session to do it sooner.)
