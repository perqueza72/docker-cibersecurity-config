# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Docker-based sandbox that runs AI CLI tools (`llxprt`, `claude`, `opencode`) against an arbitrary host project directory, isolating the agent from the rest of the host filesystem. There is no application code to build/test/lint — this repo *is* the sandbox infrastructure (Dockerfile, compose config, and bash scripts that wire host permissions into the container).

## Common commands

```bash
./install.sh                          # one-time setup: creates ai_user/ai_group, builds image, installs `sandbox-llm` shortcut on PATH
./build-sandbox.sh                    # rebuild the image only (legacy; assumes fixed path ~/workspace/docker-cibersecurity-config)
./llxprt-terminal-script.sh [folder] [-m llxprt|claude|opencode]   # main entry point — launch a session
sandbox-llm [folder] [-m claude]      # same, via the installed shortcut, from anywhere
docker compose --file docker-compose.yml logs   # inspect a failed/running container
docker logs ai-agents-container
```

There is no test suite. "Verifying a change" means: rebuild the image (`./build-sandbox.sh` or re-run `./install.sh`) and run `./llxprt-terminal-script.sh <some-folder> -m <mode>` to confirm the container starts and the chosen CLI launches.

## Architecture / request flow

1. **`llxprt-terminal-script.sh`** (entry point) — parses `<folder> [-m mode]`, runs `sync-opencode-skills.sh`, sets `CONTAINER_CMD` based on mode, calls `set_private_files.sh` to lock down `.env*` files in the target folder, then `docker compose run --rm app` with `HOST_FOLDER` env pointing at the target folder.
2. **`start-llxprt.sh`** — an alternate/older core launcher used by `install.sh`'s shortcut path: creates `ai_user`/`ai_group` on the host, adds `$USER` to `ai_group`, chowns config dirs, runs `set_private_files.sh`, exports `CONTAINER_CMD`, and does `docker compose run`.
3. **`set_private_files.sh`** — applies POSIX ACLs (`setfacl`) to the target project folder: grants `ai_group` `rwx` recursively (with default ACLs for new files), then strips group access from any `.env*` file (except `.env.sample`) so the containerized agent cannot read secrets even though it can read the rest of the project.
4. **`docker-compose.yml`** — runs the built image as `ai-agents-container` with `read_only: true` root filesystem (only tmpfs dirs and mounted volumes are writable), `network_mode: host` (needed for internet access + reaching host services like LocalStack on 4566), and mounts:
   - the target project → `/app/project` (working dir)
   - `.llxprt-config/` → `/home/node/.llxprt`
   - `.claude-config/` → `/home/node/.claude` and `.claude-config/.claude.json` → `/home/node/.claude.json`
   - `.opencode-config/` → `/home/node/.local/share/opencode` (plus its `opencode.json`, `AGENTS.md`, `commands/`, `state/`, `cache/` individually mounted)
5. **`Dockerfile`** — `node:20-slim` base; installs a JDK, Go, Android SDK cmdline-tools, Chromium + headless deps (for browser-driving tools), then as the `node` user installs Node 22 via nvm and npm-installs `@anthropic-ai/claude-code`, `@vybestack/llxprt-code`, `opencode-ai`, `puppeteer-core` globally. `HOST_UID`/`HOST_GID` build args remap the `node` user to match the host user so bind-mounted files have correct ownership. Default `CMD` runs `${CONTAINER_CMD:-llxprt --yolo}`.

### Config directories (per-tool, host-persisted, gitignored)

- `.llxprt-config/` — not tracked in git; bootstrap via `cp -r .llxprt-config.example .llxprt-config` and fill in API keys under `profiles/`. Default provider is `deepseek`, set in `settings.json`.
- `.claude-config/` — Claude Code's home dir inside the container (OAuth creds, settings, skills). `.claude-config/CLAUDE.md` is the global memory file loaded *inside the sandboxed container* (not this repo's own CLAUDE.md) — it turns on "ultra caveman" response mode by default for agent sessions.
- `.opencode-config/` — opencode auth/state. `AGENTS.md` and `commands/*.md` here are **generated**, not hand-edited.

### Skill porting: host skills → container + opencode

Agent skills are not stored in this repo. The source of truth is the `ai-skills` repo (`~/workspace/ai-skills`, `git@gitlab.com:perqueza72/ai-skills.git`), linked into the host's `~/.claude/skills` by `skill-sync`. `sync-opencode-skills.sh` (run automatically by `llxprt-terminal-script.sh` on every session start, and safe to re-run manually) reads `~/.claude/skills` (override with `CLAUDE_SKILLS_DIR`) and:

- copies every skill into `.claude-config/skills/` (gitignored) with symlinks resolved, because host symlinks don't resolve inside the container. Copies carry a `.synced-from-host` marker and are replaced on every run; a skill folder there without the marker is left alone, so container-only skills can live there.
- regenerates `.opencode-config/AGENTS.md` and `.opencode-config/commands/*.md` from those SKILL.md files, so opencode gets equivalent slash commands. It cross-checks each skill's MCP tool references (`mcp__<server>__<tool>` mentions, plus a best-effort text match on server names) against `.opencode-config/opencode.json`'s configured `mcp` servers and Claude's `~/.claude.json` `mcpServers`; skills that depend on an MCP server opencode doesn't have configured are **skipped** (logged under "Skipped" in the generated `AGENTS.md`) rather than ported broken. Never hand-edit the generated files — edit the source `SKILL.md` and re-run the sync script.

## Security model (don't weaken without discussion)

- Container root filesystem is read-only; only `/tmp`, `/dev/shm`, and explicit tmpfs/volume mounts are writable.
- Container runs as non-root (`ai_user`/`node`, UID/GID remapped to match the host user).
- `.env*` files in the mounted project get group access stripped via ACL before the container starts, so the agent process (running as the container's group) cannot read them — `.env.sample` is intentionally exempted.
- The agent only ever sees the one bind-mounted project folder plus its own tool config dirs — never the rest of the host filesystem.
