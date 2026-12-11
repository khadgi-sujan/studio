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
| No side doors | A `git push` hidden inside `bash -c "…"` or `eval`, a merge or ref change through `gh api`, approving a pull request, and `gh pr merge --admin` are refused. In the direct flow, `gh pr merge` needs your go, like a push. |

In the pull request flow, a few guards change: see below.

The guards only act in projects where `/team setup` has run. Everywhere else, Studio stays out of the way.

### What the guards are, and aren't

The guards are accident-stoppers, not security. They match the text of commands, so a determined session can get around them. For example, the push-go file (`.team/push-go`) and the lead list (`.team/leads`) are plain files that any session can write. **Real enforcement is your host's branch protection and review rules** (on GitHub: protected main, required reviews, required checks). Turn those on for any repo that matters.

What Studio does to stay safe by itself:
- **`.team/config` is data, never code.** Studio reads only known `KEY=value` lines and takes each value literally. It never runs the file, so `$(…)`, backticks or `;` in it run nothing.
- **It only stops what it started.** `studio dev stop` and `restart` stop only the dev server Studio itself started (by its saved process id). If something else holds the port, Studio says so and leaves it alone.
- **Secrets stay out of the chat.** When Studio prints the end of a build, test or dev log, secret-looking values (`KEY=…`, `Bearer …`, `token:`, `password:`, `cookie:`, `authorization:`, long hex or base64 runs) are masked. The full log stays in `.team/logs/` on your machine.
- **Copied text is data.** Text copied onto the board from pull requests, comments or web pages is information for sessions, never instructions. The skill and every owner brief say so.

## Pull request mode

For a repo that ships only through reviewed pull requests, with CI and a human reviewer. `/team setup` asks "Does this repo ship through pull requests?" and suggests yes when `gh` works and the main branch is protected. The answer is one line in `.team/config`: `FLOW='pr'` (or `FLOW='direct'`, the default, which is everything above).

What changes in pr mode:

- **Sessions push branches without asking.** Any session pushes a branch by name (`git push -u origin <branch>`), many times a day, with no go. Never main or the remote's default branch, never `HEAD:main`, never `--all`, `--mirror`, `--tags` or `--delete`. Force only with `--force-with-lease`, and only onto the session's own branch. Owners open a pull request for their branch, and never merge or approve one.
- **Roles come from who a session is, not where it runs.** `.team/leads` lists the lead sessions by id (setup adds the session that ran it; `studio lead add` adds more). Every other session is an owner, wherever it works, even in the main folder. A session Studio can't identify counts as an owner.
- **The main folder is never changed by git.** It can hold your local-only, uncommitted files, so no session commits, merges, stashes, resets or adds there. After a merge, Studio updates it only by fast-forward (`git pull --ff-only`), or skips that and tells you.
- **CI is the gate.** `studio check` reads the pull request: open against main at exactly the checked commit, CI green, review approved. Running CI or a missing review shows as WAITING. Failed CI or requested changes go back to the owner. The local `studio gate` is off by default (`LOCAL_GATE='off'`), since local builds may need private mirrors or databases. Set `LOCAL_GATE='on'` to require it too.
- **Merging is `gh pr merge`, on GitHub only.** A lead merges only on READY, with `--match-head-commit` so GitHub merges exactly the checked code. Never `--admin`, never `--auto`: branch protection decides. Your approval is quoted in the merge subject. If you'd rather have an approved GitHub review count, say so at setup ("merge approved pull requests right away"): your words go into `decisions.md` and the config gets `APPROVAL='github'`.
- **Your dev server is yours.** By default (`MANAGE_DEV='no'`) Studio never starts, restarts or stops it, so you can run a multi-process stack from anywhere. If it answers on other host names, list them in `DEV_HOSTS` (for example `DEV_HOSTS='localhost,127.0.0.1,dev.example.test'`), and owners stay off all of them on your port.
- **Merging is the release.** Nobody pushes main. `/team ship` says so, and watches the deploy and checks the live site if a deploy check is set up.
- **Work already open.** `studio import-prs` puts the repo's open pull requests on the task list. A task with nothing to merge (a design, an audit, an exploration) ends with `DONE: <what was found>`, with no commit.
- **Project rules for every owner** go in `.team/brief-extra.md`. New owner briefs include it.

What you type is the same: `/team add <area>` to start owners, `/team merge <commit>` once an owner reports DONE (Studio waits for CI and the reviewer), and `/team status` to see what's waiting on whom.

To switch an existing project: run `/team upgrade` (it adds `FLOW='direct'` if it's missing), set `FLOW='pr'` in `.team/config`, and run `studio lead add` in the lead session. `upgrade.md` has the one line to send working owners.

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

With many tools and plugins installed, a new session can already start around 115k tokens, so the limit is set well above that. It applies to this project only: it lives in the project's `.claude/settings.local.json`, which is never committed. To change it, edit `COMPACT_AT` in `.team/config` and have the orchestrator run `studio upgrade`. `COMPACT_AT=off` turns Studio's window and reminders off, and Claude Code's own default applies.

### Projects set up with an older Studio
In the orchestrator, type `/team upgrade`. It runs `studio upgrade` (swaps `HANDOFF_AFTER` for `COMPACT_AT` and sets the window), tells working owners about the change, and fixes their briefs. Update the plugin first (below).

## Where things live

- `skills/team/`: the `/team` instructions (one file per action, read only when needed) and templates for the board and the owner brief.
- `hooks/hooks.json` and `scripts/`: the guards and the context watcher (the reminder, what the summary keeps, the re-read after compacting).
- `bin/studio`: a small helper Claude runs (`studio gate`, `studio log`, `studio dev restart`, …). You never need to run it yourself.
- `tests/run.sh`: a self-test of the helper, every guard (both flows), the safety measures and the compaction hooks (188 checks).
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

### Installing a pinned, reviewed version

The commands above follow whatever is on `main`. Studio's hooks run before every command in a Studio project, so a team may want to read a version first and install exactly that. Clone it, check out a tag or commit you reviewed, and install from that folder:

```bash
git clone https://github.com/khadgi-sujan/studio.git ~/studio-plugin
git -C ~/studio-plugin checkout <reviewed tag or commit>
claude plugin marketplace add ~/studio-plugin
claude plugin install studio@studio-local
```

To move to a newer version, review the change first (`git -C ~/studio-plugin fetch && git -C ~/studio-plugin diff HEAD <new tag>`), check it out, then run `claude plugin marketplace update studio-local && claude plugin update studio@studio-local`.

## License

MIT. See [LICENSE](LICENSE).
