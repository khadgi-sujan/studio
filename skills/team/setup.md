# /team setup

Goal: a `.team/` folder for this project, plus a team of owner areas that the user agreed to. Ask **one question at a time**, in plain language. Propose first, then let them adjust.

If `.team/config` already exists, say so and run `status` instead. Setup runs once per project, and the team grows later with `/team add`. If that config still has `HANDOFF_AFTER` (made by an older Studio), run `upgrade.md` first.

## 1. Look before asking
- Make sure this is a git repo with at least one commit. If it isn't, ask the user whether to run `git init` and make a first commit.
- Find the main branch: the current branch of this checkout. If that isn't main/master, ask which branch is the main line.
- Detect the commands from the project files: `package.json` scripts (`dev`, `build`, `test`), Makefile, `pyproject.toml`, Cargo, and so on. Note the dev port: `-p`/`--port` in the dev script, or the framework default (Next.js and most Node servers use 3000, Vite 5173).
- For Next.js, set CLEAN_BEFORE_DEV to `rm -rf .next`, because a production build breaks a running dev server.
- If there's a `CLAUDE.md`, read it for rules worth carrying into `decisions.md`.
- Look for hints that the repo ships through pull requests: `gh auth status` works, `origin` is on GitHub, and the main branch is protected (`gh api repos/{owner}/{repo}/branches/<main>/protection` answers, or `gh api repos/{owner}/{repo}/rules/branches/<main>` lists rules). A `.github/workflows/` folder that runs on `pull_request`, a `CODEOWNERS` file or a pull request template count as hints too.

## 2. One question: confirm the basics
Show what you found as a short list and ask if it's right, all in **one** AskUserQuestion:
- dev command
- build command
- test command ("none yet" is fine)
- their dev port
- who approves merges and pushes (default: the user)

The first option is "Looks right". Let them correct anything through "Other". If something couldn't be detected (no build script, for example), ask for just that, still one question.

## 2b. One question: how does this repo ship?
Ask: "Does this repo ship through pull requests?" with two options:
- **Yes, pull requests** (FLOW=pr): owners push their own branch and open a pull request. CI and a human reviewer check it. You merge it once it's green and approved, and merging is the release. Nobody pushes main.
- **No, push main directly** (FLOW=direct): you merge locally and push main on the user's fresh go.

Put first, marked "(Recommended)", whichever the hints point to: pull requests if `gh` works and the branch is protected (or the other hints are there), else direct. If `gh` isn't installed or signed in, say so: the pr flow needs it.

**Pull requests only**, one more question: "When a pull request is approved on GitHub and CI is green, may I merge it right away?" "Yes" sets `APPROVAL='github'` in the config after init, and goes into `decisions.md` under "Merging" with their exact words. "No, ask me each time" keeps `APPROVAL='quote'`.

The pr flow's other defaults need no question: `LOCAL_GATE='off'` (CI on the pull request is the gate, since local builds may need private mirrors or databases) and `MANAGE_DEV='no'` (the user runs their own dev server, perhaps a multi-process stack from another folder, and Studio never restarts or stops it). If their server answers on other host names too, add them to `DEV_HOSTS`. Mention these in one line at the wrap-up.

## 3. One question: propose the team
- **Existing project:** propose 2–5 owner areas from the codebase. Group by what changes together and by who'd naturally own it (UI/pages, data/API, a game engine, content, infra/deploy, tests/QA…). Give each area a short name (kebab-case, like `ui-shell`), a one-line purpose, and the paths it owns.
- **New or empty project:** ask them for a sentence or two about what they're building, then propose areas from that.

Fewer areas is better: the team grows when real work shows up. Don't give one area all the test files. Tests go with the code they cover. A QA area, if there is one, owns test tooling, shared fixtures and cross-cutting checks. Show the proposal as a small table and ask: "Start with this team?" The options are "Yes", "Fewer areas" and "Adjust" (they can type changes in Other). Apply their changes, and re-ask only if they changed something substantial.

## 4. Create `.team/`
```bash
studio init --main <branch> --dev "<dev>" --build "<build>" --test "<test or empty>" --port <port> --approver "<name>" --clean "<clean or empty>" --flow <direct|pr>
```
In the pr flow, init records this session as the lead in `.team/leads` (from `CLAUDE_CODE_SESSION_ID`). If it says there's no session id, run `studio lead add` in this session. Every other session is an owner.

This creates `.team/` with config, board.md, tasks.md, decisions.md, known-failures.md, briefs/, handoffs/, gates/, logs/ and context/. It also keeps `.team/` out of git (through `.git/info/exclude`, so the project's own `.gitignore` is untouched).

It also sets the auto-compact window: `COMPACT_AT=270000` in the config, written to the main checkout's `.claude/settings.local.json` (also kept out of git). From then on, every session in this project, owners included, summarizes itself and carries on at 270k instead of handing off. To change it, edit `COMPACT_AT` and run `studio upgrade`. `COMPACT_AT=off` turns Studio's window off.

Then edit `.team/board.md`:
- `ORCHESTRATOR:` gets this session's id (from `get_session "self"`; load it first with ToolSearch `select:mcp__ccd_session_mgmt__get_session` if needed) and title.
- NOW gets 2–4 lines describing the project as it is today.
- OWNERSHIP gets one row per agreed area. Leave session as `—` and set status to `not started`.

Put any project rules from CLAUDE.md that every session needs into `decisions.md`, briefly, with sources.

**Known failures.** If there's a test command, run it once on main now. If tests fail, list each failing test in `.team/known-failures.md`, so the merge gate only flags new failures. Tell the user in one line how many fail, if any. Then run `studio gate` once, so main's own code is recorded as passing.

## 5. Wrap up, one question
Tell them in 3–4 plain lines:
- the board is at `.team/board.md` (they can open it in the file pane);
- their server is `localhost:<port>`, which only the orchestrator restarts;
- owners start when they say so.

**Pull requests only:** if the repo already has open pull requests, offer to put them on the task list with `studio import-prs` (one question, yes or no).

Then ask one question: which areas to start now (multi-select of the agreed areas, plus "None yet"). For each area they pick, run `add.md`.
