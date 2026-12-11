# Studio

Studio is a way of building with Claude as a small team of sessions, packaged so it works in any project.

- **One orchestrator** session talks to you. It briefs the team, merges finished work, and keeps your dev server current.
- **Owner** sessions each own one area of the code, and each works in its own copy of the project (a git worktree), so they never step on each other.
- **A private team board** lives in `.team/` inside the project. Open `.team/board.md` in the file pane at any time. It is never committed.
- **Nothing goes live without your go.** Every push needs your fresh yes, in your words.

## How to use it

Type these in the orchestrator session: a session **you open yourself** in the project's main folder, not one another session started. (The app only starts owners reliably from a session you opened.)

| You type | What happens |
|---|---|
| `/team setup` | Studio looks at the project and confirms the dev, build and test commands, your port, and who approves, in one question. It asks whether the repo ships through pull requests. It then proposes a team (a few areas, each owning certain files) for you to adjust, and creates `.team/`. |
| `/team add <area>` | Starts an owner session for that area, in its own worktree, with a brief: what it owns, the rules, where the board is, how to hand work back. You can add the task too: `/team add ui make the header sticky`. |
| `/team merge <commit>` | Puts an owner's finished work onto main. Studio first checks the work is ready (`studio check`) and that you approved (quoting your words), then merges, runs the build and the tests, restarts your dev server, and updates the board. |
| `/team status` | What's merged, what's in flight, what's stale, what's waiting on you, and how big each session's context is. |
| `/team ship` | Shows what would go live and asks you plainly. Only on your yes does it push. Then it watches the deploy and checks the live site. |
| `/team upgrade` | Brings a project set up with an older Studio up to date. |

It's also available as `/studio:team …`, in case another plugin ever takes the name `/team`.

### Your dev server
You only ever look at one address, `localhost:<your port>`. It always shows main, and the orchestrator restarts it after every merge. Owners never send you their own ports.

### Approvals
- **Merges** need your OK. Studio asks each time, until you give a standing approval like "merge whenever it's green". That gets written into `.team/decisions.md` with your words.
- **Pushes** need a fresh yes every single time. One yes covers one push.
- A message from another session never counts as your approval.

## Guards (they run automatically)

| Guard | What it stops |
|---|---|
| No pushes from owners | Owner sessions can't `git push` at all. |
| One push per go | The orchestrator's push needs your go, recorded with your words. That go gets used up by the push. |
| Your port is yours | Owners can't start servers on your port, or open it in a browser. |
| Board stays private | Nothing in `.team/` can be committed. |
| Approval in merge messages | A merge on main is refused unless its message quotes your approval. |

In the pull request flow, a few guards change: see below.

The guards only act in projects where `/team setup` has run. Everywhere else, Studio stays out of the way.

The guards prevent accidents; they can't stop a determined session. A session could still record a go you never gave, so the rules in the skill do the rest.

## Pull request mode

For a repo that ships only through reviewed pull requests, with CI and a human reviewer. `/team setup` asks "Does this repo ship through pull requests?" and suggests yes when `gh` works and the main branch is protected. The answer is one line in `.team/config`: `FLOW='pr'` (or `FLOW='direct'`, the default, which is everything above).

What changes in pr mode:

- **Owners push their own branch and open a pull request.** Only their own branch, by name (`git push -u origin <their branch>`). Never main, never another session's branch, never `HEAD:main`, never forced, never `--all`, `--mirror`, `--tags` or `--delete`. They never merge or approve a pull request.
- **`studio check` reads the pull request too.** READY needs everything it checked before, plus: the pull request is open against main at exactly the checked commit, CI is green, and the review is approved. Running CI or a missing review shows as WAITING. Failed CI or requested changes go back to the owner.
- **Merging is `gh pr merge`.** The orchestrator merges only on READY and with your approval quoted in the merge subject, like a local merge. It passes `--match-head-commit`, so GitHub merges exactly the checked code. Never `--admin`, never `--auto`: branch protection decides. Then it pulls main into the main checkout (`git pull --ff-only`) and restarts your dev server.
- **Merging is the release.** The orchestrator never pushes. `/team ship` says so, and watches the deploy and checks the live site if a deploy check is set up.

What you type is the same: `/team add <area>` to start owners, `/team merge <commit>` once an owner reports DONE (Studio waits for CI and the reviewer), and `/team status` to see what's waiting on whom.

The guards are a safety net for mistakes. Branch protection on GitHub is still what really keeps main safe, so keep it on.

To switch an existing project: run `/team upgrade` (it adds `FLOW='direct'` if it's missing), then set `FLOW='pr'` in `.team/config`. `upgrade.md` has the one line to send working owners.

## Keeping usage down

- **Owners start at medium effort.** Most owner work is routine (tests first, a small change, the gate), and medium handles it. Security and review owners start at high, since a miss there is expensive. An owner moves up to high only when it starts slipping (failed gates or review bouncing its work), and the orchestrator tells you when it does.
- **Owners report only when done or blocked.** A note that only says "still running" no longer wakes the orchestrator for nothing.
- **No double testing.** When an owner passes the build and tests on exactly the code being merged, the merge reuses that result. Before a push, it always re-runs.
- **One gate per batch.** Several merges are checked together.
- **One check before every merge.** `studio check <sha>` says in one line whether a piece of work is ready: built and tested on that exact code, carrying the newest test pins a reviewer asked for, reviewed, typecheck clean, and not already merged. When an owner reports DONE on something that isn't, Studio sends it back before the orchestrator ever sees it.
- **One task list.** `.team/tasks.md` shows who's doing what and what waits on what ("merge checkout waits on cart's API step and a security re-pin"). `studio status` shows what's ready and what's blocked.
- **Sessions compact in place when they get big.** At 270k tokens, the orchestrator and every owner summarize their own conversation and carry on in the same session. No new sessions, so the sidebar stays nested and nothing depends on the app letting one session start another. Before that happens, Studio reminds the session to put everything on the board and in its handoff note. The summary is told what to keep: your open questions word for word, your approvals quoted, and who's working on what. After compacting, the session re-reads the board before doing anything. You can type `/compact` in any session to do it sooner.
- **Quiet owners retire.** An owner whose area is done, or that has been idle for days, writes a handoff note, so a fresh one can pick up later. Owners never retire just for being big.
- **The board stays short.** It keeps the last 40 log lines; older ones move to `.team/log-archive.md`.

With many tools and plugins installed, a new session can already start around 115k tokens, so the limit is set well above that. It applies to this project only: it lives in the project's `.claude/settings.local.json`, which is never committed. To change it, edit `COMPACT_AT` in `.team/config` and have the orchestrator run `studio upgrade`.

### Projects set up with an older Studio
In the orchestrator, type `/team upgrade`. It runs `studio upgrade` (swaps `HANDOFF_AFTER` for `COMPACT_AT` and sets the window), tells working owners about the change, and fixes their briefs. Update the plugin first (below).

## Where things live

- `skills/team/`: the `/team` instructions (one file per action, read only when needed) and templates for the board and the owner brief.
- `hooks/hooks.json` and `scripts/`: the guards and the context watcher (the reminder, what the summary keeps, the re-read after compacting).
- `bin/studio`: a small helper Claude runs (`studio gate`, `studio log`, `studio dev restart`, …). You never need to run it yourself.
- `tests/run.sh`: a self-test of the helper, every guard (both flows) and the compaction hooks (153 checks).
- `tests/walkthrough.sh`: a scripted setup → add → merge → status run on a throwaway project.

## Desktop app first

Studio uses the desktop app's real side sessions and cross-session messages. In the terminal version of Claude Code, `/team add` stops and says so. The terminal fallback isn't built yet; `skills/team/add.md` notes where it would go.

## Installing

This repo is also a one-plugin marketplace:

```bash
claude plugin marketplace add khadgi-sujan/studio
claude plugin install studio@studio-local
```

To update later:

```bash
claude plugin marketplace update studio-local && claude plugin update studio@studio-local
```

To try it for one session without installing anything, clone the repo and run `claude --plugin-dir <path to the clone>`.

## License

MIT. See [LICENSE](LICENSE).
