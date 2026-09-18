---
name: write-plan
description: Write an implementation plan following this repo's plan/ convention and track it in plan/board.md. Planning only — never implement.
---

## What I do

Turn a feature/fix request into a plan file under `plan/`, tracked in `plan/board.md`. I stop after writing the plan — no code changes, no builds for implementation, no PRs.

## When to use me

Use when the user asks for a plan, design, or spec for a change in this repo. If the request is ambiguous, ask clarifying questions first and record the answers as confirmed decisions in the plan.

## Workflow

1. **Investigate.** Read the highest-value sources first (entrypoints, handlers, store, templates affected by the request). Every claim about current behavior must cite an exact `file:line` — never guess.
2. **Draft the plan** with exactly these sections:
   - `# <Topic> (<slug>)` — one-line title.
   - `## Context` — what the user asked, plus decisions confirmed with them.
   - `## Current state (exact, as implemented)` — bullets of how the code works today, each with `file:line` refs.
   - `## Plan` — numbered steps, each naming exact files/functions to touch, with code sketches where they disambiguate.
   - `### Files touched` — exhaustive list, including `plan/board.md` and any docs.
   - `## Verification` — `go build ./... && go vet ./...` plus the manual/test matrix that would prove it works. Do not run implementation builds yourself.
3. **Save it** as `plan/<kebab-slug>_YYYY_MM_DD_HH.md` (current local date/time, e.g. `fuzzy-task-search_2026_09_18_21.md`).
4. **Track it**: append `- [ ] <filename>` to `plan/board.md`. Leave it unchecked — checking it off happens when the work is built, which is out of scope here.
5. **Stop.** Report the plan path and a short summary. Do not implement, commit, or start follow-up work unless the user explicitly asks in a new request.
