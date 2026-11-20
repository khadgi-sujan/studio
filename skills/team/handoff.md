# /team handoff: compacting in place, and the manual fallback

## Normally: the session compacts in place
Long-lived sessions (you and the owners) don't hand off to a new session when they get big. They **compact**: Claude Code summarizes the conversation and the same session carries on. Studio sets this up:
- **When.** `.team/config` has `COMPACT_AT` (default 270000 tokens; sessions start around 115k). `studio init` / `studio upgrade` write it into the main checkout's `.claude/settings.local.json` as `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, for this project only. Owners in desktop-app worktrees read it from the main checkout.
- **A reminder first.** About 40k before that, Studio reminds the session once to put everything on disk.
- **What the summary keeps.** A PreCompact hook tells the summary to keep your role, the owners in flight with session ids, every open question to the user word for word, their approvals quoted, and to re-read the board afterwards.
- **After.** A hook tells the compacted session to re-read `.team/board.md`, `.team/decisions.md` and its handoff note (and brief, for owners) before acting. The summary is also saved in `.team/context/<branch>-summary.md`.

You can't run `/compact` yourself. The user can type `/compact` (optionally with focus text) whenever they like, for example before a long break.

The board is the memory, so the summary can lose detail safely. That only works if nothing lives only in the conversation. **Keep `.team/handoffs/orchestrator.md` current**, under 60 lines, updating it whenever one of these changes (and when the reminder comes):
- what's in flight, per owner (session id, task, last known state);
- what's waiting on the user, with their exact open questions;
- approvals they gave in this conversation that still apply, quoted (anything lasting belongs in `decisions.md`);
- gotchas you learned.

Keep `.team/board.md` current too (HEAD, NOW, OWNERSHIP, WAITING ON).

## Manual fallback: move to a new orchestrator session
Only when the user asks for it, or this session is broken (it keeps failing, or a compaction lost things the board can't restore). Not for size.

Moving has costs. Owners you started stop being nested under you in the sidebar. The app also refuses `start_session` over Remote Control and on turns woken by another session. So do this on one of the user's own turns.

1. Finish or park the current step. Don't move in the middle of a merge.
2. Bring `.team/handoffs/orchestrator.md` and the board up to date (above).
3. Start the new orchestrator. Write a bold title line and one sentence, then call `start_session`:
   - `initiation`: `"user_asked"` (only on the user's own turn, after they asked)
   - `context`: `"fresh"`
   - `use_worktree`: `false`, so it shares the main checkout
   - `name`: `orchestrator`
   - `title`: `<Project> orchestrator`
   - `prompt`: "You are the Studio orchestrator for <project> at <ROOT>, taking over from a previous orchestrator session. Read `.team/board.md`, `.team/decisions.md` and `.team/handoffs/orchestrator.md`. Then set the board's `ORCHESTRATOR:` line to your own session id (`get_session "self"`), send each working owner one line saying you're now the orchestrator (with your session id), and run `/team status` for the user."
   - `background`: a 3-sentence project summary.

   If the start is refused, propose it with `own_initiative` and tell the user to click it. Don't detach anyone until it's running.
4. Once it's running, detach each owner you started (`detach_session <id>`). Their turn-end notes then stop waking this session, and they report to the new orchestrator by SendMessage, as their brief says.
5. Run `studio log orchestrator "moved to <new session>: <reason>"`.
6. Tell the user in one line: talk to [<title>](#<id>) from now on. This session can be archived whenever they like, but only on their yes.

After the move, if anything wakes this old session, reply in one line that the new orchestrator handles it, and do nothing else.
