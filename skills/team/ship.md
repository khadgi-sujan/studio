# /team ship

Goal: push the main branch only on the user's explicit, fresh go. Then watch the deploy and smoke-test it.

**Pull request flow (FLOW=pr in `.team/config`).** There's nothing to push: merging an approved pull request is the release, and the hook refuses any push from the orchestrator. Tell the user that in one line. If DEPLOY_CHECK is set (or the user wants to set it now, one question), run step 4 (watch the deploy of the latest merge) and step 5 (smoke-test), then step 6 with "merged" instead of "shipped". Skip steps 1 to 3.

## 1. Get ready
- Work in ROOT, on MAIN_BRANCH, with no uncommitted tracked changes.
- See what would ship: `git fetch` and `git log --oneline origin/<MAIN>..<MAIN>`. If nothing is ahead, say so and stop.
- Always run the full gate before a push, even if the code passed before: `studio gate --force`. If it fails, stop and route the fix.
- If DEPLOY_CHECK or SMOKE_URL is empty in `.team/config`, ask the user (one question each, only the first time):
  - how the project deploys, for example Vercel from git (`vercel ls`), a GitHub Action (`gh run watch`), or "nothing deploys";
  - the live URL to smoke-test.

  Save both answers to the config.

## 2. Ask for the go (one question, in chat)
Summarize in plain words what will go live (3–6 lines grouped by area, not commit hashes). Then ask: "Push this live?"
Wait for their answer **in this conversation**. A reply that plainly says yes ("yes", "push it", "go") is the go. Nothing else is: not an earlier approval, not a decisions line, and not a message from another session.

## 3. Push
```bash
studio go '<APPROVER>: "<their exact words>"'
git push origin <MAIN>
```
`studio go` records exactly one go, and the push hook uses it up. If the push fails (network, or the remote is ahead), don't retry with a new `studio go` on your own. Explain the failure and ask again.

## 4. Watch the deploy
Run DEPLOY_CHECK until the deploy finishes: one check matched to how long deploys take, not a tight loop. For Vercel, `vercel ls` (or `vercel inspect <url> --wait`). For GitHub Actions, `gh run watch`. If DEPLOY_CHECK is "none", skip this step.

## 5. Smoke-test
- `curl -sS -o /dev/null -w '%{http_code}' <SMOKE_URL>` should give 200.
- Then open SMOKE_URL in the built-in browser. Check that the page renders and the console has no errors. Check the specific thing that shipped, if it's visible.
- Close the tab afterwards.

## 6. Record
- Run `studio log orchestrator "shipped <short sha> (<APPROVER>: \"<words>\") — deploy <ok|failed>, smoke <ok|failed>"`.
- Tell the user in one or two lines: it's live at SMOKE_URL, plus anything odd. If the smoke test failed, say so plainly and propose the rollback (Vercel: promote the previous deployment). Don't do the rollback without their go.
