# {{PROJECT}} — team board

Read this before every task. It is the team's shared memory; keep it short.

HEAD: `{{MAIN}}` at {{HEAD}}
ORCHESTRATOR: (session id — set by the orchestrator)
SERVER: http://localhost:{{PORT}} — {{APPROVER}}'s one dev server, on the main checkout only. The orchestrator restarts it after every merge. Owners never use this port or send {{APPROVER}} any other URL.

## NOW
What the project looks like right now, in a few lines, so nobody works from an old picture.

- (filled in by the orchestrator)

## OWNERSHIP
Work goes to the owner of the files. Not yours? Don't do it, not even partly: tell {{APPROVER}} in one line who owns it, forward their exact words to that owner with SendMessage (session id below), and log the hand-off here. Anything nobody owns goes to the orchestrator.

| area | owns (paths / topics) | session | status |
|---|---|---|---|

## TASKS
Who's doing what, and what waits on what: `.team/tasks.md`. Change it with `studio task …`; `studio status` shows what's ready and what's blocked. Before any merge: `studio check <sha>`.

## WAITING ON {{APPROVER}}
One line per open question or approval. The orchestrator clears lines when they answer.

- (nothing)

## EVENT LOG
Newest at the bottom. Add lines with `studio log <who> "<text>"` (older lines move to log-archive.md automatically).

