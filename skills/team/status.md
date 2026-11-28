# /team status

Goal: one short picture for the user: what's merged, what's in flight, what's stale, what's waiting on them, and how big each session's context is.

## Gather (cheaply)
1. Run `studio status`. It gives HEAD, their server, recent merges, per-owner branches (commits to merge, commits behind main, last commit, uncommitted edits, gate pass, context size), and the task list: what's ready to merge, ready to start, in progress, in review, and blocked by what.
2. Read the OWNERSHIP and WAITING ON sections of `.team/board.md`. Skip the event log unless you need it.
3. Run `list_sessions {"linked": true}` for each owner session's state (working / idle / waiting on the user).
4. Get context sizes. `get_usage "self"` for you. For owners, use the context column from `studio status`, which is recorded at the end of each turn. Use `get_usage <id>` only for owners that are working right now, since idle sessions report it as unavailable.

Don't message owners to ask how they're doing.

## Report: plain language, short
Group it like this, and skip empty groups:
- **Merged recently:** one line each.
- **In flight:** each working owner, with what it's doing and its context (for example "142k").
- **Ready to merge:** tasks marked "ready to merge" (run `studio check <sha>` to be sure), or an owner branch with commits and a gate pass. Offer to merge.
- **Blocked:** tasks waiting on another task or a review, with what they wait on, in a few words.
- **Stale:** an owner branch 20+ commits behind main, or an idle owner whose last commit is 2+ days old. If it has no unmerged work, propose retiring it.
- **Waiting on you:** from the board, plus sessions waiting on their answer.
- **Sessions:** your own context, and anyone close to `COMPACT_AT` (`studio status` shows the window, and how often each session has compacted). That's information, not a to-do: sessions compact in place. If `studio status` says compaction isn't set up, run `upgrade`.

End with at most one question, if something needs their decision, like the next merge or a retirement.

## Retiring a quiet owner (only after the user says yes)
Retiring is for an owner whose area is done or that has sat idle for days, never for a big context.

1. SendMessage the owner: "Please retire: write your handoff note and end with RETIRE." When it reports RETIRE, check that `.team/handoffs/<area>.md` exists.
2. Set its OWNERSHIP status to `retired (handoff: .team/handoffs/<area>.md)` and run `studio log`.
3. Offer to archive the session (`archive_session`), and only archive it on their yes. A later `/team add <area>` starts a fresh owner from the note.
