# /team status

Goal: one short picture for the user: what's merged, what's in flight, what's stale, what's waiting on them, and how big each session's context is.

## Gather (cheaply)
1. Run `studio status`. It gives HEAD, their server, recent merges, and per-owner branches (commits to merge, commits behind main, last commit, uncommitted edits, gate pass, context size).
2. Read the OWNERSHIP and WAITING ON sections of `.team/board.md`. Skip the event log unless you need it.
3. Run `list_sessions {"linked": true}` for each owner session's state (working / idle / waiting on the user).
4. Get context sizes. `get_usage "self"` for you. For owners, use the context column from `studio status`, which is recorded at the end of each turn. Use `get_usage <id>` only for owners that are working right now, since idle sessions report it as unavailable.

Don't message owners to ask how they're doing.

## Report: plain language, short
Group it like this, and skip empty groups:
- **Merged recently:** one line each.
- **In flight:** each working owner, with what it's doing and its context (for example "142k").
- **Ready to merge:** an owner branch with commits and a gate pass. Offer to merge.
- **Stale:** an owner branch 20+ commits behind main, or an idle owner whose last commit is 2+ days old. If it has no unmerged work, propose retiring it.
- **Waiting on you:** from the board, plus sessions waiting on their answer.
- **Sessions:** your own context, and anyone whose growth since start (the `+…k` in `studio status`) is over HANDOFF_AFTER (from config) or close to it. Flag yourself if you're over: then run `handoff`.

End with at most one question, if something needs their decision, like the next merge or a retirement.

## Retiring a quiet owner (only after the user says yes)
1. SendMessage the owner: "Please retire: write your handoff note and end with RETIRE." When it reports RETIRE, check that `.team/handoffs/<area>.md` exists.
2. Set its OWNERSHIP status to `retired (handoff: .team/handoffs/<area>.md)` and run `studio log`.
3. Offer to archive the session (`archive_session`), and only archive it on their yes. A later `/team add <area>` starts a fresh owner from the note.
