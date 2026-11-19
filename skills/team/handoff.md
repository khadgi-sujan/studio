# /team handoff (the orchestrator's context has grown big)

Why: every time an owner finishes a turn, the app wakes the orchestrator, and each wake-up re-reads its whole context. On one real project, one orchestrator grew to 516k tokens, and that alone was most of the weekly limit. A fresh orchestrator with the board as its memory is far cheaper.

## Steps
1. Finish or park the current step. Don't hand off in the middle of a merge.
2. Write `.team/handoffs/orchestrator-<YYYY-MM-DD-HHMM>.md`, under 60 lines:
   - what's in flight, per owner (session id, task, last known state);
   - what's waiting on the user, with their exact open questions;
   - approvals they gave in this conversation that still apply, quoted (anything lasting belongs in `decisions.md`);
   - gotchas you learned this session.
3. Make sure `.team/board.md` is current (HEAD, NOW, OWNERSHIP, WAITING ON).
4. Start the new orchestrator. Write a bold title line and one sentence, then call `start_session`:
   - `initiation`: `"user_asked"` (Studio's design calls for this handoff)
   - `context`: `"fresh"`
   - `use_worktree`: `false`, so it shares the main checkout
   - `name`: `orchestrator`
   - `title`: `<Project> orchestrator`
   - `prompt`: "You are the Studio orchestrator for <project> at <ROOT>, taking over from a previous orchestrator session. Read `.team/board.md`, `.team/decisions.md` and `.team/handoffs/orchestrator-<stamp>.md`. Then set the board's `ORCHESTRATOR:` line to your own session id (`get_session "self"`), send each working owner one line saying you're now the orchestrator (with your session id), and run `/team status` for the user."
   - `background`: a 3-sentence project summary.

   If the start is refused, propose it with `own_initiative` and tell the user to click it.
5. Once it's running, detach each owner you started (`detach_session <id>`). That way their turn-end notes stop waking this big session, and they report to the new orchestrator by SendMessage, as their brief says.
6. Run `studio log orchestrator "handed off to <new session> (context <N>k)"`.
7. Tell the user in one line: talk to [<title>](#<id>) from now on. This session can be archived whenever they like, but only archive it on their yes.

After the handoff, if anything wakes this old session, reply in one line that the new orchestrator handles it, and do nothing else.
