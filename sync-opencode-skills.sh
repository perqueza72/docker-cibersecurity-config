#!/bin/bash
# Copies host skills (~/.claude/skills, linked from ~/workspace/ai-skills) into
# .claude-config/skills for the container, and regenerates
# .opencode-config/AGENTS.md + .opencode-config/commands/*.md from them.
# Safe to re-run any time; every run fully overwrites its own output.
# Wired into start-llxprt.sh so it runs on every session start.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_SKILLS_DIR="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}"
CONTAINER_SKILLS_DIR="$SCRIPT_DIR/.claude-config/skills"
OPENCODE_DIR="$SCRIPT_DIR/.opencode-config"
COMMANDS_DIR="$OPENCODE_DIR/commands"
AGENTS_MD="$OPENCODE_DIR/AGENTS.md"
OPENCODE_JSON="$OPENCODE_DIR/opencode.json"
SYNC_MARKER=".synced-from-host"

mkdir -p "$COMMANDS_DIR" "$CONTAINER_SKILLS_DIR"

find "$CONTAINER_SKILLS_DIR" -mindepth 1 -maxdepth 1 -type d \
  -exec test -f "{}/$SYNC_MARKER" ';' -exec rm -rf '{}' +
copied=0
for src in "$CLAUDE_SKILLS_DIR"/*/; do
  src="${src%/}"
  [ -f "$src/SKILL.md" ] || continue
  dest="$CONTAINER_SKILLS_DIR/$(basename "$src")"
  if [ -e "$dest" ]; then
    echo "WARN: $dest exists and is not host-synced; left as is." >&2
    continue
  fi
  cp -rL "$src" "$dest"
  touch "$dest/$SYNC_MARKER"
  copied=$((copied + 1))
done
echo "Copied $copied skill(s) into .claude-config/skills for the container."

python3 - "$CLAUDE_SKILLS_DIR" "$COMMANDS_DIR" "$AGENTS_MD" "$OPENCODE_JSON" "$HOME/.claude.json" <<'PYEOF'
import sys, os, re, glob, json

skills_dir, commands_dir, agents_md, opencode_json_path, claude_json_path = sys.argv[1:6]

# MCP servers opencode actually has configured (opencode.json "mcp" key, keyed by
# server name — same server-name segment Claude uses in mcp__<server>__<tool>).
configured_mcp = set()
if os.path.isfile(opencode_json_path):
    try:
        with open(opencode_json_path, "r", encoding="utf-8") as f:
            cfg = json.load(f)
        configured_mcp = set(cfg.get("mcp", {}).keys())
    except (json.JSONDecodeError, OSError) as e:
        print(f"WARN: could not parse {opencode_json_path}: {e}", file=sys.stderr)

# MCP servers Claude has configured (~/.claude.json "mcpServers" key). A skill
# whose text names one of these (and it's not also in configured_mcp) most likely
# depends on tools that only exist inside Claude Code.
claude_mcp_servers = set()
if os.path.isfile(claude_json_path):
    try:
        with open(claude_json_path, "r", encoding="utf-8") as f:
            cfg = json.load(f)
        claude_mcp_servers = set(cfg.get("mcpServers", {}).keys())
    except (json.JSONDecodeError, OSError) as e:
        print(f"WARN: could not parse {claude_json_path}: {e}", file=sys.stderr)

MCP_TOOL_RE = re.compile(r"mcp__([A-Za-z0-9_.-]+?)__[A-Za-z0-9_.-]+")

def mentions_server(text_lower, server_name):
    """Best-effort: does the skill text talk about this MCP server? Checks the
    literal name and its dehyphenated/de-suffixed form as a whole phrase, e.g.
    'codebase-memory-mcp' also matches 'codebase memory' / 'codebase-memory'."""
    candidates = {server_name}
    stripped = re.sub(r"[-_]?mcp$", "", server_name)
    if stripped and stripped != server_name:
        candidates.add(stripped)
    for c in candidates:
        if len(c) < 5:
            continue  # too short, too likely to false-positive
        pattern = r"\b" + re.escape(c).replace(r"\-", "[-_ ]") + r"\b"
        if re.search(pattern, text_lower):
            return True
    return False

# Wipe previously generated commands so removed/renamed skills don't linger.
for f in glob.glob(os.path.join(commands_dir, "*.md")):
    os.remove(f)

def parse_frontmatter(text):
    m = re.match(r"^---\n(.*?)\n---\n(.*)$", text, re.S)
    if not m:
        return {}, text
    fm_raw, body = m.group(1), m.group(2)

    fields = {}
    lines = fm_raw.split("\n")
    i = 0
    while i < len(lines):
        line = lines[i]
        km = re.match(r"^([a-zA-Z_]+):\s*(.*)$", line)
        if not km:
            i += 1
            continue
        key, val = km.group(1), km.group(2).strip()
        if val in (">", "|"):
            # folded/literal block: collect indented continuation lines
            parts = []
            i += 1
            while i < len(lines) and (lines[i].startswith("  ") or lines[i].strip() == ""):
                parts.append(lines[i].strip())
                i += 1
            fields[key] = " ".join(p for p in parts if p)
            continue
        # strip matching quotes
        if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
            val = val[1:-1]
        fields[key] = val
        i += 1
    return fields, body.strip()

listing = []
blocked = []
count = 0

if os.path.isdir(skills_dir):
    for entry in sorted(os.listdir(skills_dir)):
        skill_path = os.path.join(skills_dir, entry)
        skill_md = os.path.join(skill_path, "SKILL.md")
        if not os.path.isfile(skill_md):
            continue
        with open(skill_md, "r", encoding="utf-8") as f:
            raw = f.read()
        fm, body = parse_frontmatter(raw)
        name = fm.get("name", entry)
        desc = fm.get("description", f"Ported from Claude Code skill: {name}").strip()
        desc_oneline = " ".join(desc.split())

        # Detect Claude Code MCP tool calls (mcp__<server>__<tool>) this skill relies
        # on, and check whether that server is actually configured in opencode.json.
        full_text = f"{fm.get('name', '')} {desc_oneline} {body}".lower()
        explicit_servers = set(MCP_TOOL_RE.findall(body))
        mentioned_servers = {s for s in claude_mcp_servers if mentions_server(full_text, s.lower())}
        referenced_servers = sorted(explicit_servers | mentioned_servers)
        missing_servers = [s for s in referenced_servers if s not in configured_mcp]

        if missing_servers:
            best_effort = " (best-effort text match, not a guarantee)" if not explicit_servers else ""
            reason = (f"needs MCP server(s) {', '.join(missing_servers)} "
                      f"not configured in opencode.json's \"mcp\" key{best_effort}")
            print(f"WARN: skipping '/{name}' — {reason}.", file=sys.stderr)
            blocked.append((name, desc_oneline, reason))
            continue

        cmd_path = os.path.join(commands_dir, f"{name}.md")
        with open(cmd_path, "w", encoding="utf-8") as f:
            f.write("---\n")
            desc_short = desc_oneline if len(desc_oneline) <= 200 else desc_oneline[:200].rsplit(" ", 1)[0] + "…"
            f.write(f"description: {desc_short}\n")
            f.write("---\n\n")
            f.write(body)
            f.write("\n")

        listing.append(f"- `/{name}` — {desc_oneline}")
        count += 1

header = (
    "# Ported from Claude Code skills (auto-generated — do NOT edit by hand)\n"
    "# Source of truth: ~/workspace/ai-skills (linked into ~/.claude/skills)\n"
    "# Regenerate: ./sync-opencode-skills.sh (runs automatically at session start)\n\n"
)

with open(agents_md, "w", encoding="utf-8") as f:
    f.write(header)
    if listing:
        f.write("## Available ported commands\n\n")
        f.write("\n".join(listing))
        f.write("\n\nInvoke with `/<name>` for the full instructions, or follow the description "
                 "above proactively when it matches the conversation — same as a Claude Code skill trigger.\n")
    else:
        f.write("No skills found under .claude/skills/ yet.\n")
    if blocked:
        f.write("\n## Skipped — not ported (Claude Code-only, unavailable here)\n\n")
        for name, desc_oneline, reason in blocked:
            f.write(f"- `{name}` — {reason}. ({desc_oneline})\n")
        f.write("\nDo not attempt these; the required tools do not exist in this environment.\n")

print(f"Synced {count} opencode command(s) from Claude Code skills.")
if blocked:
    print(f"Skipped {len(blocked)} skill(s) — see warnings above "
          f"(also noted in AGENTS.md under 'Skipped').", file=sys.stderr)
PYEOF
