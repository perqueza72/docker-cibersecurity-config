---
name: parallel-build
description: Implement multiple approved plans in parallel via fanned-out agents on isolated worktrees/branches, then merge all into master with verification.
---

## What I do

Turn a set of approved `plan/` files into merged code: one agent per task, each on its own worktree + branch with scoped commits, then sequential `--no-ff` merges into `master`, full verification of the merged tree, board checkoff, and worktree cleanup.

## When to use me

Use when the user asks to build several plans at once ("go ahead", "fan out", "build them all"). Prerequisites: each task has an approved plan file tracked in `plan/board.md` (create them with the `write-plan` skill first if missing).

## Workflow

1. **Base commit.** Commit any pending plan/docs files on `master` first so every agent branches from the same tip. Record the tip hash.
2. **Fan out** — one `Task` call per task, all in a single block. Each agent prompt must be self-contained and order the agent to:
   - `git -C /app/project worktree add /tmp/pomodoro-work/<slug> -b <type>/<slug> master` (`feat/` for features, `fix/` for bugfixes; slug = plan slug).
   - Edit ONLY inside its worktree. Never commit in `/app/project`, never merge, never push, never touch `plan/board.md` (the main agent owns tracking).
   - Implement exactly the approved plan (paste the full spec inline — agents don't share your context).
   - Keep edits minimal/localized; other agents touch the same files.
   - Verify in the worktree: `go build ./... && go vet ./... && go test ./...` with `GOPATH=/tmp/gopath GOCACHE=/tmp/gocache GOMODCACHE=/tmp/gomodcache` (sandbox Go is older than `go.mod` and the default module cache is read-only — the overrides let the toolchain resolve). If still blocked, retry once, then fall back to re-reading every edited hunk and say so.
   - One commit on its branch: `<type>(<scope>): <short description>` (e.g. `feat(search): fuzzy Group: filter on Flow + Library`).
   - Report back: commit hash, files changed, verification outcome, anything unverified.
3. **Merge** each branch sequentially: `git merge --no-ff <branch> -m "merge: <branch> (<what>)"`. `--no-ff` keeps one merge commit per task so any commit is traceable to its task. Resolve conflicts yourself; never auto-resolve blindly.
4. **Verify the merged tree** yourself: same `go build/vet/test` with the env overrides, plus any skill-specific checks from the plans (e.g. `node --input-type=module --check < extension.js` via stdin for GNOME JS).
5. **Finish**: check off the built plans in `plan/board.md` (`- [ ]` → `- [x]`), commit docs, `git worktree remove --force` each worktree, confirm `git status` clean.
6. **Report**: per-task commit + merge hashes, verification outcome, and anything left unverified (e.g. live Google sync, on-target GNOME runtime).

## Rules

- Agents implement; only the main agent merges, verifies the combined tree, and edits `plan/board.md`.
- If an agent reports unverifiable work (blocked toolchain, no live credentials), carry that explicitly into the final report — never silently claim it verified.
