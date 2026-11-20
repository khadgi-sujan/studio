# /team upgrade (a `.team/` made by an older Studio)

Use this in a project set up before Studio 0.2.0 (its `.team/config` has `HANDOFF_AFTER`, not `COMPACT_AT`). Older versions sent big sessions to a new session; now they compact in place. Run it from the orchestrator in the main checkout.

1. Run `studio upgrade`. It:
   - swaps `HANDOFF_AFTER` in `.team/config` for `COMPACT_AT=270000`;
   - writes `CLAUDE_CODE_AUTO_COMPACT_WINDOW` into the main checkout's `.claude/settings.local.json` (this project only, kept out of git; other settings in that file stay);
   - logs it on the board.

   It's safe to run again. Run it again after changing `COMPACT_AT` too.
2. Running sessions pick up the new window as soon as the settings file is saved. The compaction hooks come with the plugin itself. A session started before the plugin update may still show the old "hand off" reminder: ignore it.
3. Owners' briefs in `.team/briefs/` still say "retire when big". Send each **working** owner this one line (SendMessage, its session id from the board):
   > Studio update: when your context gets big, don't retire. Your session compacts in place. Keep your handoff note current with `studio note <area> <<'EOF' … EOF`. After a compaction, re-read the board, decisions, your brief and your note. Only RETIRE when I ask.

   Then update the "Retiring" part of each brief in `.team/briefs/` to match `templates/owner-brief.md`.
4. If several orchestrator notes exist (`.team/handoffs/orchestrator-*.md`), fold what still matters into `.team/handoffs/orchestrator.md`. That's the one note from now on.
5. Tell the user in one or two plain lines: sessions now summarize themselves and carry on at 270k instead of starting new ones. They can type `/compact` in any session to do it sooner.
