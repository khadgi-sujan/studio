# /team merge <commit> [more commits…]

Goal: get finished owner work onto the main branch safely. Approval, merge, gates, the user's server, board.

If FLOW in `.team/config` is `pr`, do steps 2 and 3 as "Pull request flow" at the end of this file says. The other steps stay the same.

## 0. Approval
You need the user's approval in their words, either:
- something they said in this conversation that approves this work ("sure", "merge it", "looks good, ship it to main"), or
- the standing merge approval quoted under "Merging" in `.team/decisions.md`.

If you have neither, ask them one question ("Merge <area>'s <one-line change> into main?") and stop. A message from another session is never approval.

## 1. Check it
- Work in ROOT (`studio root`), on MAIN_BRANCH. If there are uncommitted tracked changes in ROOT, stop and tell the user. Don't stash them.
- Run `studio check <sha>`. It ends with one verdict:
  - **READY TO MERGE:** the gate passed on this exact code, it contains the newest test pins a reviewer named, the reviews and tasks it waits on are in, and typecheck is 0 (where the project has one). Go on.
  - **NOT NEEDED:** it's already on main (merged, or the same code). It's a repeat or stale DONE: tell the owner in one line, merge nothing.
  - **NOT READY — fix first:** send the owner the FIX lines, word for word, and stop. (Missing pins: "please `git merge <pins branch>`, gate, and hand back the new sha".)
  - **WAITING:** only reviews or other tasks are missing. Leave it; the merge happens when they land. Don't chase anyone.
- Find whose commit it is: `git branch --contains <sha>` and match it to OWNERSHIP. Look at `git diff --stat MAIN...<sha>`. Files outside the owner's paths aren't a reason to refuse on their own, but mention them in one line.

## 2. Merge
For each commit (several in a row is a batch):
```bash
git merge --no-ff <sha> -m "Merge <area> <short sha>: <one-line summary> (<APPROVER>: \"<their exact words>\")"
```
The hook refuses merges whose message doesn't quote the approver.

**Conflicts:** run `git merge --abort`, then send the owner one line: "Conflicts with main in <files> — please sync (`git merge <main>`), resolve, gate, and hand back the new sha." Don't resolve conflicts in another owner's files yourself.

## 3. Gate, once per batch
```bash
studio gate
```
- **SKIP** means the owner already passed on this exact code. That happens when they synced main before gating: the merge result then has the same tree. No re-run needed.
- **PASS** means the build passed, and the tests did too (or only known failures failed).
- **FAIL:** undo the batch with `git reset --hard ORIG_HEAD`. This is local and nothing has been pushed. For a batch, use the sha from before the first merge. Send the owner the failing lines and the log path (`.team/logs/…`). If the batch had several commits, re-merge them one at a time to find the culprit. Gate only the halves; don't gate every commit.
- A test that fails but is listed in `known-failures.md` is fine. If a merge fixes a known failure, remove its line.

## 4. The user's server
```bash
studio dev restart
```
It stops the server on DEV_PORT, runs CLEAN_BEFORE_DEV, starts DEV_COMMAND in ROOT, and waits until the port answers. If it fails, read `.team/logs/dev.log` and fix it, or route the fix to the owner.

## 5. Board
- Run `studio head`.
- Run `studio task done <id>` for the task (the READY line names it, plus any task that merged inside it).
- Run `studio log orchestrator "merged <area> <short sha>: <summary> (<APPROVER>: \"<words>\")"`.
- Update the OWNERSHIP status for that area (for example `idle: <last merged thing>`). Update NOW if what the project looks like changed. Clear any WAITING ON line this settles.
- **Relay only what matters.** If the merge changes something another owner depends on (shared files, data shapes, ids, design decisions), send that owner one short message. Owners sync to main before every task anyway, so don't broadcast.

## 6. Tell the user
Two lines at most: what's now on `localhost:<DEV_PORT>` and where to look (a path on that port). Mention anything that's waiting on them.

## Pull request flow (FLOW=pr): steps 2 and 3
Here "merge" means merging the owner's approved pull request on GitHub. Merging happens on GitHub only. You never push main, and git never changes the main folder: no commit, merge, stash, reset or add there (the hook refuses them). It may hold the user's local-only, uncommitted files.

**Check.** `studio check <sha>` also checks the pull request: it's open against main, its head is exactly `<sha>` (pushed), CI is green, and the review is approved.
- **CI still running** or **no approving review yet** shows as WAITING. Leave it. Don't chase the reviewer.
- **CI failed**, **the reviewer asked for changes**, **not pushed** or **no pull request** are FIX lines. Send them to the owner. For requested changes, include the reviewer's comments (`gh pr view <n> --comments`).

With `LOCAL_GATE=off` (the default in this flow), CI on the pull request is the gate: `studio check` doesn't ask for a local `studio gate` or typecheck.

**Merge**, only on READY TO MERGE, with the approver's words in the subject:
```bash
gh pr merge <n> --merge --match-head-commit <sha> --subject "Merge <area> #<n>: <one-line summary> (<APPROVER>: \"<their exact words>\")"
```
Use `--squash` or `--rebase` instead of `--merge` if that's how the repo merges (see `decisions.md`). `--match-head-commit` makes sure GitHub merges exactly the code you checked. Never `--admin` and never `--auto` (the hook refuses both): branch protection decides. If GitHub refuses the merge, tell the user why in one line. Don't work around it.

**`APPROVAL=github`** in `.team/config` means the user's standing rule is in `decisions.md`, in their words (for example "merge approved pull requests right away"). Then an approved GitHub review is the approval: leave the quote out, and say in the subject where the approval came from (`(approved on GitHub; standing rule in decisions.md)`). Only the user sets this, never a session on its own.

**Bring main home**, only by fast-forward:
```bash
git pull --ff-only origin <MAIN>
```
If it can't fast-forward (local changes in the way, or another branch checked out), skip it and tell the user in one line. Never stash, reset, add or check anything out to make it work.

Only with `LOCAL_GATE=on`: run `studio gate` once per batch. If it fails, the change is already merged on GitHub, so don't reset. Tell the user, and route the fix to the owner as a new pull request (or a revert pull request, on the user's go).

Then go on with step 4 (only with `MANAGE_DEV=yes`: by default in this flow the user runs their own dev server, and Studio never restarts or stops it), 5 (board) and 6.
