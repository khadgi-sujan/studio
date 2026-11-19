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
| `/team setup` | Studio looks at the project and confirms the dev, build and test commands, your port, and who approves, in one question. It then proposes a team (a few areas, each owning certain files) for you to adjust, and creates `.team/`. |
| `/team add <area>` | Starts an owner session for that area, in its own worktree, with a brief: what it owns, the rules, where the board is, how to hand work back. You can add the task too: `/team add ui make the header sticky`. |
| `/team merge <commit>` | Puts an owner's finished work onto main. Studio checks you approved (quoting your words), merges, runs the build and the tests, restarts your dev server, and updates the board. |
| `/team status` | What's merged, what's in flight, what's stale, what's waiting on you, and how big each session's context is. |
| `/team ship` | Shows what would go live and asks you plainly. Only on your yes does it push. Then it watches the deploy and checks the live site. |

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

The guards only act in projects where `/team setup` has run. Everywhere else, Studio stays out of the way.

The guards prevent accidents; they can't stop a determined session. A session could still record a go you never gave, so the rules in the skill do the rest.

## Keeping usage down (everything stays on Opus)

- **Owners report only when done or blocked.** A note that only says "still running" no longer wakes the orchestrator for nothing.
- **No double testing.** When an owner passes the build and tests on exactly the code being merged, the merge reuses that result. Before a push, it always re-runs.
- **One gate per batch.** Several merges are checked together.
- **Fresh orchestrator when it gets big.** When the orchestrator's context has grown 150k tokens past where it started, Studio nudges it to write a handoff note and start a fresh orchestrator. The board is the memory. (On one real project, the orchestrator reached 516k.)
- **Quiet owners retire.** An idle owner writes a handoff note, so a fresh one can pick up later.
- **The board stays short.** It keeps the last 40 log lines; older ones move to `.team/log-archive.md`. (One real project's board grew to 740 KB, and every session re-read it before every task.)

Studio counts growth, not total size. On a typical setup, a brand-new session already starts at around 100–150k tokens because of all the tools and plugins, and that part never goes away. You can change the limit (`HANDOFF_AFTER`) and anything else in `.team/config`.

## Where things live

- `skills/team/`: the `/team` instructions (one file per action, read only when needed) and templates for the board and the owner brief.
- `hooks/hooks.json` and `scripts/`: the guards and the context watcher.
- `bin/studio`: a small helper Claude runs (`studio gate`, `studio log`, `studio dev restart`, …). You never need to run it yourself.
- `tests/run.sh`: a self-test of the helper and every guard (48 checks).
- `tests/walkthrough.sh`: a scripted setup → add → merge → status run on a throwaway project.

## Desktop app first

Studio uses the desktop app's real side sessions and cross-session messages. In the terminal version of Claude Code, `/team add` stops and says so. The terminal fallback isn't built yet; `skills/team/add.md` notes where it would go.

## Installing (only with the user's OK)

This folder is also a one-plugin marketplace:

```bash
claude plugin marketplace add ~/Projects/studio
claude plugin install studio@studio-local
```

To try it for one session without installing anything: `claude --plugin-dir ~/Projects/studio`.
